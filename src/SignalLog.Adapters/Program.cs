using Azure.Core;
using Azure.Identity;

using Microsoft.Azure.Functions.Worker.Builder;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting;
using Microsoft.Extensions.Options;

using SignalLog.Adapters;
using SignalLog.Adapters.Core;
using SignalLog.Contracts;
using SignalLog.Domain;
using SignalLog.Messaging;
using SignalLog.Observability;
using SignalLog.Store;

FunctionsApplicationBuilder builder = FunctionsApplication.CreateBuilder(args);

// Local runs only: the host window is titled with the path of dotnet; the project name tells the windows apart
LocalConsole.SetTitle(typeof(Program).Assembly);

// Under Aspire: traces, metrics and logs over OTLP (ADR 0028); in Azure: the metrics to Azure Monitor (ADR 0007)
builder.AddObservability();

const string ingressBaseAddress = $"{AppSettings.Ingress}__{nameof(IngressOptions.BaseAddress)}";
const string ingressLifetime = $"{AppSettings.Ingress}__{nameof(IngressOptions.PooledConnectionLifetime)}";
const string ingressAudience = $"{AppSettings.Ingress}__{nameof(IngressOptions.Audience)}";
const string ingressRefresh = $"{AppSettings.Ingress}__{nameof(IngressOptions.TokenRefreshBeforeExpiry)}";
const string baseAddressMessage = $"The app setting {ingressBaseAddress} must be an absolute URL ending in a slash.";
const string lifetimeMessage = $"The app setting {ingressLifetime} must be a positive time span, such as 00:02:00.";
const string audienceMessage = $"The app setting {ingressAudience} must be empty or an absolute URI (api://<ID>).";
const string demoRate = $"{AppSettings.Demo}__{nameof(ReplayDemoOptions.TicksPerSecond)}";
const string demoInFlight = $"{AppSettings.Demo}__{nameof(ReplayDemoOptions.MaxInFlight)}";
const string demoInFlightMessage = $"The app setting {demoInFlight} must be 1 or more.";
const string demoLateness = $"{AppSettings.Demo}__{nameof(ReplayDemoOptions.MaxLateness)}";
const string demoLatenessMessage = $"The app setting {demoLateness} must be a time span, such as 00:00:02.";
const string fastLayers = $"{AppSettings.Replay}__{nameof(ReplayOptions.FastLayers)}";
const string fastLayersMessage = $"The app setting {fastLayers} must be like 2:1, 15:3 and stay inside the band.";
const string demoSlot = $"{AppSettings.Demo}__{nameof(ReplayDemoOptions.SlotLength)}";
const string refreshMessage = $"The app setting {ingressRefresh} must be a positive time span, such as 00:05:00.";

string demoRateMessage = $"The app setting {demoRate} must be 1 to {ReplayDemoOptions.MaxTicksPerSecond}.";
string demoSlotMessage = $"The app setting {demoSlot} must be whole seconds up to {ReplayDemoSlots.MaxSlotLength}.";

// Checked when the first run needs it, not at start, so the host starts without the setting
builder.Services
    .AddOptions<IngressOptions>()
    .BindConfiguration(AppSettings.Ingress)
    .Validate(static options => options.HasValidBaseAddress(), baseAddressMessage)
    .Validate(static options => options.HasValidPooledConnectionLifetime(), lifetimeMessage)
    .Validate(static options => options.HasValidAudience(), audienceMessage)
    .Validate(static options => options.HasValidTokenRefreshBeforeExpiry(), refreshMessage);

builder.Services.AddSingleton(TimeProvider.System);
builder.Services
    .AddOptions<ReplayOptions>()
    .BindConfiguration(AppSettings.Replay)
    .Validate(static options => options.HasValidFastLayers(), fastLayersMessage);
builder.Services.AddSingleton(static services => services.GetRequiredService<IOptions<ReplayOptions>>().Value);
builder.Services.AddSingleton<AdapterMetrics>();

// The business day calendars of the reference data (ADR 0025): one point read per calendar a day, through the Cosmos DB
// account from its section (AppSettings.Cosmos), the emulator locally and the managed identity in Azure
builder.Services.AddCosmosClient(AppSettings.Cosmos);
builder.Services.AddSingleton<IBusinessCalendarSource>(static services =>
{
    CosmosBusinessCalendarSource store = services.CreateCosmosStore(
        static (client, databaseName) => new CosmosBusinessCalendarSource(client, databaseName));

    return new CachingBusinessCalendarSource(
        store,
        services.GetRequiredService<TimeProvider>(),
        services.GetRequiredService<ReplayOptions>().CalendarCacheDuration);
});
builder.Services.AddSingleton<ReplaySource>();
builder.Services.AddSingleton<ITickPublisher>(static services =>
{
    IngressOptions options = services.GetRequiredService<IOptions<IngressOptions>>().Value;
    Uri endpoint = new(options.BaseAddress!, IngressRoutes.TicksV1);

    // One long-lived client per process; the pooled connection lifetime lets it follow DNS changes
    HttpMessageHandler handler = new SocketsHttpHandler { PooledConnectionLifetime = options.PooledConnectionLifetime };

    // In Azure every request carries a token of the managed identity of the app for the gateway (ADR 0005)
    if (options.Audience is not null)
    {
        ManagedIdentityCredential credential = new(ManagedIdentityId.SystemAssigned);
        TokenRequestContext context = new([options.GetTokenScope()]);
        handler = new BearerTokenHandler(
            async cancellationToken =>
            {
                AccessToken token = await credential.GetTokenAsync(context, cancellationToken).ConfigureAwait(false);
                return new BearerToken(token.Token, token.ExpiresOn);
            },
            options.TokenRefreshBeforeExpiry,
            services.GetRequiredService<TimeProvider>())
        {
            InnerHandler = handler,
        };
    }

    HttpClient client = new(handler);

    return new HttpTickPublisher(client, endpoint);
});

// The live demo (ADR 0024): the end of its lease from the container demo, the queue replay-demo for the next slot,
// the kill switch Demo__Enabled, and the rate and limits of the ticks in ReplayDemoOptions
builder.Services.AddOptions<DemoSwitch>().BindConfiguration(AppSettings.Demo);
builder.Services
    .AddOptions<ReplayDemoOptions>()
    .BindConfiguration(AppSettings.Demo)
    .Validate(static options => options.HasValidTicksPerSecond(), demoRateMessage)
    .Validate(static options => options.HasValidMaxInFlight(), demoInFlightMessage)
    .Validate(static options => options.HasValidMaxLateness(), demoLatenessMessage)
    .Validate(static options => options.HasValidSlotLength(), demoSlotMessage);
builder.Services.AddSingleton<IDemoLeaseSource, StoreDemoLeaseSource>();

// The same section as the trigger (AppSettings.ServiceBus): a connection string locally, the namespace and the managed
// identity in Azure
builder.Services.AddServiceBusClient(builder.Configuration, AppSettings.ServiceBus);
builder.Services.AddLiveDemo();
builder.Services.AddSingleton(static services => new ReplayDemoStep(
    services.GetRequiredService<IDemoLeaseSource>(),
    services.GetRequiredService<IReplaySlotScheduler>(),
    services.GetRequiredService<ReplaySource>(),
    services.GetRequiredService<ITickPublisher>(),
    services.GetRequiredService<IOptions<ReplayDemoOptions>>().Value,
    services.GetRequiredService<AdapterMetrics>(),
    services.GetRequiredService<TimeProvider>()));

builder.Build().Run();
