namespace SignalLog.Api.Core;

/// <summary>
/// Makes sure that the replay adapter runs while the live demo runs (ADR 0024): schedules the message of the next slot
/// on the queue replay-demo. Duplicate detection keeps one message per slot, so calling it on every start and heartbeat
/// costs nothing extra and restarts a chain of messages that has broken off.
/// </summary>
public interface IReplayDemoTrigger
{
    /// <summary>Schedules the message of the slot that starts at <paramref name="slotStart"/>.</summary>
    Task ScheduleAsync(DateTimeOffset slotStart, CancellationToken cancellationToken);
}
