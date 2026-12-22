using SignalLog.Contracts;
using SignalLog.Store;

namespace SignalLog.Api.Core;

/// <summary>
/// The reads of the Query API from the operational store (ADR 0008); Cosmos DB in the app, a fake in tests.
/// </summary>
public interface IPriceStore
{
    /// <summary>The documents of every instrument in <see cref="CosmosResources.LatestPrices"/>.</summary>
    Task<StoreRead<IReadOnlyList<LatestPriceDocument>>> ReadLatestPricesAsync(CancellationToken cancellationToken);

    /// <summary>The document of <paramref name="instrumentId"/>, or null when it has no price yet.</summary>
    Task<StoreRead<LatestPriceDocument?>> ReadLatestPricesAsync(
        string instrumentId,
        CancellationToken cancellationToken);

    /// <summary>
    /// The ticks of type <paramref name="priceType"/> in the logical partition <paramref name="partitionKey"/> of
    /// <see cref="CosmosResources.PriceTicks"/>, newest venue time first, page by page; only those with a venue
    /// time of <paramref name="oldestTime"/> or later when it is given.
    /// </summary>
    IAsyncEnumerable<StoreRead<IReadOnlyList<StoredTick>>> ReadTicksNewestFirstAsync(
        string partitionKey,
        PriceType priceType,
        DateTimeOffset? oldestTime,
        CancellationToken cancellationToken);
}
