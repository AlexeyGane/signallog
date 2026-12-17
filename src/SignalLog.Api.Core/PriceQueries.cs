using SignalLog.Contracts;
using SignalLog.Store;

namespace SignalLog.Api.Core;

/// <summary>
/// The queries of the Query API (ADR 0024): the newest prices from <see cref="CosmosResources.LatestPrices"/> and the
/// OHLC bars of one instrument from <see cref="CosmosResources.PriceTicks"/>.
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

        // One point read, about one request unit: an unknown instrument costs nothing more, and the time of its newest
        // price names the month to start from
        StoreRead<LatestPriceDocument?> latest =
            await _store.ReadLatestPricesAsync(request.InstrumentId, cancellationToken).ConfigureAwait(false);
        double requestCharge = latest.RequestCharge;
        int documentCount = latest.Value is null ? 0 : 1;
        BarBuilder builder = new(request.Length, request.Limit);
        int partitionCount = 0;
        bool isTruncated = false;

        if (latest.Value?.Prices.TryGetValue(PriceType.Last, out LatestPrice? newest) == true)
        {
            bool isDone = false;
            DateTimeOffset month = GetMonthStart(newest.EventTimeUtc);
            for (int monthsRead = 0; monthsRead < MonthsKept && !isDone && !builder.IsFull; monthsRead++)
            {
                partitionCount++;
                string partitionKey = PriceTickDocument.CreatePartitionKey(request.InstrumentId, month);
                IAsyncEnumerable<StoreRead<IReadOnlyList<StoredTick>>> pages =
                    _store.ReadTicksNewestFirstAsync(partitionKey, PriceType.Last, cancellationToken);

                // Leaving the loop disposes the query, so no further page is read
                await foreach (StoreRead<IReadOnlyList<StoredTick>> page in pages.ConfigureAwait(false))
                {
                    requestCharge += page.RequestCharge;
                    documentCount += page.Value.Count;
                    (isDone, isTruncated) = AddAll(builder, page.Value, _maxTicks);
                    if (isDone)
                    {
                        break;
                    }
                }

                month = month.AddMonths(-1);
            }
        }

        BarsResponse response = new()
        {
            InstrumentId = request.InstrumentId,
            PriceType = PriceType.Last,
            Interval = request.Interval,
            Bars = builder.ToBars(oldestIsComplete: !isTruncated),
        };

        return new QueryResult<BarsResponse>
        {
            Response = response,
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
}
