using Aspire.Hosting.Azure;

using SignalLog.AppHost;

// The whole chain on one machine (ADR 0028): adapter -> ingress -> Service Bus -> ingestion -> Cosmos DB, with the
// Query API and the web UI that read it. Local runs only; SignalLog is not published through Aspire
IDistributedApplicationBuilder builder = DistributedApplication.CreateBuilder(args);

string localFolder = Path.GetFullPath(Path.Combine(builder.AppHostDirectory, ".."));

// What runs outside Aspire has to be ready first: Service Bus and Azurite need Docker, and the apps need the database
if (builder.ExecutionContext.IsRunMode)
{
    PlatformScript.EnsureDocker(localFolder);
    PlatformScript.EnsureCosmos(localFolder);
}

// The host storage of the function apps: one Azurite container for the four of them
IResourceBuilder<AzureStorageResource> storage = builder.AddAzureStorage("storage").RunAsEmulator();

// The topology of eng/local: the topic price-ticks, its subscriptions and the queue replay-demo (ADR 0009, ADR 0024)
IResourceBuilder<AzureServiceBusResource> serviceBus = builder
    .AddAzureServiceBus("servicebus")
    .RunAsEmulator(emulator => emulator.WithConfigurationFile(Path.Combine(localFolder, "servicebus-config.json")));

// The Cosmos DB emulator for Windows, outside Aspire: with the Linux emulator, the .NET SDK has no bulk mode and there
// are no composite indexes [ms-cosmos-emulator-linux]
// [ms-cosmos-emulator-linux]: https://learn.microsoft.com/azure/cosmos-db/emulator-linux
IResourceBuilder<ConnectionStringResource> cosmos = builder.AddConnectionString(
    "cosmosdb",
    ReferenceExpression.Create($"AccountEndpoint={CosmosEmulator.Endpoint};AccountKey={CosmosEmulator.Key};"));

// Four function apps, each a process of its own with its own connections
IResourceBuilder<AzureFunctionsProjectResource> ingress = builder
    .AddFunctionApp<Projects.SignalLog_Ingress>("ingress", storage)
    .WithServiceBus(serviceBus);

// Writes the ticks and the latest prices
_ = builder
    .AddFunctionApp<Projects.SignalLog_Ingestion>("ingestion", storage)
    .WithServiceBus(serviceBus)
    .WithCosmosDb(cosmos);

// Reads the business day calendars (ADR 0025) and the state of the live demo (ADR 0024)
_ = builder
    .AddFunctionApp<Projects.SignalLog_Adapters>("adapters", storage)
    .WithServiceBus(serviceBus)
    .WithCosmosDb(cosmos)
    .WithEnvironment(AppSettingNames.IngressBaseAddress, $"{ingress.GetEndpoint("http")}/")
    .WithEnvironment(AppSettingNames.ReplayAdapterSchedule, LocalValues.ReplayAdapterSchedule)
    .WithEnvironment(
        AppSettingNames.DemoTicksPerSecond,
        builder.Configuration[LocalValues.DemoTicksPerSecondVariable] ?? LocalValues.DefaultDemoTicksPerSecond)
    .WaitFor(ingress);

// Reads the prices and the bars, and keeps the state of the live demo
IResourceBuilder<AzureFunctionsProjectResource> api = builder
    .AddFunctionApp<Projects.SignalLog_Api>("api", storage)
    .WithServiceBus(serviceBus)
    .WithCosmosDb(cosmos)
    .WithEnvironment(AppSettingNames.DemoIdleMinutes, LocalValues.DemoIdleMinutes);

// npm ci stays with the owner and the post-checkout hook (ADR 0027), so F5 never changes package-lock.json. The port is
// fixed: the API allows only this origin (CORS), and vite.config.ts stops when the port is taken
_ = builder
    .AddViteApp("web", Path.Combine(localFolder, "..", "..", "src", "SignalLog.Web"))
    .WithNpm(install: false)
    .WithEndpoint("http", static endpoint =>
    {
        endpoint.Port = LocalValues.WebPort;
        endpoint.TargetPort = LocalValues.WebPort;
        endpoint.IsProxied = false;
    })
    .WithEnvironment(AppSettingNames.ViteQueryUrl, $"{api.GetEndpoint("http")}/v1")
    .WithEnvironment(AppSettingNames.ViteDemoUrl, $"{api.GetEndpoint("http")}/v1/demo")
    .WaitFor(api)
    .OpenWhenApiAnswers(api.GetEndpoint("http"));

builder.Build().Run();
