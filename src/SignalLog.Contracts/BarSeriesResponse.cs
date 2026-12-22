namespace SignalLog.Contracts;

/// <summary>
/// The answer of <see cref="QueryRoutes.BarSeriesV1"/>; schema: <c>contracts/schemas/query/bar-series/v1.json</c>.
/// </summary>
public sealed record BarSeriesResponse
{
    /// <summary>The kind of price the bars are made of; version 1 has only <see cref="PriceType.Last"/>.</summary>
    public required PriceType PriceType { get; init; }

    /// <summary>The bar length of every series, one of the names in <see cref="BarParameters"/>.</summary>
    public required string Interval { get; init; }

    /// <summary>One series for each instrument of the request, in the order of the request.</summary>
    public required IReadOnlyList<BarSeries> Series { get; init; }
}
