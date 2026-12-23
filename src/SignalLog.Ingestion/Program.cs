using Microsoft.Azure.Cosmos;
using Microsoft.Azure.Functions.Worker.Builder;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting;
using Microsoft.Extensions.Options;

using SignalLog.Ingestion;
using SignalLog.Ingestion.Core;
using SignalLog.Observability;
using SignalLog.Store;

FunctionsApplicationBuilder builder = FunctionsApplication.CreateBuilder(args);

// Local runs only: the host window is titled with the path of dotnet; the project name tells the windows apart
LocalConsole.SetTitle(typeof(Program).Assembly);

// Under Aspire only: traces, metrics and logs over OTLP; without the endpoint of Aspire nothing is added (ADR 0028)
builder.AddObservability();

// The Cosmos DB account from its section (AppSettings.Cosmos): the emulator locally, managed identity in Azure;
// one client per process, the store is a singleton over it
builder.Services.AddCosmosClient(AppSettings.Cosmos);
builder.Services.AddSingleton<ITickStore>(static services =>
{
    string databaseName = services.GetRequiredService<IOptions<CosmosOptions>>().Value.DatabaseName;

    return new CosmosTickStore(services.GetRequiredService<CosmosClient>(), databaseName);
});
builder.Services.AddSingleton<TickPersistenceHandler>();

builder.Build().Run();
