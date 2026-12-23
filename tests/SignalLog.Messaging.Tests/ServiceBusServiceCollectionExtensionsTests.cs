using Azure.Messaging.ServiceBus;

using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;

namespace SignalLog.Messaging.Tests;

// ADR 0005: a connection string for the emulator, the namespace and the managed identity in Azure
public sealed class ServiceBusServiceCollectionExtensionsTests
{
    private const string Section = "ServiceBus";

    [Theory]
    [InlineData("fullyQualifiedNamespace", "sbns-test.servicebus.windows.net", "sbns-test.servicebus.windows.net")]
    [InlineData(
        "ConnectionString",
        "Endpoint=sb://localhost;SharedAccessKeyName=test;SharedAccessKey=test;UseDevelopmentEmulator=true;",
        "localhost")]
    public async Task The_client_connects_as_the_section_says(string setting, string value, string expectedNamespace)
    {
        await using ServiceProvider services = CreateServices(setting, value);

        ServiceBusClient client = services.GetRequiredService<ServiceBusClient>();

        Assert.Equal(expectedNamespace, client.FullyQualifiedNamespace);
        Assert.Same(client, services.GetRequiredService<ServiceBusClient>());
    }

    private static ServiceProvider CreateServices(string setting, string value)
    {
        IConfiguration configuration = new ConfigurationBuilder()
            .AddInMemoryCollection([new($"{Section}:{setting}", value)])
            .Build();

        return new ServiceCollection().AddServiceBusClient(configuration, Section).BuildServiceProvider();
    }
}
