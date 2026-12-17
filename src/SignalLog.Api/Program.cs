using Microsoft.Azure.Cosmos;
using Microsoft.Azure.Functions.Worker.Builder;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting;
using Microsoft.Extensions.Options;

using SignalLog.Api;
using SignalLog.Api.Core;
using SignalLog.Observability;
using SignalLog.Store;

const string queryLimitMessage = $"Set {AppSettings.Query}__{nameof(QueryOptions.MaxTicksPerRequest)} to 1 or more.";

FunctionsApplicationBuilder builder = FunctionsApplication.CreateBuilder(args);

// Local runs only: the host window is titled with the path of dotnet; the project name tells the windows apart
LocalConsole.SetTitle(typeof(Program).Assembly);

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

builder.Build().Run();
