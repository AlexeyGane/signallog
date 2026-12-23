using Azure.Messaging.ServiceBus;

using Microsoft.Extensions.DependencyInjection;

using SignalLog.Contracts;

namespace SignalLog.Store;

/// <summary>
/// Registers what the API and the replay adapter share of the live demo (ADR 0024).
/// </summary>
public static class LiveDemoServiceCollectionExtensions
{
    /// <summary>
    /// Registers the state of the demo in the container demo and the scheduler of the replay slots on the queue
    /// replay-demo. The Cosmos DB client and the <see cref="ServiceBusClient"/> are registered by the app.
    /// </summary>
    public static IServiceCollection AddLiveDemo(this IServiceCollection services)
    {
        ArgumentNullException.ThrowIfNull(services);

        _ = services.AddSingleton<IDemoStateStore>(static provider => provider.CreateCosmosStore(
            static (client, databaseName) => new CosmosDemoStateStore(client, databaseName)));

        return services.AddSingleton<IReplaySlotScheduler>(static provider => new ServiceBusReplaySlotScheduler(
            provider.GetRequiredService<ServiceBusClient>().CreateSender(ServiceBusEntities.ReplayDemoQueue)));
    }
}
