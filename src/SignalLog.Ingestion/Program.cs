using Microsoft.Azure.Functions.Worker.Builder;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting;

using SignalLog.Ingestion;
using SignalLog.Ingestion.Core;
using SignalLog.Observability;
using SignalLog.Store;

FunctionsApplicationBuilder builder = FunctionsApplication.CreateBuilder(args);

// Local runs only: the host window is titled with the path of dotnet; the project name tells the windows apart
LocalConsole.SetTitle(typeof(Program).Assembly);

// Under Aspire: traces, metrics and logs over OTLP (ADR 0028); in Azure: the metrics to Azure Monitor (ADR 0007)
builder.AddObservability();

// The Cosmos DB account from its section (AppSettings.Cosmos): the emulator locally, managed identity in Azure;
// one client per process, the store is a singleton over it
builder.Services.AddCosmosClient(AppSettings.Cosmos);
builder.Services.AddSingleton<ITickStore>(static services => services.CreateCosmosStore(
    static (client, databaseName) => new CosmosTickStore(client, databaseName)));
builder.Services.AddSingleton<TickPersistenceHandler>();
builder.Services.AddSingleton(TimeProvider.System);
builder.Services.AddSingleton<IngestionMetrics>();

builder.Build().Run();
