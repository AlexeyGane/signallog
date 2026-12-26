using Azure.Core;
using Azure.Identity;
using Azure.Monitor.OpenTelemetry.Exporter;

using Microsoft.Azure.Functions.Worker.OpenTelemetry;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting;
using Microsoft.Extensions.Logging;

using OpenTelemetry;
using OpenTelemetry.Metrics;
using OpenTelemetry.Resources;
using OpenTelemetry.Trace;

namespace SignalLog.Observability;

/// <summary>
/// The OpenTelemetry setup that every function app shares: traces, metrics and logs of the worker process over OTLP to
/// Aspire (ADR 0028), or only its metrics to Azure Monitor (ADR 0007).
/// </summary>
public static class OpenTelemetryExtensions
{
    /// <summary>
    /// The activity sources and meters of SignalLog, such as <c>SignalLog.Adapters</c>; the asterisk matches any
    /// ending.
    /// </summary>
    private const string SignalLogSources = "SignalLog.*";

    /// <summary>
    /// The activity sources of the Azure SDK: Service Bus and Cosmos DB. They are experimental and stay silent unless
    /// <c>AZURE_EXPERIMENTAL_ENABLE_ACTIVITY_SOURCE</c> is <c>true</c>, which the AppHost sets
    /// [azure-sdk-net-diagnostics].
    /// </summary>
    /// <seealso href="https://github.com/Azure/azure-sdk-for-net/blob/main/sdk/core/Azure.Core/samples/Diagnostics.md">[azure-sdk-net-diagnostics]</seealso>
    private const string AzureSources = "Azure.*";

    /// <summary>
    /// The gRPC service through which the worker talks to its Functions host, the first part of the request path.
    /// </summary>
    private const string FunctionsHostService = "/AzureFunctionsRpcMessages.FunctionRpc/";

    /// <summary>
    /// Exports the telemetry of the worker over OTLP when <see cref="EnvironmentVariables.OtlpEndpoint"/> is set, which
    /// is the case only under Aspire; otherwise the metrics of SignalLog to Azure Monitor when
    /// <see cref="EnvironmentVariables.ApplicationInsightsConnection"/> is set, which is the case only in Azure. With
    /// neither, as under <c>func start</c>, nothing is registered.
    /// </summary>
    public static IHostApplicationBuilder AddObservability(this IHostApplicationBuilder builder)
    {
        ArgumentNullException.ThrowIfNull(builder);

        string? connectionString = builder.Configuration[EnvironmentVariables.ApplicationInsightsConnection];

        if (!string.IsNullOrWhiteSpace(builder.Configuration[EnvironmentVariables.OtlpEndpoint]))
        {
            ExportToAspire(builder);
        }
        else if (!string.IsNullOrWhiteSpace(connectionString))
        {
            ExportMetricsToAzureMonitor(builder, connectionString);
        }

        return builder;
    }

    /// <summary>
    /// False for the connection of the worker to its own Functions host. It is not a step of a tick, and would appear
    /// in the dashboard as a trace of its own.
    /// </summary>
    internal static bool IsApplicationRequest(Uri? address)
    {
        return address?.AbsolutePath.StartsWith(FunctionsHostService, StringComparison.Ordinal) != true;
    }

    // The requests are left to the Functions host, which reports each invocation itself; ASP.NET Core instrumentation
    // in the worker would report every HTTP request twice [ms-functions-opentelemetry]
    // [ms-functions-opentelemetry]: https://learn.microsoft.com/azure/azure-functions/opentelemetry-howto
    private static void ExportToAspire(IHostApplicationBuilder builder)
    {
        _ = builder.Logging.AddOpenTelemetry(static logging =>
        {
            logging.IncludeFormattedMessage = true;
            logging.IncludeScopes = true;
        });

        _ = builder.Services
            .AddOpenTelemetry()
            .UseFunctionsWorkerDefaults()
            .WithTracing(static tracing => tracing
                .AddSource(SignalLogSources, AzureSources)
                .AddHttpClientInstrumentation(static http =>
                    http.FilterHttpRequestMessage = static request => IsApplicationRequest(request.RequestUri)))
            .WithMetrics(static metrics => metrics
                .AddMeter(SignalLogSources)
                .AddHttpClientInstrumentation()
                .AddRuntimeInstrumentation())
            .UseOtlpExporter();
    }

    // Metrics only. UseFunctionsWorkerDefaults is left out on purpose: it tells the host to stop sending telemetry on
    // behalf of the worker, and in Azure the host is what sends the exceptions and warnings of the functions (ADR 0007)
    private static void ExportMetricsToAzureMonitor(IHostApplicationBuilder builder, string connectionString)
    {
        // Becomes the cloud role name, so the metrics stand under the same name as the records of the host
        string appName = builder.Configuration[EnvironmentVariables.SiteName] ?? builder.Environment.ApplicationName;

        // Application Insights takes telemetry only with the identity of the app, which has the role Monitoring Metrics
        // Publisher (ADR 0005)
        TokenCredential credential = new ManagedIdentityCredential(ManagedIdentityId.SystemAssigned);

        _ = builder.Services
            .AddOpenTelemetry()
            .ConfigureResource(resource => resource.AddService(appName))
            .WithMetrics(metrics => metrics
                .AddMeter(SignalLogSources)
                .AddAzureMonitorMetricExporter(options =>
                {
                    options.ConnectionString = connectionString;
                    options.Credential = credential;
                }));
    }
}
