namespace SignalLog.Contracts;

/// <summary>
/// The answer of <see cref="QueryRoutes.BarsV1"/>; schema: <c>contracts/schemas/query/bars/v1.json</c>.
/// </summary>
public sealed record BarsResponse
{
    /// <summary><c>{venueMic}.{productCode}.{deliveryPeriodId}</c> (ADR 0014).</summary>
    public required string InstrumentId { get; init; }

    /// <summary>The kind of price the bars are made of; version 1 has only <see cref="PriceType.Last"/>.</summary>
    public required PriceType PriceType { get; init; }

    /// <summary>The bar length, one of the names in <see cref="BarParameters"/>.</summary>
    public required string Interval { get; init; }

    /// <summary>The newest intervals that have ticks, oldest first; empty for an instrument without ticks.</summary>
    public required IReadOnlyList<PriceBar> Bars { get; init; }
}
