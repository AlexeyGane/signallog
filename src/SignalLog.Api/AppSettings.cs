namespace SignalLog.Api;

/// <summary>
/// Names of the app settings of func-signallog-api, in one place. Configuration keys separate sections with a colon
/// (<c>Cosmos:DatabaseName</c>); as app settings and environment variables they use a double underscore
/// (<c>Cosmos__DatabaseName</c>) [ms-configuration-providers].
/// </summary>
public static class AppSettings
{
    /// <summary>The Cosmos DB account and database, bound to <see cref="Store.CosmosOptions"/>.</summary>
    public const string Cosmos = "Cosmos";

    /// <summary>The limits of a request, bound to <see cref="Core.QueryOptions"/>.</summary>
    public const string Query = "Query";
}
