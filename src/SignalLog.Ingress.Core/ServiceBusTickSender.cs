using Azure.Messaging.ServiceBus;

namespace SignalLog.Ingress.Core;

/// <summary>Sends the messages of a request to the topic <c>price-ticks</c> with one long-lived sender.</summary>
public sealed class ServiceBusTickSender : ITickSender
{
    private readonly ServiceBusSender _sender;

    /// <summary>Creates the sender; <paramref name="sender"/> must target <see cref="TickMessages.Topic"/>.</summary>
    public ServiceBusTickSender(ServiceBusSender sender)
    {
        ArgumentNullException.ThrowIfNull(sender);

        _sender = sender;
    }

    /// <inheritdoc />
    public Task SendAsync(IReadOnlyCollection<ServiceBusMessage> messages, CancellationToken cancellationToken)
    {
        // One transfer: Service Bus takes all messages of a call or none [ms-service-bus-sender]. The body of a request
        // has at most 102,400 bytes (maxRequestBytes in main.bicep), so its messages stay below the 256 KB of the
        // Standard tier [ms-service-bus-sender]: https://learn.microsoft.com/dotnet/api/azure.messaging.servicebus.servicebussender.sendmessagesasync
        return _sender.SendMessagesAsync(messages, cancellationToken);
    }
}
