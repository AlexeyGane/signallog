namespace SignalLog.Adapters.Core;

/// <summary>
/// Schedules the message of a slot of the live demo on the queue replay-demo (ADR 0024); duplicate detection of the
/// queue keeps one message per slot.
/// </summary>
public interface IReplaySlotScheduler
{
    /// <summary>Schedules the message of the slot that starts at <paramref name="slotStart"/>.</summary>
    Task ScheduleAsync(DateTimeOffset slotStart, CancellationToken cancellationToken);
}
