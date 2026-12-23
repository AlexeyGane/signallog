using Azure.Identity;
using Azure.Messaging.ServiceBus;

using Microsoft.Azure.Cosmos;
using Microsoft.Azure.Functions.Worker.Builder;
using Microsoft.Extensions.Azure;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting;
using Microsoft.Extensions.Options;

using SignalLog.Api;
using SignalLog.Api.Core;
using SignalLog.Contracts;
using SignalLog.Observability;
using SignalLog.Store;

const string queryLimitMessage = $"Set {AppSettings.Query}__{nameof(QueryOptions.MaxTicksPerRequest)} to 1 or more.";
const string demoMessage =
    $"The app settings {AppSettings.Demo}__* need positive times and quotas of 0 minutes or more.";

FunctionsApplicationBuilder builder = FunctionsApplication.CreateBuilder(args);

// Local runs only: the host window is titled with the path of dotnet; the project name tells the windows apart
LocalConsole.SetTitle(typeof(Program).Assembly);

// Under Aspire only: traces, metrics and logs over OTLP; without the endpoint of Aspire nothing is added (ADR 0028)
builder.AddObservability();

builder.ConfigureFunctionsWebApplication();

// The Cosmos DB account from its section (AppSettings.Cosmos): the emulator locally, managed identity in Azure;
// one client per process, the store and the queries are singletons over it
builder.Services.AddCosmosClient(AppSettings.Cosmos);
builder.Services
    .AddOptions<QueryOptions>()
    .BindConfiguration(AppSettings.Query)
    .Validate(static options => options.MaxTicksPerRequest >= 1, queryLimitMessage)
    .ValidateOnStart();
builder.Services.AddSingleton<IPriceStore>(static services =>
{
    string databaseName = services.GetRequiredService<IOptions<CosmosOptions>>().Value.DatabaseName;

    return new CosmosPriceStore(services.GetRequiredService<CosmosClient>(), databaseName);
});
builder.Services.AddSingleton(static services => new PriceQueries(
    services.GetRequiredService<IPriceStore>(),
    services.GetRequiredService<IOptions<QueryOptions>>().Value));

// The live demo (ADR 0024): its numbers and kill switch from the app settings, its state in the container demo, and the
// queue replay-demo where it schedules the slots of the replay adapter
builder.Services.AddSingleton(TimeProvider.System);
builder.Services
    .AddOptions<DemoOptions>()
    .BindConfiguration(AppSettings.Demo)
    .Validate(static options => options.IsValid(), demoMessage)
    .ValidateOnStart();
builder.Services.AddSingleton<IDemoStateStore>(static services =>
{
    string databaseName = services.GetRequiredService<IOptions<CosmosOptions>>().Value.DatabaseName;

    return new CosmosDemoStateStore(services.GetRequiredService<CosmosClient>(), databaseName);
});
builder.Services.AddSingleton(static services => new DemoLeases(
    services.GetRequiredService<IDemoStateStore>(),
    services.GetRequiredService<IOptions<DemoOptions>>().Value,
    services.GetRequiredService<TimeProvider>()));

// The Service Bus client from its section (AppSettings.ServiceBus): the emulator locally, managed identity in Azure
IConfigurationSection serviceBus = builder.Configuration.GetSection(AppSettings.ServiceBus);
builder.Services.AddAzureClients(clients =>
{
    _ = clients.AddServiceBusClient(serviceBus);
    _ = clients.UseCredential(new ManagedIdentityCredential(ManagedIdentityId.SystemAssigned));
});
builder.Services.AddSingleton<IReplaySlotScheduler>(static services => new ServiceBusReplaySlotScheduler(
    services.GetRequiredService<ServiceBusClient>().CreateSender(ServiceBusEntities.ReplayDemoQueue)));
builder.Services.AddSingleton<DemoAnswers>();

builder.Build().Run();
