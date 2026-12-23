using Aspire.Hosting.Azure;

namespace SignalLog.AppHost;

/// <summary>
/// Connects a function app to the resources of the AppHost through the settings that it already reads.
/// </summary>
internal static class FunctionAppExtensions
{
    private const string True = "true";

    /// <summary>
    /// Lets the Azure SDK report its work as spans, in the Functions host and in the worker, so the trace of a tick
    /// goes through Service Bus.
    /// </summary>
    public static IResourceBuilder<AzureFunctionsProjectResource> WithAzureSdkTracing(
        this IResourceBuilder<AzureFunctionsProjectResource> app)
    {
        return app.WithEnvironment(AppSettingNames.AzureActivitySource, True);
    }

    /// <summary>Gives the Service Bus client of the app its connection string and waits for the emulator.</summary>
    public static IResourceBuilder<AzureFunctionsProjectResource> WithServiceBusClient(
        this IResourceBuilder<AzureFunctionsProjectResource> app,
        IResourceBuilder<AzureServiceBusResource> serviceBus)
    {
        ReferenceExpression connectionString = serviceBus.Resource.ConnectionStringExpression;

        return app
            .WithEnvironment(AppSettingNames.ServiceBusConnectionString, connectionString)
            .WaitFor(serviceBus);
    }

    /// <summary>
    /// Gives the Service Bus triggers of the app their connection and waits for the emulator.
    /// </summary>
    public static IResourceBuilder<AzureFunctionsProjectResource> WithServiceBusTrigger(
        this IResourceBuilder<AzureFunctionsProjectResource> app,
        IResourceBuilder<AzureServiceBusResource> serviceBus)
    {
        return app
            .WithReference(serviceBus, AppSettingNames.ServiceBus)
            .WaitFor(serviceBus);
    }

    /// <summary>
    /// Gives the app the connection string of the operational store, turns on the spans of its operations, and waits
    /// until <paramref name="setup"/> has created the database.
    /// </summary>
    public static IResourceBuilder<AzureFunctionsProjectResource> WithCosmosDb(
        this IResourceBuilder<AzureFunctionsProjectResource> app,
        IResourceBuilder<ConnectionStringResource> cosmos,
        IResourceBuilder<ExecutableResource> setup)
    {
        return app
            .WithEnvironment(AppSettingNames.CosmosConnectionString, cosmos.Resource.ConnectionStringExpression)
            .WithEnvironment(AppSettingNames.CosmosDistributedTracing, True)
            .WaitForCompletion(setup);
    }
}
