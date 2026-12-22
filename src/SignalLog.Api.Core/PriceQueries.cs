using SignalLog.Contracts;
using SignalLog.Store;

namespace SignalLog.Api.Core;

/// <summary>
/// The queries of the Query API (ADR 0024): the newest prices from <see cref="CosmosResources.LatestPrices"/> and the
/// OHLC bars of one instrument or several from <see cref="CosmosResources.PriceTicks"/>.
/// </summary>
/// <param name="store">Where the documents are read.</param>
/// <param name="options">The limits of a request.</param>
public sealed class PriceQueries(IPriceStore store, QueryOptions options)
{
    /// <summary>
    /// The months of <see cref="CosmosResources.PriceTicks"/> that can hold ticks: its time to live of 90 days
    /// (ADR 0008) spans at most four calendar months, for example from 1 December back to 2 September.
    /// </summary>
    public const int MonthsKept = 4;

    private readonly IPriceStore _store = store;
    private readonly int _maxTicks = options.MaxTicksPerRequest;

    /// <summary>
    /// The newest price of each type of each instrument, ordered by instrument and then price type; one query over
    /// the few documents of <see cref="CosmosResources.LatestPrices"/>.
    /// </summary>
    public async Task<QueryResult<LatestPricesResponse>> GetLatestPricesAsync(CancellationToken cancellationToken)
    {
        StoreRead<IReadOnlyList<LatestPriceDocument>> read =
            await _store.ReadLatestPricesAsync(cancellationToken).ConfigureAwait(false);

        List<InstrumentPrice> prices = [.. read.Value
            .OrderBy(static document => document.InstrumentId, StringComparer.Ordinal)
            .SelectMany(static document => document.Prices
                .OrderBy(static price => price.Key)
                .Select(price => ToInstrumentPrice(document.InstrumentId, price.Key, price.Value)))];

        return new QueryResult<LatestPricesResponse>
        {
            Response = new LatestPricesResponse { Prices = prices },
            RequestCharge = read.RequestCharge,
            DocumentCount = read.Value.Count,
        };
    }

    /// <summary>
    /// The bars of the last-trade prices of the instrument of <paramref name="request"/>: the newest
    /// <see cref="BarRequest.Limit"/> intervals that have ticks, oldest first; none for an instrument without
    /// last-trade prices. Reads the month of the newest price first and older months only while bars are missing:
    /// an instrument with fewer bars than the limit has all <see cref="MonthsKept"/> months read.
    /// </summary>
    public async Task<QueryResult<BarsResponse>> GetBarsAsync(
        BarRequest request,
        CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(request);

        BarsRead read = await ReadBarsAsync(
            request.InstrumentId,
            new BarBuilder(request.Length, request.Limit),
            _maxTicks,
            oldestStart: null,
            cancellationToken).ConfigureAwait(false);

        BarsResponse response = new()
        {
            InstrumentId = request.InstrumentId,
            PriceType = PriceType.Last,
            Interval = request.Interval,
            Bars = read.Bars,
        };

        return new QueryResult<BarsResponse>
        {
            Response = response,
            RequestCharge = read.RequestCharge,
            DocumentCount = read.DocumentCount,
            PartitionCount = read.PartitionCount,
            IsTruncated = read.IsTruncated,
        };
    }

    /// <summary>
    /// The bars of the last-trade prices of each instrument of <paramref name="request"/>, in its order: the newest
    /// <see cref="BarSeriesRequest.Limit"/> intervals that have ticks, oldest first, none older than
    /// <see cref="BarSeriesRequest.OldestStart"/>. The instruments share the most ticks of a request equally, so a
    /// request for several never reads more ticks than a request for one may, and an active instrument leaves the
    /// others their share.
    /// </summary>
    public async Task<QueryResult<BarSeriesResponse>> GetBarSeriesAsync(
        BarSeriesRequest request,
        CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(request);

        int maxTicks = Math.Max(1, _maxTicks / request.InstrumentIds.Count);
        List<BarSeries> series = new(request.InstrumentIds.Count);
        double requestCharge = 0;
        int documentCount = 0;
        int partitionCount = 0;
        bool isTruncated = false;

        // One instrument after the other: the request units of one call spread over its duration instead of adding up
        // in the same moment, in which the ingestion writes with the same throughput
        foreach (string instrumentId in request.InstrumentIds)
        {
            BarsRead read = await ReadBarsAsync(
                instrumentId,
                new BarBuilder(request.Length, request.Limit),
                maxTicks,
                request.OldestStart,
                cancellationToken).ConfigureAwait(false);
            series.Add(new BarSeries
            {
                InstrumentId = instrumentId,
                IsComplete = read.IsComplete,
                Bars = read.Bars,
            });
            requestCharge += read.RequestCharge;
            documentCount += read.DocumentCount;
            partitionCount += read.PartitionCount;
            isTruncated |= read.IsTruncated;
        }

        BarSeriesResponse response = new()
        {
            PriceType = PriceType.Last,
            Interval = request.Interval,
            Series = series,
        };

        return new QueryResult<BarSeriesResponse>
        {
            Response = response,
            RequestCharge = requestCharge,
            DocumentCount = documentCount,
            PartitionCount = partitionCount,
            IsTruncated = isTruncated,
        };
    }

