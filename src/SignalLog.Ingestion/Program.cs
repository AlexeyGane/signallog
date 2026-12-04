using Azure.Identity;

using Microsoft.Azure.Cosmos;
using Microsoft.Azure.Functions.Worker.Builder;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting;
using Microsoft.Extensions.Options;

using SignalLog.Ingestion;
using SignalLog.Ingestion.Core;
using SignalLog.Observability;

const string cosmosConnectionString = $"{AppSettings.Cosmos}__{nameof(CosmosOptions.ConnectionString)}";
const string cosmosEndpoint = $"{AppSettings.Cosmos}__{nameof(CosmosOptions.AccountEndpoint)}";
const string connectionMessage = $"Set exactly one of the app settings {cosmosConnectionString} and {cosmosEndpoint}.";

FunctionsApplicationBuilder builder = FunctionsApplication.CreateBuilder(args);

// Local runs only: the host window is titled with the path of dotnet; the project name tells the windows apart
LocalConsole.SetTitle(typeof(Program).Assembly);

// The Cosmos DB account from its section (AppSettings.Cosmos): the emulator locally, managed identity in Azure
builder.Services
    .AddOptions<CosmosOptions>()
    .BindConfiguration(AppSettings.Cosmos)
    .Validate(static options => options.HasOneConnection(), connectionMessage);

// One client per process, as the Cosmos DB SDK recommends; the store is a singleton over it
builder.Services.AddSingleton(static services =>
{
    CosmosOptions options = services.GetRequiredService<IOptions<CosmosOptions>>().Value;

    return options.ConnectionString is { Length: > 0 } connectionString
        ? CosmosClients.Create(connectionString)
        : CosmosClients.Create(
            options.AccountEndpoint!, new ManagedIdentityCredential(ManagedIdentityId.SystemAssigned));
});
builder.Services.AddSingleton<ITickStore>(static services =>
{
    string databaseName = services.GetRequiredService<IOptions<CosmosOptions>>().Value.DatabaseName;

    return new CosmosTickStore(services.GetRequiredService<CosmosClient>(), databaseName);
});
builder.Services.AddSingleton<TickPersistenceHandler>();

builder.Build().Run();
