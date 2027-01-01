using System.Net;

using Microsoft.Azure.Cosmos;

using Newtonsoft.Json.Linq;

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

    // The name of the embedded resource, set in SignalLog.Testing.csproj
    private const string ConfigResource = "cosmos-config.json";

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

    /// <summary>
    /// The container <paramref name="id"/> as <c>eng/local/cosmos-config.json</c> declares it: partition key, time to
    /// live and indexing policy. Without the policy Cosmos DB indexes every path, and the tests would not notice that a
    /// query needs a path that the real containers do not index (ADR 0008).
    /// </summary>
    public static ContainerProperties ReadContainer(string id)
    {
        using Stream stream = typeof(CosmosFixture).Assembly.GetManifestResourceStream(ConfigResource)!;
        using StreamReader reader = new(stream);
        JToken container = JObject.Parse(reader.ReadToEnd())["containers"]!
            .Single(candidate => (string?)candidate["id"] == id);

        return new ContainerProperties(id, (string)container["partitionKeyPath"]!)
        {
            PartitionKeyDefinitionVersion = PartitionKeyDefinitionVersion.V2,
            DefaultTimeToLive = (int?)container["defaultTtl"],

            // The names in the file are those of the REST API, which the types of the SDK read as well
            IndexingPolicy = container["indexingPolicy"]!.ToObject<IndexingPolicy>()!,
        };
    }

    // The test database is created on demand
    public async ValueTask InitializeAsync()
    {
        if (Client is null)
        {
            return;
        }

        DatabaseResponse database = await Client.CreateDatabaseIfNotExistsAsync(Database).ConfigureAwait(false);
        await CreateOrUpdateContainerAsync(database.Database, CosmosResources.PriceTicks).ConfigureAwait(false);
        await CreateOrUpdateContainerAsync(database.Database, CosmosResources.LatestPrices).ConfigureAwait(false);
    }

    public ValueTask DisposeAsync()
    {
        Client?.Dispose();

        return ValueTask.CompletedTask;
    }

    // The test database stays between runs, so a container of an earlier run can still have an older policy. Replacing
    // it with the same properties changes nothing, also when two test projects do it at the same time
    private static async Task CreateOrUpdateContainerAsync(Database database, string id)
    {
        ContainerProperties properties = ReadContainer(id);
        ContainerResponse response =
            await database.CreateContainerIfNotExistsAsync(properties).ConfigureAwait(false);
        if (response.StatusCode == HttpStatusCode.OK)
        {
            _ = await response.Container.ReplaceContainerAsync(properties).ConfigureAwait(false);
        }
    }
}
