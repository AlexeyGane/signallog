using SignalLog.Contracts;

namespace SignalLog.Adapters.Core;

/// <summary>
/// One step of the chain of messages that runs the replay adapter while the live demo runs (ADR 0024): if the lease
/// has not ended, schedule the next slot, then run the adapter once. When the lease has ended, or the owner has turned
/// the demo off, the step does nothing and the chain stops, within one slot of the end. No timer runs while nobody
/// watches, so the demo costs nothing then.
/// </summary>
public sealed class ReplayDemoStep
{
    private readonly IDemoLeaseSource _leases;
    private readonly IReplaySlotScheduler _scheduler;
    private readonly AdapterRunner _runner;
    private readonly TimeProvider _timeProvider;

    /// <summary>Creates the step over the replay source and its publisher.</summary>
    public ReplayDemoStep(
        IDemoLeaseSource leases,
        IReplaySlotScheduler scheduler,
        AdapterRunner runner,
        TimeProvider timeProvider)
    {
        ArgumentNullException.ThrowIfNull(leases);
        ArgumentNullException.ThrowIfNull(scheduler);
        ArgumentNullException.ThrowIfNull(runner);
        ArgumentNullException.ThrowIfNull(timeProvider);

        _leases = leases;
        _scheduler = scheduler;
        _runner = runner;
        _timeProvider = timeProvider;
    }

    /// <summary>
    /// Runs one step: null when the demo is off or its lease has ended, otherwise the run of the adapter.
    /// </summary>
    /// <param name="enabled">False when the owner has turned the live demo off (the kill switch).</param>
    /// <param name="cancellationToken">Cancels the step.</param>
    public async Task<AdapterRunResult?> RunAsync(bool enabled, CancellationToken cancellationToken)
    {
        if (!enabled)
        {
            return null;
        }

        DateTimeOffset? leaseEnd = await _leases.GetLeaseEndAsync(cancellationToken).ConfigureAwait(false);
        DateTimeOffset now = _timeProvider.GetUtcNow();
        if (leaseEnd is not { } end || end <= now)
        {
            return null;
        }

        // The next slot first: if the run fails, the message is delivered again and the slot is already scheduled,
        // so the queue drops the second message and the chain goes on
        await _scheduler.ScheduleAsync(ReplayDemoSlots.NextSlot(now), cancellationToken).ConfigureAwait(false);

        return await _runner.RunAsync(cancellationToken).ConfigureAwait(false);
    }
}