    // The bars of one instrument, none older than oldestStart when it is given, from at most maxTicks ticks
    private async Task<BarsRead> ReadBarsAsync(
        string instrumentId,
        BarBuilder builder,
        int maxTicks,
        DateTimeOffset? oldestStart,
        CancellationToken cancellationToken)
    {
        // One point read, about one request unit: an unknown instrument, or one without a new price, costs nothing
        // more, and the time of its newest price names the month to start from
        StoreRead<LatestPriceDocument?> latest =
            await _store.ReadLatestPricesAsync(instrumentId, cancellationToken).ConfigureAwait(false);
        double requestCharge = latest.RequestCharge;
        int documentCount = latest.Value is null ? 0 : 1;
        int partitionCount = 0;
        bool isDone = false;
        bool isTruncated = false;
        bool isComplete = true;

        if (latest.Value?.Prices.TryGetValue(PriceType.Last, out LatestPrice? newest) == true
            && (oldestStart is null || newest.EventTimeUtc >= oldestStart))
        {
            DateTimeOffset month = GetMonthStart(newest.EventTimeUtc);
            DateTimeOffset oldestMonth = month.AddMonths(1 - MonthsKept);
            if (oldestStart is { } start && start > oldestMonth)
            {
                oldestMonth = GetMonthStart(start);
            }

            while (month >= oldestMonth && !isDone && !builder.IsFull)
            {
                partitionCount++;
                string partitionKey = PriceTickDocument.CreatePartitionKey(instrumentId, month);
                IAsyncEnumerable<StoreRead<IReadOnlyList<StoredTick>>> pages =
                    _store.ReadTicksNewestFirstAsync(partitionKey, PriceType.Last, oldestStart, cancellationToken);

                // Leaving the loop disposes the query, so no further page is read
                await foreach (StoreRead<IReadOnlyList<StoredTick>> page in pages.ConfigureAwait(false))
                {
                    requestCharge += page.RequestCharge;
                    documentCount += page.Value.Count;
                    (isDone, isTruncated) = AddAll(builder, page.Value, maxTicks);
                    if (isDone)
                    {
                        break;
                    }
                }

                month = month.AddMonths(-1);
            }

            // Every month was read to its end, so no older bar was left out
            isComplete = !isDone && month < oldestMonth;
        }

        return new BarsRead
        {
            Bars = builder.ToBars(oldestIsComplete: !isTruncated),
            IsComplete = isComplete,
            RequestCharge = requestCharge,
            DocumentCount = documentCount,
            PartitionCount = partitionCount,
            IsTruncated = isTruncated,
        };
    }

    // Adds the ticks of one page; done when the bars are complete or the request read as many ticks as it may
    private static (bool IsDone, bool IsTruncated) AddAll(
        BarBuilder builder,
        IReadOnlyList<StoredTick> ticks,
        int maxTicks)
    {
        foreach (StoredTick tick in ticks)
        {
            if (builder.TickCount == maxTicks)
            {
                return (IsDone: true, IsTruncated: true);
            }

            if (!builder.TryAdd(tick))
            {
                return (IsDone: true, IsTruncated: false);
            }
        }

        return (IsDone: false, IsTruncated: false);
    }

    private static DateTimeOffset GetMonthStart(DateTimeOffset time)
    {
        DateTime utc = time.UtcDateTime;

        return new DateTimeOffset(utc.Year, utc.Month, 1, 0, 0, 0, TimeSpan.Zero);
    }

    private static InstrumentPrice ToInstrumentPrice(string instrumentId, PriceType priceType, LatestPrice price)
    {
        return new InstrumentPrice
        {
            InstrumentId = instrumentId,
            PriceType = priceType,
            Price = price.Price,
            Currency = price.Currency,
            Unit = price.Unit,
            EventTimeUtc = price.EventTimeUtc,
            SourceKind = price.SourceKind,
        };
    }

    // The bars of one instrument and what reading them cost
    private sealed record BarsRead
    {
        public required IReadOnlyList<PriceBar> Bars { get; init; }

        public required bool IsComplete { get; init; }

        public required double RequestCharge { get; init; }

        public required int DocumentCount { get; init; }

        public required int PartitionCount { get; init; }

        public required bool IsTruncated { get; init; }
    }
}
