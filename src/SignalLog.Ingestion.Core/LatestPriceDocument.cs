using SignalLog.Contracts;

namespace SignalLog.Ingestion.Core;

/// <summary>
/// The document of one instrument in the container <see cref="CosmosResources.LatestPrices"/> (ADR 0008): the
/// newest price of each kind, so the UI reads one document per instrument for its live view (ADR 0015).
/// </summary>
public sealed record LatestPriceDocument
{
    /// <summary>The instrument, also the document id.</summary>
    public required string Id { get; init; }

    /// <summary>The instrument, the partition key <c>/instrumentId</c>.</summary>
    public required string InstrumentId { get; init; }

    /// <summary>The newest price of each type that has arrived; LAST, SETTLE, BID and ASK change apart.</summary>
    public required IReadOnlyDictionary<PriceType, LatestPrice> Prices { get; init; }
}
