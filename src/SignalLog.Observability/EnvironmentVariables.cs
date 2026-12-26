namespace SignalLog.Observability;

/// <summary>Names and values of the environment variables that SignalLog reads, in one place.</summary>
public static class EnvironmentVariables
{
    /// <summary>
    /// The environment of an Azure Functions app. Azure Functions Core Tools set it to
    /// <see cref="DevelopmentEnvironment"/> when they run an app locally [ms-functions-app-settings].
    /// </summary>
    /// <seealso href="https://learn.microsoft.com/azure/azure-functions/functions-app-settings">[ms-functions-app-settings]</seealso>
    public const string AzureFunctionsEnvironment = "AZURE_FUNCTIONS_ENVIRONMENT";

    /// <summary>The value of <see cref="AzureFunctionsEnvironment"/> for a local run.</summary>
    public const string DevelopmentEnvironment = "Development";

    /// <summary>
    /// The OTLP endpoint that OpenTelemetry exports to, a standard variable of its SDKs [otel-otlp-exporter]. Aspire
    /// sets it to the endpoint of its dashboard for every resource; it is not set in Azure (ADR 0028).
    /// </summary>
    /// <seealso href="https://opentelemetry.io/docs/languages/sdk-configuration/otlp-exporter/">[otel-otlp-exporter]</seealso>
    public const string OtlpEndpoint = "OTEL_EXPORTER_OTLP_ENDPOINT";

    /// <summary>
    /// The connection string of the Application Insights component that a function app reports to; the template sets it
    /// in Azure [ms-functions-app-settings].
    /// </summary>
    /// <seealso href="https://learn.microsoft.com/azure/azure-functions/functions-app-settings">[ms-functions-app-settings]</seealso>
    public const string ApplicationInsightsConnection = "APPLICATIONINSIGHTS_CONNECTION_STRING";

    /// <summary>The name of the function app, which Azure sets [ms-functions-app-settings].</summary>
    /// <seealso href="https://learn.microsoft.com/azure/azure-functions/functions-app-settings">[ms-functions-app-settings]</seealso>
    public const string SiteName = "WEBSITE_SITE_NAME";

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
