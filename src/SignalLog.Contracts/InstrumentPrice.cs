namespace SignalLog.Contracts;

/// <summary>
/// The newest price of one type of one instrument in <see cref="LatestPricesResponse"/>; schema:
/// <c>contracts/schemas/query/latest-prices/v1.json</c>.
/// </summary>
public sealed record InstrumentPrice
{
    /// <summary><c>{venueMic}.{productCode}.{deliveryPeriodId}</c> (ADR 0014).</summary>
    public required string InstrumentId { get; init; }

    /// <summary>Kind of price.</summary>
    public required PriceType PriceType { get; init; }

    /// <summary>Price in <see cref="Currency"/> per <see cref="Unit"/>.</summary>
    public required decimal Price { get; init; }

    /// <summary>Three-letter ISO 4217 currency code [iso-4217].</summary>
    /// <seealso href="https://www.iso.org/iso-4217-currency-codes.html">[iso-4217]</seealso>
    public required string Currency { get; init; }

    /// <summary>Quantity unit of the price, for example MWh.</summary>
    public required string Unit { get; init; }

    /// <summary>The venue's timestamp of the price, UTC (ADR 0017); the age of the price counts from it.</summary>
    public required DateTimeOffset EventTimeUtc { get; init; }

    /// <summary>Live or replay, shown with the price (BR-PRICE-03).</summary>
    public required SourceKind SourceKind { get; init; }
}
