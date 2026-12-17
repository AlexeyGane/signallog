using SignalLog.Contracts;
using SignalLog.Ingestion.Core;
using SignalLog.Store;

namespace SignalLog.Ingestion.Tests;

// The store in memory, with the same rules as Cosmos DB: one document per id, the latest prices through LatestPrices
internal sealed class FakeTickStore : ITickStore
{
    public Dictionary<string, PriceTickDocument> Ticks { get; } = [];

    public Dictionary<string, LatestPriceDocument> Latest { get; } = [];

    public Task<bool> AddAsync(PriceTickDocument tick, CancellationToken cancellationToken)
    {
        return Task.FromResult(Ticks.TryAdd(tick.Id, tick));
    }

    public Task<bool> UpdateLatestAsync(CloudEvent<PriceTickData> tick, CancellationToken cancellationToken)
    {
        LatestPriceDocument? current = Latest.GetValueOrDefault(tick.Data.InstrumentId);
        LatestPriceDocument? updated = LatestPrices.Apply(current, tick);
        if (updated is null)
        {
            return Task.FromResult(false);
        }

        Latest[updated.Id] = updated;

        return Task.FromResult(true);
    }
}
