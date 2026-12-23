using Aspire.Hosting.Azure;

namespace SignalLog.AppHost;

/// <summary>
/// Connects a function app to the resources of the AppHost through the settings that it already reads.
/// </summary>
internal static class FunctionAppExtensions
{
    private const string True = "true";

    /// <summary>
    /// Adds a function app with what every one of them needs: the host storage, and the spans of the Azure SDK in the
    /// Functions host and in the worker, so the trace of a tick goes through Service Bus.
    /// </summary>
    public static IResourceBuilder<AzureFunctionsProjectResource> AddFunctionApp<TProject>(
        this IDistributedApplicationBuilder builder,
        string name,
        IResourceBuilder<AzureStorageResource> storage)
        where TProject : IProjectMetadata, new()
    {
        return builder
            .AddAzureFunctionsProject<TProject>(name)
            .WithHostStorage(storage)
            .WithEnvironment(AppSettingNames.AzureActivitySource, True);
    }

    /// <summary>
    /// Gives the app both settings of the connection to Service Bus, one for its triggers and one for its client, and
    /// waits for the emulator. An app without triggers or without a client ignores the other setting.
    /// </summary>
    public static IResourceBuilder<AzureFunctionsProjectResource> WithServiceBus(
        this IResourceBuilder<AzureFunctionsProjectResource> app,
        IResourceBuilder<AzureServiceBusResource> serviceBus)
    {
        ReferenceExpression connectionString = serviceBus.Resource.ConnectionStringExpression;

        return app
            .WithReference(serviceBus, AppSettingNames.ServiceBus)
            .WithEnvironment(AppSettingNames.ServiceBusConnectionString, connectionString)
            .WaitFor(serviceBus);
    }

    /// <summary>
    /// Gives the app the connection string of the operational store and turns on the spans of its operations. The
    /// database exists already: <see cref="PlatformScript.EnsureCosmos"/>.
    /// </summary>
    public static IResourceBuilder<AzureFunctionsProjectResource> WithCosmosDb(
        this IResourceBuilder<AzureFunctionsProjectResource> app,
        IResourceBuilder<ConnectionStringResource> cosmos)
    {
        return app
            .WithEnvironment(AppSettingNames.CosmosConnectionString, cosmos.Resource.ConnectionStringExpression)
            .WithEnvironment(AppSettingNames.CosmosDistributedTracing, True);
    }
}
