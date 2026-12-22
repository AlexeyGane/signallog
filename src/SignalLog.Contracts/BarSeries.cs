namespace SignalLog.Contracts;

/// <summary>
/// The bars of one instrument in <see cref="BarSeriesResponse"/>; schema:
/// <c>contracts/schemas/query/bar-series/v1.json</c>.
/// </summary>
public sealed record BarSeries
{
    /// <summary><c>{venueMic}.{productCode}.{deliveryPeriodId}</c> (ADR 0014).</summary>
    public required string InstrumentId { get; init; }

    /// <summary>
    /// True when <see cref="Bars"/> holds every bar that the request asked for: all from
    /// <see cref="BarParameters.Since"/> on, or all that the store keeps. False when older bars may be missing, because
    /// the series reached <see cref="BarParameters.Limit"/> or the most ticks that a request may read.
    /// </summary>
    public required bool IsComplete { get; init; }

    /// <summary>The newest intervals that have ticks, oldest first; empty when there are none.</summary>
    public required IReadOnlyList<PriceBar> Bars { get; init; }
}
