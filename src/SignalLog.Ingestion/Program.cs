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
builder.Services.AddSingleton<TickMessageHandler>();
builder.Services.AddSingleton(TimeProvider.System);

const string warmTarget = $"{AppSettings.TickAge}__{nameof(TickAgeOptions.WarmTarget)}";
const string coldStartTarget = $"{AppSettings.TickAge}__{nameof(TickAgeOptions.ColdStartTarget)}";
const string bucketBounds = $"{AppSettings.TickAge}__{nameof(TickAgeOptions.BucketBounds)}";
const string targetsMessage =
    $"The app settings {warmTarget} and {coldStartTarget} must be positive time spans, the second one longer.";
const string boundsMessage =
    $"The app setting {bucketBounds} must be positive, increasing seconds, such as 0.1, 0.5, 1.";

// Checked at start, not at the first tick: a wrong setting of a metric must not send ticks to the dead-letter queue
builder.Services
    .AddOptions<TickAgeOptions>()
    .BindConfiguration(AppSettings.TickAge)
    .Validate(static options => options.HasValidTargets(), targetsMessage)
    .Validate(static options => options.HasValidBucketBounds(), boundsMessage)
    .ValidateOnStart();
builder.Services.AddSingleton<IngestionMetrics>();

const string historyTimeLimit = $"{AppSettings.Persist}__{nameof(PersistOptions.HistoryTimeLimit)}";
const string totalTimeLimit = $"{AppSettings.Persist}__{nameof(PersistOptions.TotalTimeLimit)}";
const string maxBodyBytes = $"{AppSettings.Persist}__{nameof(PersistOptions.MaxBodyBytes)}";
const string timeLimitsMessage =
    $"The app settings {historyTimeLimit} and {totalTimeLimit} must be positive time spans, the second one longer.";
const string maxBodyBytesMessage = $"The app setting {maxBodyBytes} must be positive.";

builder.Services
    .AddOptions<PersistOptions>()
    .BindConfiguration(AppSettings.Persist)
    .Validate(static options => options.HasValidTimeLimits(), timeLimitsMessage)
    .Validate(static options => options.MaxBodyBytes > 0, maxBodyBytesMessage)
    .ValidateOnStart();

builder.Build().Run();
