namespace SignalLog.Contracts;

/// <summary>
/// One OHLC bar in <see cref="BarsResponse"/>: the ticks of one interval; schema:
/// <c>contracts/schemas/query/bars/v1.json</c>.
/// </summary>
public sealed record PriceBar
{
    /// <summary>The start of the interval, UTC, a whole multiple of its length since midnight (ADR 0017).</summary>
    public required DateTimeOffset StartUtc { get; init; }

    /// <summary>The price of the first tick by venue time and event id (ADR 0008).</summary>
    public required decimal Open { get; init; }

    /// <summary>The highest price.</summary>
    public required decimal High { get; init; }

    /// <summary>The lowest price.</summary>
    public required decimal Low { get; init; }

    /// <summary>The price of the last tick by venue time and event id (ADR 0008).</summary>
    public required decimal Close { get; init; }

    /// <summary>The number of ticks in the interval, at least one.</summary>
    public required int TickCount { get; init; }

    /// <summary>Three-letter ISO 4217 currency code [iso-4217] of the prices.</summary>
    /// <seealso href="https://www.iso.org/iso-4217-currency-codes.html">[iso-4217]</seealso>
    public required string Currency { get; init; }

    /// <summary>Quantity unit of the prices, for example MWh.</summary>
    public required string Unit { get; init; }

    /// <summary>
    /// The sources of the ticks, <see cref="SourceKind.Live"/> before <see cref="SourceKind.Replay"/> (BR-PRICE-03).
    /// </summary>
    public required IReadOnlyList<SourceKind> SourceKinds { get; init; }
}
