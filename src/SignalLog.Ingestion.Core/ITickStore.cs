using SignalLog.Contracts;
using SignalLog.Store;

namespace SignalLog.Ingestion.Core;

/// <summary>The operational store of the ticks (ADR 0008); Cosmos DB in the app, a fake in the unit tests.</summary>
public interface ITickStore
{
    /// <summary>Adds the tick to the history; false when a tick with the same id is already there.</summary>
    Task<bool> AddAsync(PriceTickDocument tick, CancellationToken cancellationToken);

    /// <summary>
    /// Puts the price of <paramref name="tick"/> into the latest prices of its instrument when it is newer
    /// (<see cref="LatestPrices.Apply"/>); false when the stored price is already that one or newer.
    /// </summary>
    Task<bool> UpdateLatestAsync(CloudEvent<PriceTickData> tick, CancellationToken cancellationToken);
}
