using Azure.Messaging.ServiceBus;

using SignalLog.Ingress.Core;

namespace SignalLog.Ingress.Tests;

// Stands in for Service Bus: records what would have been sent, or fails like a broker that refuses the send
internal sealed class FakeTickSender : ITickSender
{
    private readonly Exception? _failure;

    public FakeTickSender(Exception? failure = null)
    {
        _failure = failure;
    }

    public List<ServiceBusMessage> Sent { get; } = [];

    public Task SendAsync(IReadOnlyCollection<ServiceBusMessage> messages, CancellationToken cancellationToken)
    {
        if (_failure is not null)
        {
            return Task.FromException(_failure);
        }

        Sent.AddRange(messages);

        return Task.CompletedTask;
    }
}
