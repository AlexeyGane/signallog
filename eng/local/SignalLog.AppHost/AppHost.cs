using Aspire.Hosting.Azure;

using SignalLog.AppHost;

// The whole chain on one machine (ADR 0028): adapter -> ingress -> Service Bus -> ingestion -> Cosmos DB, with the
// Query API and the web UI that read it. Local runs only; SignalLog is not published through Aspire
IDistributedApplicationBuilder builder = DistributedApplication.CreateBuilder(args);

string localFolder = Path.GetFullPath(Path.Combine(builder.AppHostDirectory, ".."));

// Before Aspire looks for Docker: Service Bus and Azurite run in containers
if (builder.ExecutionContext.IsRunMode)
{
    DockerEngine.EnsureStarted(localFolder);
}

// The host storage of the function apps: one Azurite container for the four of them
IResourceBuilder<AzureStorageResource> storage = builder.AddAzureStorage("storage").RunAsEmulator();

// The topology of eng/local: the topic price-ticks, its subscriptions and the queue replay-demo (ADR 0009, ADR 0024)
IResourceBuilder<AzureServiceBusResource> serviceBus = builder
    .AddAzureServiceBus("servicebus")
    .RunAsEmulator(emulator => emulator.WithConfigurationFile(Path.Combine(localFolder, "servicebus-config.json")));

// The Cosmos DB emulator for Windows, outside Aspire: with the Linux emulator, the .NET SDK has no bulk mode and there
// are no composite indexes [ms-cosmos-emulator-linux]. The setup starts it when it does not answer and creates the
// database, the containers and the reference data; it ends, and the apps that need the database wait for that
IResourceBuilder<ExecutableResource> cosmosSetup = builder.AddExecutable(
    "cosmosdb-setup",
    PlatformScript.Shell,
    localFolder,
    PlatformScript.CosmosOnly);
IResourceBuilder<ConnectionStringResource> cosmos = builder.AddConnectionString(
    "cosmosdb",
    ReferenceExpression.Create($"AccountEndpoint={CosmosEmulator.Endpoint};AccountKey={CosmosEmulator.Key};"));

IResourceBuilder<AzureFunctionsProjectResource> ingress = builder
    .AddAzureFunctionsProject<Projects.SignalLog_Ingress>("ingress")
    .WithHostStorage(storage)
    .WithAzureSdkTracing()
    .WithServiceBusClient(serviceBus);

_ = builder
    .AddAzureFunctionsProject<Projects.SignalLog_Ingestion>("ingestion")
    .WithHostStorage(storage)
    .WithAzureSdkTracing()
    .WithServiceBusTrigger(serviceBus)
    .WithCosmosDb(cosmos, cosmosSetup);

_ = builder
    .AddAzureFunctionsProject<Projects.SignalLog_Adapters>("adapters")
    .WithHostStorage(storage)
    .WithAzureSdkTracing()
    .WithServiceBusTrigger(serviceBus)
    .WithServiceBusClient(serviceBus)
    .WithCosmosDb(cosmos, cosmosSetup)
    .WithEnvironment(AppSettingNames.IngressBaseAddress, $"{ingress.GetEndpoint("http")}/")
    .WithEnvironment(AppSettingNames.ReplayAdapterSchedule, LocalValues.ReplayAdapterSchedule)
    .WaitFor(ingress);

IResourceBuilder<AzureFunctionsProjectResource> api = builder
    .AddAzureFunctionsProject<Projects.SignalLog_Api>("api")
    .WithHostStorage(storage)
    .WithAzureSdkTracing()
    .WithServiceBusClient(serviceBus)
    .WithCosmosDb(cosmos, cosmosSetup)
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
    .WaitFor(api);

builder.Build().Run();
