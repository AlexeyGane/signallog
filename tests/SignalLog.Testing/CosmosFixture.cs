using Microsoft.Azure.Cosmos;

using SignalLog.Observability;
using SignalLog.Store;

namespace SignalLog.Testing;

// The Cosmos DB of the integration tests, shared by every *.IntegrationTests project: one client per test class and a
// database of its own, so the tests never touch the data of the local app; null when no account is configured, and
// every test then skips
public sealed class CosmosFixture : IAsyncLifetime
{
    // The emulator's connection string is in eng/local/README.md
    private const string ConnectionVariable = EnvironmentVariables.CosmosTestConnection;

    public const string Database = "signallog-tests";

    public CosmosFixture()
    {
        string? connection = Environment.GetEnvironmentVariable(ConnectionVariable);
        Client = string.IsNullOrWhiteSpace(connection) ? null : CosmosClients.Create(connection);
    }

    public CosmosClient? Client { get; }

    public CosmosClient RequireClient()
    {
        Assert.SkipWhen(
            Client is null,
            $"{ConnectionVariable} is not set; start eng/local/Start-LocalPlatform.ps1"
                + " and set it to run the Cosmos DB tests.");

        return Client!;
    }

    // The containers as eng/local/cosmos-config.json declares them; the test database is created on demand
    public async ValueTask InitializeAsync()
    {
        if (Client is null)
        {
            return;
        }

        DatabaseResponse database = await Client.CreateDatabaseIfNotExistsAsync(Database).ConfigureAwait(false);
        _ = await database.Database
            .CreateContainerIfNotExistsAsync(CosmosResources.PriceTicks, CosmosResources.PriceTicksPartitionKeyPath)
            .ConfigureAwait(false);
        _ = await database.Database
            .CreateContainerIfNotExistsAsync(CosmosResources.LatestPrices, CosmosResources.LatestPricesPartitionKeyPath)
            .ConfigureAwait(false);
    }

    public ValueTask DisposeAsync()
    {
        Client?.Dispose();

        return ValueTask.CompletedTask;
    }
}
