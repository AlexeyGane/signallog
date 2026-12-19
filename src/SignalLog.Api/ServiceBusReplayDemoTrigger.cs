using Azure.Messaging.ServiceBus;

using SignalLog.Api.Core;
using SignalLog.Contracts;

namespace SignalLog.Api;

/// <summary>
/// Schedules the message of a slot on <see cref="ServiceBusEntities.ReplayDemoQueue"/>, with the message ID of the slot
/// (<see cref="ReplayDemoSlots.MessageId"/>), so the queue drops a second message for the same slot (ADR 0024).
/// </summary>
/// <remarks>Created once per process; the sender is thread-safe.</remarks>
public sealed class ServiceBusReplayDemoTrigger(ServiceBusSender sender) : IReplayDemoTrigger
{
    private readonly ServiceBusSender _sender = sender;

    /// <inheritdoc/>
    public Task ScheduleAsync(DateTimeOffset slotStart, CancellationToken cancellationToken)
    {
        ServiceBusMessage message = new()
        {
            MessageId = ReplayDemoSlots.MessageId(slotStart),
            ScheduledEnqueueTime = slotStart,
        };

        return _sender.SendMessageAsync(message, cancellationToken);
    }
}
