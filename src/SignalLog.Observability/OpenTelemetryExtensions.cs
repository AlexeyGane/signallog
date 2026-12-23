using Microsoft.Azure.Functions.Worker.OpenTelemetry;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting;
using Microsoft.Extensions.Logging;

using OpenTelemetry;
using OpenTelemetry.Metrics;
using OpenTelemetry.Trace;

namespace SignalLog.Observability;

/// <summary>
/// The OpenTelemetry setup that every function app shares (ADR 0007, ADR 0028): traces, metrics and logs of the worker
/// process over OTLP.
/// </summary>
public static class OpenTelemetryExtensions
{
    /// <summary>
    /// The activity sources of SignalLog, such as <c>SignalLog.Adapters</c>; the asterisk matches any ending.
    /// </summary>
    private const string SignalLogSources = "SignalLog.*";

    /// <summary>
    /// The activity sources of the Azure SDK: Service Bus and Cosmos DB. They are experimental and stay silent unless
    /// <c>AZURE_EXPERIMENTAL_ENABLE_ACTIVITY_SOURCE</c> is <c>true</c>, which the AppHost sets
    /// [azure-sdk-net-diagnostics].
    /// </summary>
    private const string AzureSources = "Azure.*";

    /// <summary>
    /// The gRPC service through which the worker talks to its Functions host, the first part of the request path.
    /// </summary>
    private const string FunctionsHostService = "/AzureFunctionsRpcMessages.FunctionRpc/";

    /// <summary>
    /// Exports the telemetry of the worker over OTLP when <see cref="EnvironmentVariables.OtlpEndpoint"/> is set, which
    /// is the case only under Aspire. Without it nothing is registered, so in Azure the app and its telemetry stay as
    /// they are (ADR 0028).
    /// </summary>
    /// <remarks>
    /// The requests are left to the Functions host, which reports each invocation itself; ASP.NET Core instrumentation
    /// in the worker would report every HTTP request twice [ms-functions-opentelemetry].
    /// </remarks>
    public static IHostApplicationBuilder AddObservability(this IHostApplicationBuilder builder)
    {
        ArgumentNullException.ThrowIfNull(builder);

        if (string.IsNullOrWhiteSpace(builder.Configuration[EnvironmentVariables.OtlpEndpoint]))
        {
            return builder;
        }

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
                .AddHttpClientInstrumentation()
                .AddRuntimeInstrumentation())
            .UseOtlpExporter();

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
}
