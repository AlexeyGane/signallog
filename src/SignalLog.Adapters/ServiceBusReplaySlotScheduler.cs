using Azure.Messaging.ServiceBus;

using SignalLog.Adapters.Core;
using SignalLog.Contracts;

namespace SignalLog.Adapters;

/// <summary>
/// Schedules the message of a slot on <see cref="ServiceBusEntities.ReplayDemoQueue"/> with the message ID of the slot
/// (<see cref="ReplayDemoSlots.MessageId"/>), as the API does when the demo starts (ADR 0024).
/// </summary>
/// <remarks>Created once per process; the sender is thread-safe.</remarks>
public sealed class ServiceBusReplaySlotScheduler(ServiceBusSender sender) : IReplaySlotScheduler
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
