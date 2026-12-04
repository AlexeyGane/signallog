using Azure.Messaging.ServiceBus;

using SignalLog.Contracts.Validation;

namespace SignalLog.Ingress.Core;

/// <summary>Sends accepted ticks to the topic <c>price-ticks</c> with one long-lived sender.</summary>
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
    public Task SendAsync(AcceptedTick tick, CancellationToken cancellationToken)
    {
        return _sender.SendMessageAsync(TickMessages.Create(tick), cancellationToken);
    }
}
