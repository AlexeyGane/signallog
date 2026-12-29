using SignalLog.Contracts;
using SignalLog.Store;

namespace SignalLog.Ingestion.Core;

/// <summary>The operational store of the ticks (ADR 0008); Cosmos DB in the app, a fake in the unit tests.</summary>
public interface ITickStore
{
    /// <summary>
    /// The most ticks that <see cref="TryAddAllAsync"/> takes: the operations of one transactional batch
    /// [ms-cosmos-transactional-batch].
    /// </summary>
    /// <seealso href="https://learn.microsoft.com/azure/cosmos-db/transactional-batch">[ms-cosmos-transactional-batch]</seealso>
    const int MaxGroupSize = 100;

    /// <summary>Adds the tick to the history; false when a tick with the same id is already there.</summary>
    Task<bool> AddAsync(PriceTickDocument tick, CancellationToken cancellationToken);

    /// <summary>
    /// Adds all ticks to the history or none of them: false, and nothing is written, when one of them is already there.
    /// The ticks have one partition key and different ids, and there are at most <see cref="MaxGroupSize"/>.
    /// </summary>
    Task<bool> TryAddAllAsync(IReadOnlyList<PriceTickDocument> ticks, CancellationToken cancellationToken);

    /// <summary>
    /// The stored tick with the id and partition key of <paramref name="tick"/>, or null when it is not there.
    /// </summary>
    Task<PriceTickDocument?> FindAsync(PriceTickDocument tick, CancellationToken cancellationToken);

    /// <summary>
    /// Puts the prices of <paramref name="ticks"/>, all of the instrument <paramref name="instrumentId"/>, into its
    /// latest prices where they are newer (<see cref="LatestPrices"/>), with one write; false when every stored
    /// price is already that one or newer.
    /// </summary>
    Task<bool> UpdateLatestAsync(
        string instrumentId,
        IReadOnlyCollection<CloudEvent<PriceTickData>> ticks,
        CancellationToken cancellationToken);
}
