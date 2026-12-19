using Azure.Messaging.ServiceBus;

using SignalLog.Contracts;

namespace SignalLog.Store;

/// <summary>
/// Schedules the message of a slot on <see cref="ServiceBusEntities.ReplayDemoQueue"/> with the message ID of the slot
/// (<see cref="ReplayDemoSlots.MessageId"/>), so the queue drops a second message for the same slot (ADR 0024). The one
/// implementation for the API and the replay adapter.
/// </summary>
/// <remarks>Created once per process; the sender is thread-safe.</remarks>
public sealed class ServiceBusReplaySlotScheduler : IReplaySlotScheduler
{
    private readonly ServiceBusSender _sender;

    /// <summary>Creates the scheduler over a sender for <see cref="ServiceBusEntities.ReplayDemoQueue"/>.</summary>
    public ServiceBusReplaySlotScheduler(ServiceBusSender sender)
    {
        ArgumentNullException.ThrowIfNull(sender);

        _sender = sender;
    }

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
