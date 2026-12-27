using SignalLog.Contracts;
using SignalLog.Ingestion.Core;
using SignalLog.Store;

namespace SignalLog.Ingestion.Tests;

// The store in memory, with the same rules as Cosmos DB: one document per id, a group is added whole or not at all, the
// latest prices through LatestPrices. It counts its calls and can fail at one of them
internal sealed class FakeTickStore : ITickStore
{
    // By insertion order, which the rule about the last tick of a group depends on
    public Dictionary<string, PriceTickDocument> Ticks { get; } = [];

    public Dictionary<string, LatestPriceDocument> Latest { get; } = [];

    public List<string> Calls { get; } = [];

    // Called before a tick or a group is written, with its first tick; throws to fail the write
    public Action<PriceTickDocument> BeforeWrite { get; set; } = static _ => { };

    // Called before the latest prices of an instrument are written; throws to fail the write
    public Action<string> BeforeLatest { get; set; } = static _ => { };

    public Task<bool> AddAsync(PriceTickDocument tick, CancellationToken cancellationToken)
    {
        Calls.Add("add");
        BeforeWrite(tick);
        cancellationToken.ThrowIfCancellationRequested();

        return Task.FromResult(Ticks.TryAdd(tick.Id, tick));
    }

    public Task<bool> TryAddAllAsync(IReadOnlyList<PriceTickDocument> ticks, CancellationToken cancellationToken)
    {
        Calls.Add($"add {ticks.Count}");
        BeforeWrite(ticks[0]);
        cancellationToken.ThrowIfCancellationRequested();

        // Cosmos DB refuses these two as well
        Assert.Single(ticks.Select(static tick => tick.Pk).Distinct());
        Assert.InRange(ticks.Count, 1, ITickStore.MaxGroupSize);
        if (ticks.Any(tick => Ticks.ContainsKey(tick.Id)))
        {
            return Task.FromResult(false);
        }

        foreach (PriceTickDocument tick in ticks)
        {
            Ticks.Add(tick.Id, tick);
        }

        return Task.FromResult(true);
    }

    public Task<PriceTickDocument?> FindAsync(PriceTickDocument tick, CancellationToken cancellationToken)
    {
        Calls.Add("find");
        cancellationToken.ThrowIfCancellationRequested();

        return Task.FromResult(Ticks.GetValueOrDefault(tick.Id));
    }

    public Task<bool> UpdateLatestAsync(
        string instrumentId,
        IReadOnlyCollection<CloudEvent<PriceTickData>> ticks,
        CancellationToken cancellationToken)
    {
        Calls.Add("latest");
        BeforeLatest(instrumentId);
        cancellationToken.ThrowIfCancellationRequested();

        Assert.All(ticks, tick => Assert.Equal(instrumentId, tick.Data.InstrumentId));
        LatestPriceDocument? updated = LatestPrices.Apply(Latest.GetValueOrDefault(instrumentId), ticks);
        if (updated is null)
        {
            return Task.FromResult(false);
        }

        Latest[updated.Id] = updated;

        return Task.FromResult(true);
    }
}
