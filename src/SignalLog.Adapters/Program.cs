using Microsoft.Azure.Functions.Worker.Builder;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting;
using Microsoft.Extensions.Options;

using SignalLog.Adapters;
using SignalLog.Adapters.Core;
using SignalLog.Contracts;
using SignalLog.Observability;

FunctionsApplicationBuilder builder = FunctionsApplication.CreateBuilder(args);

// Local runs only: the host window is titled with the path of dotnet; the project name tells the windows apart
LocalConsole.SetTitle(typeof(Program).Assembly);

const string ingressBaseAddress = $"{AppSettings.Ingress}__{nameof(IngressOptions.BaseAddress)}";
const string ingressLifetime = $"{AppSettings.Ingress}__{nameof(IngressOptions.PooledConnectionLifetime)}";
const string baseAddressMessage = $"The app setting {ingressBaseAddress} must be an absolute URL ending in a slash.";
const string lifetimeMessage = $"The app setting {ingressLifetime} must be a positive time span, such as 00:02:00.";

// Checked when the first run needs it, not at start, so the host starts without the setting
builder.Services
    .AddOptions<IngressOptions>()
    .BindConfiguration(AppSettings.Ingress)
    .Validate(static options => options.HasValidBaseAddress(), baseAddressMessage)
    .Validate(static options => options.HasValidPooledConnectionLifetime(), lifetimeMessage);

builder.Services.AddSingleton(TimeProvider.System);
builder.Services.AddSingleton(new ReplayOptions());
builder.Services.AddSingleton<ReplaySource>();
builder.Services.AddSingleton<ITickPublisher>(static services =>
{
    IngressOptions options = services.GetRequiredService<IOptions<IngressOptions>>().Value;
    Uri endpoint = new(options.BaseAddress!, IngressRoutes.TicksV1);

    // One long-lived client per process; the pooled connection lifetime lets it follow DNS changes
    HttpClient client = new(new SocketsHttpHandler { PooledConnectionLifetime = options.PooledConnectionLifetime });

    return new HttpTickPublisher(client, endpoint);
});

builder.Build().Run();
