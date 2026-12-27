namespace SignalLog.Ingestion;

/// <summary>
/// Names of the app settings of func-signallog-ingestion, in one place. Configuration keys separate sections with a
/// colon (<c>Cosmos:ConnectionString</c>); as app settings and environment variables they use a double underscore
/// (<c>Cosmos__ConnectionString</c>) [ms-configuration-providers].
/// </summary>
/// <seealso href="https://learn.microsoft.com/dotnet/core/extensions/configuration-providers">[ms-configuration-providers]</seealso>
public static class AppSettings
{
    /// <summary>
    /// The connection of the Service Bus trigger: the setting itself holds a connection string locally (the emulator);
    /// in Azure <c>ServiceBus__fullyQualifiedNamespace</c> names the namespace, and the system-assigned managed
    /// identity signs in (ADR 0005).
    /// </summary>
    public const string ServiceBus = "ServiceBus";

    /// <summary>The Cosmos DB account and database, bound to <see cref="Store.CosmosOptions"/>.</summary>
    public const string Cosmos = "Cosmos";

    /// <summary>
    /// The targets and the buckets of the metric of the age of a tick, bound to <see cref="Core.TickAgeOptions"/>.
    /// </summary>
    public const string TickAge = "TickAge";

    /// <summary>The limits of one run, bound to <see cref="Core.PersistOptions"/>.</summary>
    public const string Persist = "Persist";
}
