using System.Diagnostics;

using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting;

using OpenTelemetry.Metrics;
using OpenTelemetry.Trace;

namespace SignalLog.Observability.Tests;

// ADR 0028: the telemetry of the worker goes to Aspire, and prod, where the endpoint is not set, stays as it is
public sealed class OpenTelemetryExtensionsTests
{
    private const string Endpoint = "http://localhost:4317";

    [Theory]
    [InlineData(null)]
    [InlineData("")]
    [InlineData(" ")]
    public void Without_the_endpoint_nothing_is_registered(string? endpoint)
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

    private static HostApplicationBuilder CreateBuilder(string? endpoint)
    {
        HostApplicationBuilder builder = Host.CreateApplicationBuilder();
        builder.Configuration[EnvironmentVariables.OtlpEndpoint] = endpoint;

        return builder;
    }
}
