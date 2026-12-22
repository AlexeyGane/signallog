namespace SignalLog.Contracts;

/// <summary>
/// Routes of the Query API, shared by the API that serves them and its tests. The gateway exposes them under
/// <c>query/</c> (ADR 0024); the version is the first segment. Relative, without a leading slash, as an Azure Functions
/// route template takes them.
/// </summary>
public static class QueryRoutes
{
    /// <summary>
    /// The newest price of each type of each instrument, version 1; answers
    /// <c>contracts/schemas/query/latest-prices/v1.json</c>.
    /// </summary>
    public const string LatestPricesV1 = "v1/prices/latest";

    /// <summary>
    /// The OHLC bars of one instrument, version 1; answers <c>contracts/schemas/query/bars/v1.json</c>. The query
    /// parameters are in <see cref="BarParameters"/>.
    /// </summary>
    public const string BarsV1 = "v1/instruments/{" + InstrumentIdParameter + "}/bars";

    /// <summary>
    /// The OHLC bars of several instruments, version 1; answers <c>contracts/schemas/query/bar-series/v1.json</c>. The
    /// query parameters are in <see cref="BarParameters"/>.
    /// </summary>
    public const string BarSeriesV1 = "v1/bars";

    /// <summary>The route parameter of <see cref="BarsV1"/> that names the instrument (ADR 0014).</summary>
    public const string InstrumentIdParameter = "instrumentId";
}
