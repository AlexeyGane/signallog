namespace SignalLog.Observability;

/// <summary>Names and values of the environment variables that SignalLog reads, in one place.</summary>
public static class EnvironmentVariables
{
    /// <summary>
    /// The environment of an Azure Functions app. Azure Functions Core Tools set it to
    /// <see cref="DevelopmentEnvironment"/> when they run an app locally [ms-functions-app-settings].
    /// </summary>
    public const string AzureFunctionsEnvironment = "AZURE_FUNCTIONS_ENVIRONMENT";

    /// <summary>The value of <see cref="AzureFunctionsEnvironment"/> for a local run.</summary>
    public const string DevelopmentEnvironment = "Development";

    /// <summary>
    /// The connection string of the Service Bus that the integration tests use, for example the emulator of
    /// eng/local; without it they skip.
    /// </summary>
    public const string ServiceBusTestConnection = "SIGNALLOG_SERVICEBUS_CONNECTION";

    /// <summary>
    /// The connection string of the Cosmos DB account that the integration tests use, for example the emulator of
    /// eng/local; without it they skip.
    /// </summary>
    public const string CosmosTestConnection = "SIGNALLOG_COSMOS_CONNECTION";
}
