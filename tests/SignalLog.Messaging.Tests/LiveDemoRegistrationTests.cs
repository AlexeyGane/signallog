using Azure.Messaging.ServiceBus;

using Microsoft.Azure.Cosmos;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;

using SignalLog.Contracts;
using SignalLog.Store;

namespace SignalLog.Messaging.Tests;

// ADR 0024: the API and the replay adapter register the live demo through the same method; nothing connects here
public sealed class LiveDemoRegistrationTests
{
    private const string Section = "Cosmos";

    [Fact]
    public async Task The_store_gets_the_database_of_the_settings()
    {
        await using ServiceProvider services = CreateServices();

        (CosmosClient client, string databaseName) = services.CreateCosmosStore(static (c, name) => (c, name));

        Assert.Equal("test-database", databaseName);
        Assert.Same(services.GetRequiredService<CosmosClient>(), client);
    }

    [Fact]
    public async Task The_live_demo_has_one_state_store_and_one_scheduler()
    {
        await using ServiceProvider services = CreateServices();

        IDemoStateStore store = services.GetRequiredService<IDemoStateStore>();
        IReplaySlotScheduler scheduler = services.GetRequiredService<IReplaySlotScheduler>();

        _ = Assert.IsType<CosmosDemoStateStore>(store);
        _ = Assert.IsType<ServiceBusReplaySlotScheduler>(scheduler);
        Assert.Same(store, services.GetRequiredService<IDemoStateStore>());
        Assert.Same(scheduler, services.GetRequiredService<IReplaySlotScheduler>());
    }

    private static ServiceProvider CreateServices()
    {
        // A key of the right form; the clients connect only when they are used
        string key = Convert.ToBase64String(new byte[64]);
        IConfiguration configuration = new ConfigurationBuilder()
            .AddInMemoryCollection(
            [
                new($"{Section}:ConnectionString", $"AccountEndpoint=https://localhost:8081/;AccountKey={key};"),
                new($"{Section}:DatabaseName", "test-database"),
            ])
            .Build();

        return new ServiceCollection()
            .AddSingleton(configuration)
            .AddSingleton(new ServiceBusClient("Endpoint=sb://localhost;SharedAccessKeyName=test;SharedAccessKey=test"))
            .AddCosmosClient(Section)
            .AddLiveDemo()
            .BuildServiceProvider();
    }
}
