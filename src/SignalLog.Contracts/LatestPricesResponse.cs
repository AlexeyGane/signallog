namespace SignalLog.Contracts;

/// <summary>
/// The answer of <see cref="QueryRoutes.LatestPricesV1"/>; schema:
/// <c>contracts/schemas/query/latest-prices/v1.json</c>.
/// </summary>
public sealed record LatestPricesResponse
{
    /// <summary>The newest price of each type of each instrument, ordered by instrument and then price type.</summary>
    public required IReadOnlyList<InstrumentPrice> Prices { get; init; }
}
