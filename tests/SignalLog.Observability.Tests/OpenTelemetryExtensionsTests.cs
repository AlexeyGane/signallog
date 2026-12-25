using System.Diagnostics;
using System.Diagnostics.Metrics;

using Microsoft.Azure.Functions.Worker;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting;
using Microsoft.Extensions.Logging;
using Microsoft.Extensions.Options;

using OpenTelemetry.Logs;
using OpenTelemetry.Metrics;
using OpenTelemetry.Trace;

namespace SignalLog.Observability.Tests;

// ADR 0028: in a local run all telemetry of the worker goes to Aspire. ADR 0007: in Azure only its metrics leave it
public sealed class OpenTelemetryExtensionsTests
{
    private const string Endpoint = "http://localhost:4317";

    // The capability that UseFunctionsWorkerDefaults adds: it tells the host to stop sending telemetry on behalf of the
    // worker
    private const string WorkerReportsForItself = "WorkerOpenTelemetryEnabled";

    // A made-up key and an address where nothing listens
    private const string InsightsConnection =
        "InstrumentationKey=00000000-0000-0000-0000-000000000001;IngestionEndpoint=https://localhost:1/";

    [Theory]
    [InlineData(null)]
    [InlineData("")]
    [InlineData(" ")]
    public void Without_an_endpoint_or_a_connection_nothing_is_registered(string? endpoint)
    {
        HostApplicationBuilder builder = CreateBuilder(endpoint);
        ServiceDescriptor[] before = [.. builder.Services];

        builder.AddObservability();

        Assert.Equal(before, builder.Services);
    }

    [Fact]
    public void With_the_endpoint_traces_and_metrics_are_collected()
    {
        HostApplicationBuilder builder = CreateBuilder(Endpoint);

        builder.AddObservability();

        using IHost host = builder.Build();
        Assert.NotNull(host.Services.GetService<TracerProvider>());
        Assert.NotNull(host.Services.GetService<MeterProvider>());
    }

    [Theory]
    [InlineData("SignalLog.Adapters")]
    [InlineData("Azure.Messaging.ServiceBus.ServiceBusSender")]
    [InlineData("Azure.Cosmos.Operation")]
    public void With_the_endpoint_the_sources_on_the_path_of_a_tick_are_recorded(string sourceName)
    {
        HostApplicationBuilder builder = CreateBuilder(Endpoint);
        builder.AddObservability();
        using IHost host = builder.Build();
        _ = host.Services.GetRequiredService<TracerProvider>();

        using ActivitySource source = new(sourceName);

        Assert.True(source.HasListeners());
    }

    [Theory]
    [InlineData(null)]
    [InlineData(Endpoint)]
    public void The_metrics_of_signallog_are_collected_in_both_cases(string? endpoint)
    {
        HostApplicationBuilder builder = CreateBuilder(endpoint, InsightsConnection);
        builder.AddObservability();
        using IHost host = builder.Build();
        _ = host.Services.GetRequiredService<MeterProvider>();

        using Meter meter = new("SignalLog.Ingestion");

        Assert.True(meter.CreateCounter<long>("probe").Enabled);
    }

    // In Azure the host sends the exceptions and warnings of the functions; with the capability they would be lost
    [Fact]
    public void In_Azure_only_metrics_leave_the_worker_and_the_host_keeps_sending_its_logs()
    {
        HostApplicationBuilder builder = CreateBuilder(null, InsightsConnection);

        builder.AddObservability();

        using IHost host = builder.Build();
        Assert.NotNull(host.Services.GetService<MeterProvider>());
        Assert.Null(host.Services.GetService<TracerProvider>());
        Assert.Empty(host.Services.GetServices<ILoggerProvider>().OfType<OpenTelemetryLoggerProvider>());
        Assert.DoesNotContain(WorkerReportsForItself, GetCapabilities(host));
    }

    // With both set, a local run must not write to the component of prod
    [Fact]
    public void Under_Aspire_the_worker_reports_for_itself()
    {
        HostApplicationBuilder builder = CreateBuilder(Endpoint, InsightsConnection);

        builder.AddObservability();

        using IHost host = builder.Build();
        Assert.NotNull(host.Services.GetService<TracerProvider>());
        Assert.Contains(WorkerReportsForItself, GetCapabilities(host));
    }

    [Theory]
    [InlineData("http://127.0.0.1:60844/AzureFunctionsRpcMessages.FunctionRpc/EventStream", false)]
    [InlineData("http://localhost:7071/v1/ticks", true)]
    public void The_connection_to_the_functions_host_is_not_traced(string address, bool expected)
    {
        Assert.Equal(expected, OpenTelemetryExtensions.IsApplicationRequest(new Uri(address)));
    }

    // A newer major version in the package of a function app replaces the assembly of the runtime in prod
    [Fact]
    public void The_diagnostics_library_is_the_one_of_the_runtime()
    {
        Version? version = typeof(ActivitySource).Assembly.GetName().Version;

        Assert.Equal(Environment.Version.Major, version?.Major);
    }

    private static IEnumerable<string> GetCapabilities(IHost host)
    {
        return host.Services.GetRequiredService<IOptions<WorkerOptions>>().Value.Capabilities.Keys;
    }

    private static HostApplicationBuilder CreateBuilder(string? endpoint, string? insightsConnection = null)
    {
        HostApplicationBuilder builder = Host.CreateApplicationBuilder();
        builder.Configuration[EnvironmentVariables.OtlpEndpoint] = endpoint;
        builder.Configuration[EnvironmentVariables.ApplicationInsightsConnection] = insightsConnection;

        return builder;
    }
}
