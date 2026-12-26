namespace SignalLog.Contracts;

/// <summary>
/// The data of a <c>signallog.price.tick.v1</c> event (ADR 0012); schema: <c>contracts/schemas/price-tick/v1.json</c>.
/// </summary>
public sealed record PriceTickData
{
    /// <summary><c>{venueMic}.{productCode}.{deliveryPeriodId}</c> (ADR 0014), for example <c>NDEX.TFM.2026-12</c>.</summary>
    public required string InstrumentId { get; init; }

    /// <summary>Price in <see cref="Currency"/> per <see cref="Unit"/>; a decimal, never a double (ADR 0012).</summary>
    public required decimal Price { get; init; }

    /// <summary>Three-letter ISO 4217 currency code [iso-4217], for example EUR.</summary>
    /// <seealso href="https://www.iso.org/iso-4217-currency-codes.html">[iso-4217]</seealso>
    public required string Currency { get; init; }

    /// <summary>Quantity unit of the price, for example MWh.</summary>
    public required string Unit { get; init; }

    /// <summary>Kind of price.</summary>
    public required PriceType PriceType { get; init; }

    /// <summary>The venue's timestamp of the price, UTC (ADR 0017).</summary>
    public required DateTimeOffset EventTimeUtc { get; init; }

    /// <summary>Live or replay.</summary>
    public required SourceKind SourceKind { get; init; }
}
