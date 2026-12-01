using Azure.Messaging.ServiceBus;

using SignalLog.Observability;

namespace SignalLog.Ingress.IntegrationTests;

// One client per test class; null when no broker is configured, and every test then skips
public sealed class ServiceBusFixture : IAsyncDisposable
{
    // The emulator's connection string is in eng/local/README.md
    private const string ConnectionVariable = EnvironmentVariables.ServiceBusTestConnection;

    public ServiceBusFixture()
    {
        string? connection = Environment.GetEnvironmentVariable(ConnectionVariable);
        Client = string.IsNullOrWhiteSpace(connection) ? null : new ServiceBusClient(connection);
    }

    public ServiceBusClient? Client { get; }

    public ServiceBusClient RequireClient()
    {
        Assert.SkipWhen(
            Client is null,
            $"{ConnectionVariable} is not set; start eng/local/Start-LocalPlatform.ps1"
                + " and set it to run the Service Bus tests.");

        return Client!;
    }

    public async ValueTask DisposeAsync()
    {
        if (Client is not null)
        {
            await Client.DisposeAsync().ConfigureAwait(false);
        }
    }
}
