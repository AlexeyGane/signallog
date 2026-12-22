using System.Runtime.CompilerServices;

using SignalLog.Api.Core;
using SignalLog.Contracts;
using SignalLog.Store;

namespace SignalLog.Api.Tests;

// The store in memory: documents by instrument, ticks by partition key; each read costs one request unit, and the
// partitions and pages read are recorded
internal sealed class FakePriceStore : IPriceStore
{
    private readonly Dictionary<string, LatestPriceDocument> _latest = new(StringComparer.Ordinal);
    private readonly Dictionary<string, List<StoredTick>> _ticks = new(StringComparer.Ordinal);

    public int PageSize { get; init; } = 3;

    public List<string> PartitionsRead { get; } = [];

    public int PagesRead { get; private set; }

    public void AddLatest(string instrumentId, PriceType priceType, DateTimeOffset eventTimeUtc, decimal price)
    {
        LatestPrice latest = new()
        {
            Price = price,
            Currency = "EUR",
            Unit = "MWh",
            EventTimeUtc = eventTimeUtc,
            SourceKind = SourceKind.Replay,
            EventId = "019b2c3d-4e5f-7000-8000-000000000000",
            OrderKey = TickOrder.CreateKey(eventTimeUtc, "019b2c3d-4e5f-7000-8000-000000000000"),
        };
        Dictionary<PriceType, LatestPrice> prices = _latest.TryGetValue(instrumentId, out LatestPriceDocument? current)
            ? new Dictionary<PriceType, LatestPrice>(current.Prices)
            : [];
        prices[priceType] = latest;
        _latest[instrumentId] = new LatestPriceDocument
        {
            Id = instrumentId,
            InstrumentId = instrumentId,
            Prices = prices,
        };
    }

    // A tick of LAST in its month's partition; the latest price follows the newest tick
    public void AddTick(StoredTick tick, string instrumentId = Ticks.InstrumentId)
    {
        string partitionKey = PriceTickDocument.CreatePartitionKey(instrumentId, tick.EventTimeUtc);
        if (!_ticks.TryGetValue(partitionKey, out List<StoredTick>? ticks))
        {
            ticks = [];
            _ticks[partitionKey] = ticks;
        }

        ticks.Add(tick);
        bool isNewest = !_latest.TryGetValue(instrumentId, out LatestPriceDocument? current)
            || !current.Prices.TryGetValue(PriceType.Last, out LatestPrice? last)
            || tick.EventTimeUtc > last.EventTimeUtc;
        if (isNewest)
        {
            AddLatest(instrumentId, PriceType.Last, tick.EventTimeUtc, tick.Price);
        }
    }

    public Task<StoreRead<IReadOnlyList<LatestPriceDocument>>> ReadLatestPricesAsync(
        CancellationToken cancellationToken)
    {
        IReadOnlyList<LatestPriceDocument> documents = [.. _latest.Values];

        return Task.FromResult(new StoreRead<IReadOnlyList<LatestPriceDocument>>(documents, 1));
    }

    public Task<StoreRead<LatestPriceDocument?>> ReadLatestPricesAsync(
        string instrumentId,
        CancellationToken cancellationToken)
    {
        LatestPriceDocument? document = _latest.GetValueOrDefault(instrumentId);

        return Task.FromResult(new StoreRead<LatestPriceDocument?>(document, 1));
    }

    public async IAsyncEnumerable<StoreRead<IReadOnlyList<StoredTick>>> ReadTicksNewestFirstAsync(
        string partitionKey,
        PriceType priceType,
        DateTimeOffset? oldestTime,
        [EnumeratorCancellation] CancellationToken cancellationToken)
    {
        PartitionsRead.Add(partitionKey);
        StoredTick[] newestFirst = [.. _ticks.GetValueOrDefault(partitionKey, [])
            .Where(tick => oldestTime is null || tick.EventTimeUtc >= oldestTime)
            .OrderByDescending(static tick => tick.EventTimeUtc)];
        foreach (StoredTick[] page in newestFirst.Chunk(PageSize))
        {
            await Task.Yield();
            PagesRead++;

            yield return new StoreRead<IReadOnlyList<StoredTick>>(page, 1);
        }
    }
}
