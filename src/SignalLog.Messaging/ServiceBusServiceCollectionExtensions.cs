using Azure.Identity;
using Azure.Messaging.ServiceBus;

using Microsoft.Extensions.Azure;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;

namespace SignalLog.Messaging;

/// <summary>
/// Registers the Service Bus client in a function app, the same way in every app that sends messages.
/// </summary>
public static class ServiceBusServiceCollectionExtensions
{
    /// <summary>
    /// Registers one <see cref="ServiceBusClient"/> for the process from the app settings section
    /// <paramref name="section"/>: <c>ConnectionString</c> locally (the emulator), <c>FullyQualifiedNamespace</c> in
    /// Azure, where the system-assigned managed identity signs in (ADR 0005).
    /// </summary>
    public static IServiceCollection AddServiceBusClient(
        this IServiceCollection services,
        IConfiguration configuration,
        string section)
    {
        ArgumentNullException.ThrowIfNull(services);
        ArgumentNullException.ThrowIfNull(configuration);
        ArgumentException.ThrowIfNullOrWhiteSpace(section);

        services.AddAzureClients(clients =>
        {
            _ = clients.AddServiceBusClient(configuration.GetSection(section));
            _ = clients.UseCredential(new ManagedIdentityCredential(ManagedIdentityId.SystemAssigned));
        });

        return services;
    }
}
