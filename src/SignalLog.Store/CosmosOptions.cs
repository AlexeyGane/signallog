namespace SignalLog.Store;

/// <summary>
/// Where a function app finds the operational store; bound to a section of its app settings with the options pattern
/// [ms-options-pattern] by <see cref="CosmosServiceCollectionExtensions.AddCosmosClient"/>. Either
/// <see cref="ConnectionString"/> or <see cref="AccountEndpoint"/> is set, not both.
/// </summary>
/// <seealso href="https://learn.microsoft.com/dotnet/core/extensions/options">[ms-options-pattern]</seealso>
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

    /// <summary>
    /// Whether the client creates an OpenTelemetry span for each operation, with its request units. Off by default, as
    /// in the SDK [ms-cosmos-sdk-observability]; the AppHost turns it on for local runs (ADR 0028).
    /// </summary>
    /// <seealso href="https://learn.microsoft.com/azure/cosmos-db/sdk-observability">[ms-cosmos-sdk-observability]</seealso>
    public bool DistributedTracing { get; set; }

    /// <summary>True when exactly one way to connect is set and the endpoint, if it is the one, is absolute.</summary>
    public bool HasOneConnection()
    {
        bool hasConnectionString = !string.IsNullOrWhiteSpace(ConnectionString);
        bool hasEndpoint = AccountEndpoint is { IsAbsoluteUri: true };

        return hasConnectionString != hasEndpoint;
    }
}
