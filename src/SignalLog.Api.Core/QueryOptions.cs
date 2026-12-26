namespace SignalLog.Api.Core;

/// <summary>
/// Limits of the Query API; bound to a section of the app settings with the options pattern [ms-options-pattern].
/// </summary>
/// <seealso href="https://learn.microsoft.com/dotnet/core/extensions/options">[ms-options-pattern]</seealso>
public sealed class QueryOptions
{
    /// <summary>The default of <see cref="MaxTicksPerRequest"/>.</summary>
    public const int DefaultMaxTicksPerRequest = 10_000;

    /// <summary>
    /// The most ticks one request for bars reads. It bounds the request units of one call, which share the throughput
    /// of the database with the ingestion (ADR 0008, ADR 0024); a request that reaches it returns fewer bars. A request
    /// for several instruments gives each of them an equal share.
    /// </summary>
    public int MaxTicksPerRequest { get; set; } = DefaultMaxTicksPerRequest;
}
