using SignalLog.Contracts;

namespace SignalLog.Store;

/// <summary>The newest price of one kind (<see cref="PriceType"/>) of one instrument.</summary>
public sealed record LatestPrice
{
    /// <summary>Price in <see cref="Currency"/> per <see cref="Unit"/>.</summary>
    public required decimal Price { get; init; }

    /// <summary>Three-letter ISO 4217 currency code [iso-4217].</summary>
    /// <seealso href="https://www.iso.org/iso-4217-currency-codes.html">[iso-4217]</seealso>
    public required string Currency { get; init; }

    /// <summary>Quantity unit of the price, for example MWh.</summary>
    public required string Unit { get; init; }

    /// <summary>The venue's timestamp of the price, UTC (ADR 0017).</summary>
    public required DateTimeOffset EventTimeUtc { get; init; }

    /// <summary>Live or replay.</summary>
    public required SourceKind SourceKind { get; init; }

    /// <summary>The event id of the tick.</summary>
    public required string EventId { get; init; }

    /// <summary>
    /// <see cref="TickOrder.CreateKey"/> of the tick: a tick replaces this price only when its key is larger.
    /// </summary>
    public required string OrderKey { get; init; }
}
