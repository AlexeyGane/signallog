using Microsoft.Azure.Cosmos;

using SignalLog.Store;

namespace SignalLog.Adapters.Tests;

// ADR 0028: only the AppHost turns on the spans of the Cosmos DB client; in prod it stays as the SDK creates it
public sealed class CosmosClientsTests
{
    [Fact]
    public void Tracing_is_off_unless_the_setting_turns_it_on()
    {
        Assert.False(new CosmosOptions().DistributedTracing);
    }

    [Theory]
    [InlineData(false)]
    [InlineData(true)]
    public void The_client_traces_as_the_setting_says(bool isTraced)
    {
        // A key of the right form; the client connects only when it is used
        string key = Convert.ToBase64String(new byte[64]);
        CosmosOptions options = new()
        {
            ConnectionString = $"AccountEndpoint=https://localhost:8081/;AccountKey={key};",
            DistributedTracing = isTraced,
        };

        using CosmosClient client = CosmosClients.Create(options);

        Assert.Equal(!isTraced, client.ClientOptions.CosmosClientTelemetryOptions.DisableDistributedTracing);
    }
}
