namespace SignalLog.Api;

/// <summary>
/// Names of the app settings of func-signallog-api, in one place. Configuration keys separate sections with a colon
/// (<c>Cosmos:DatabaseName</c>); as app settings and environment variables they use a double underscore
/// (<c>Cosmos__DatabaseName</c>) [ms-configuration-providers].
/// </summary>
/// <seealso href="https://learn.microsoft.com/dotnet/core/extensions/configuration-providers">[ms-configuration-providers]</seealso>
public static class AppSettings
{
    /// <summary>The Cosmos DB account and database, bound to <see cref="Store.CosmosOptions"/>.</summary>
    public const string Cosmos = "Cosmos";

    /// <summary>The limits of a request, bound to <see cref="Core.QueryOptions"/>.</summary>
    public const string Query = "Query";

    /// <summary>The numbers of the live demo and its kill switch, bound to <see cref="Core.DemoOptions"/>.</summary>
    public const string Demo = "Demo";

    /// <summary>
    /// The Service Bus namespace (<c>ServiceBus__fullyQualifiedNamespace</c> in Azure, a connection string locally),
    /// where the API schedules the slots of the replay adapter (ADR 0024).
    /// </summary>
    public const string ServiceBus = "ServiceBus";
}
