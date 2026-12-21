namespace SignalLog.Contracts;

/// <summary>
/// Schedules the message of a slot of the live demo on <see cref="ServiceBusEntities.ReplayDemoQueue"/> (ADR 0024).
/// The API calls it on every start and heartbeat, the replay adapter after every run; duplicate detection of the queue
/// keeps one message per slot, so a second call for the same slot costs nothing.
/// </summary>
public interface IReplaySlotScheduler
{
    /// <summary>Schedules the message of the slot that starts at <paramref name="slotStart"/>.</summary>
    Task ScheduleAsync(DateTimeOffset slotStart, CancellationToken cancellationToken);
}
