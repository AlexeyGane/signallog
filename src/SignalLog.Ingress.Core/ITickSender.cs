using Azure.Messaging.ServiceBus;

namespace SignalLog.Ingress.Core;

/// <summary>Sends the messages of a request to the broker; Service Bus in the app, a fake in unit tests.</summary>
public interface ITickSender
{
    /// <summary>Sends all messages or none; throws when the broker does not accept them.</summary>
    Task SendAsync(IReadOnlyCollection<ServiceBusMessage> messages, CancellationToken cancellationToken);
}
