namespace SignalLog.AppHost;

/// <summary>
/// Names of the settings that the AppHost passes to the function apps and the web UI, in one place. The function apps
/// read the same names in Azure and from local.settings.json; a variable of the AppHost wins over that file
/// [ms-functions-aspire].
/// </summary>
/// <seealso href="https://learn.microsoft.com/azure/azure-functions/dotnet-aspire-integration">[ms-functions-aspire]</seealso>
internal static class AppSettingNames
{
    /// <summary>The connection of the Service Bus triggers of the ingestion and the adapters.</summary>
    public const string ServiceBus = "ServiceBus";

    /// <summary>The connection string of the Service Bus client of the ingress, the adapters and the API.</summary>
    public const string ServiceBusConnectionString = "ServiceBus__ConnectionString";

    /// <summary>The connection string of the operational store.</summary>
    public const string CosmosConnectionString = "Cosmos__ConnectionString";

    /// <summary>Whether the Cosmos DB client creates a span for each operation.</summary>
    public const string CosmosDistributedTracing = "Cosmos__DistributedTracing";

    /// <summary>Where the adapters post their ticks, with a slash at the end.</summary>
    public const string IngressBaseAddress = "Ingress__BaseAddress";

    /// <summary>The NCRONTAB schedule of the replay adapter.</summary>
    public const string ReplayAdapterSchedule = "ReplayAdapterSchedule";

    /// <summary>Ticks per second of the live demo, for all instruments together.</summary>
    public const string DemoTicksPerSecond = "Demo__TicksPerSecond";

    /// <summary>The minutes without activity after which the page stops the heartbeats of the live demo.</summary>
    public const string DemoIdleMinutes = "Demo__IdleMinutes";

    /// <summary>The base URL of the Query API for the web UI.</summary>
    public const string ViteQueryUrl = "VITE_QUERY_URL";

    /// <summary>The base URL of the live demo API for the web UI.</summary>
    public const string ViteDemoUrl = "VITE_DEMO_URL";

    /// <summary>
    /// Turns on the experimental activity sources of the Azure SDK, in the Functions host and in the worker
    /// [azure-sdk-net-diagnostics].
    /// </summary>
    /// <seealso href="https://github.com/Azure/azure-sdk-for-net/blob/main/sdk/core/Azure.Core/samples/Diagnostics.md">[azure-sdk-net-diagnostics]</seealso>
    public const string AzureActivitySource = "AZURE_EXPERIMENTAL_ENABLE_ACTIVITY_SOURCE";
}
