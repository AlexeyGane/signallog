using Microsoft.Azure.Cosmos;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Options;

namespace SignalLog.Store;

/// <summary>
/// Registers the operational store's Cosmos DB client in a function app, the same way in every app that uses it.
/// </summary>
public static class CosmosServiceCollectionExtensions
{
    /// <summary>
    /// Binds <see cref="CosmosOptions"/> to the app settings section <paramref name="section"/>, checks them when the
    /// host starts, and registers one <see cref="CosmosClient"/> for the process, as the
    /// Cosmos DB SDK recommends: the emulator locally, the system-assigned managed identity in Azure (ADR 0005).
    /// </summary>
    public static IServiceCollection AddCosmosClient(this IServiceCollection services, string section)
    {
        ArgumentNullException.ThrowIfNull(services);
        ArgumentException.ThrowIfNullOrWhiteSpace(section);

        // A missing or doubled setting stops the host at start, not at the first message or request
        _ = services
            .AddOptions<CosmosOptions>()
            .BindConfiguration(section)
            .Validate(static options => options.HasOneConnection(), FormatOneConnectionMessage(section))
            .ValidateOnStart();

        return services.AddSingleton(
            static provider => CosmosClients.Create(provider.GetRequiredService<IOptions<CosmosOptions>>().Value));
    }

    /// <summary>
    /// Creates a store over the registered client and the database that <see cref="CosmosOptions"/> name.
    /// </summary>
    public static TStore CreateCosmosStore<TStore>(
        this IServiceProvider services,
        Func<CosmosClient, string, TStore> create)
    {
        ArgumentNullException.ThrowIfNull(services);
        ArgumentNullException.ThrowIfNull(create);

        string databaseName = services.GetRequiredService<IOptions<CosmosOptions>>().Value.DatabaseName;

        return create(services.GetRequiredService<CosmosClient>(), databaseName);
    }

    // Names the app settings as they are written in Azure and in local.settings.json, with a double underscore
    private static string FormatOneConnectionMessage(string section)
    {
        string connectionString = $"{section}__{nameof(CosmosOptions.ConnectionString)}";
        string accountEndpoint = $"{section}__{nameof(CosmosOptions.AccountEndpoint)}";

        return $"Set either the app setting {connectionString} or {accountEndpoint}, not both.";
    }
}
