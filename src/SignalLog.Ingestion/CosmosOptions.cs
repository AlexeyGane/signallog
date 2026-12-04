using SignalLog.Ingestion.Core;

namespace SignalLog.Ingestion;

/// <summary>
/// Where the ingestion stores ticks; bound to the section <see cref="AppSettings.Cosmos"/> with the options pattern
/// [ms-options-pattern]. Exactly one of <see cref="ConnectionString"/> and <see cref="AccountEndpoint"/> is set.
/// </summary>
public sealed class CosmosOptions
{
    /// <summary>
    /// A connection string with a key: locally the emulator; never in Azure, where keys are off (ADR 0005).
    /// </summary>
    public string? ConnectionString { get; set; }

    /// <summary>
    /// The account endpoint in Azure, where the system-assigned managed identity signs in (ADR 0005).
    /// </summary>
    public Uri? AccountEndpoint { get; set; }

    /// <summary>
    /// The database of the environment (ADR 0016); <see cref="CosmosResources.DefaultDatabase"/> if not set.
    /// </summary>
    public string DatabaseName { get; set; } = CosmosResources.DefaultDatabase;

    /// <summary>True when exactly one way to connect is set and the endpoint, if it is the one, is absolute.</summary>
    public bool HasOneConnection()
    {
        bool hasConnectionString = !string.IsNullOrWhiteSpace(ConnectionString);
        bool hasEndpoint = AccountEndpoint is { IsAbsoluteUri: true };

        return hasConnectionString != hasEndpoint;
    }
}
