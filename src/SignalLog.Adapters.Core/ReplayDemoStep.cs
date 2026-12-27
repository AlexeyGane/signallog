using System.Runtime.CompilerServices;

using SignalLog.Contracts;

namespace SignalLog.Adapters.Core;

/// <summary>
/// One step of the chain of messages that runs the replay adapter while the live demo runs (ADR 0024): if the lease
/// has not ended, schedule the next slot, then send the ticks of the current slot, each at the time of its event. When
/// the lease has ended, or the owner has turned the demo off, the step does nothing and the chain stops. No tick is
/// sent after the end of the lease, and no timer runs while nobody watches, so the demo costs nothing then.
/// </summary>
/// <remarks>
/// Created once per process: the steps of a process share the number of the last tick, so messages that waited or were
/// delivered again never send a tick twice or raise the rate. The adapter app has one instance (infra/environment).
/// </remarks>
public sealed class ReplayDemoStep
{
    private readonly IDemoLeaseSource _leases;
    private readonly IReplaySlotScheduler _scheduler;
    private readonly ReplaySource _source;
    private readonly AdapterRunner _runner;
    private readonly ReplayDemoOptions _options;
    private readonly AdapterMetrics _metrics;
    private readonly TimeProvider _timeProvider;
    private long _lastTick = -1;

    /// <summary>Creates the step over the replay source and its publisher.</summary>
    public ReplayDemoStep(
        IDemoLeaseSource leases,
        IReplaySlotScheduler scheduler,
        ReplaySource source,
        ITickPublisher publisher,
        ReplayDemoOptions options,
        AdapterMetrics metrics,
        TimeProvider timeProvider)
    {
        ArgumentNullException.ThrowIfNull(leases);
        ArgumentNullException.ThrowIfNull(scheduler);
        ArgumentNullException.ThrowIfNull(source);
        ArgumentNullException.ThrowIfNull(publisher);
        ArgumentNullException.ThrowIfNull(options);
        ArgumentNullException.ThrowIfNull(metrics);
        ArgumentNullException.ThrowIfNull(timeProvider);

        if (!options.HasValidTicksPerSecond())
        {
            string message = $"The live demo sends 1 to {ReplayDemoOptions.MaxTicksPerSecond} ticks per second.";
            throw new ArgumentOutOfRangeException(nameof(options), options.TicksPerSecond, message);
        }

        _leases = leases;
        _scheduler = scheduler;
        _source = source;
        _runner = new AdapterRunner(source, publisher, timeProvider);
        _options = options;
        _metrics = metrics;
        _timeProvider = timeProvider;
    }

    /// <summary>
    /// Runs one step: null when the demo is off or its lease has ended, otherwise the run of the adapter.
    /// </summary>
    /// <param name="enabled">False when the owner has turned the live demo off (the kill switch).</param>
    /// <param name="cancellationToken">Cancels the step, between two ticks too.</param>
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
        DateTimeOffset nextSlot = ReplayDemoSlots.NextSlot(now, _options.SlotLength);
        await _scheduler.ScheduleAsync(nextSlot, cancellationToken).ConfigureAwait(false);

        IAsyncEnumerable<PriceTickData> ticks = GetTicksAsync(nextSlot, end, cancellationToken);

        // Counted one by one: a run that fails or is cancelled in the middle of its slot has sent ticks too. The
        // callback runs on several threads at once
        return await _runner
            .RunAsync(ticks, _options.MaxInFlight, () => _metrics.RecordPublished(1), cancellationToken)
            .ConfigureAwait(false);
    }

    // The ticks of the slot before nextSlot, each at the time of its event. A tick has the same number in every step,
    // its place in the stream since 1970, so two steps of one slot see the same ticks
    private async IAsyncEnumerable<PriceTickData> GetTicksAsync(
        DateTimeOffset nextSlot,
        DateTimeOffset leaseEnd,
        [EnumeratorCancellation] CancellationToken cancellationToken)
    {
        long rate = _options.TicksPerSecond;
        long endNumber = nextSlot.ToUnixTimeSeconds() * rate;
        long firstNumber = (nextSlot - _options.SlotLength).ToUnixTimeSeconds() * rate;
        for (long number = firstNumber; number < endNumber; number++)
        {
            // Whole milliseconds, as on the wire (ADR 0017); integer division rounds down
            DateTimeOffset eventTime =
                DateTimeOffset.FromUnixTimeMilliseconds(number * TimeSpan.MillisecondsPerSecond / rate);
            TimeSpan wait = eventTime - _timeProvider.GetUtcNow();
            if (wait < -_options.MaxLateness)
            {
                continue;
            }

            if (wait > TimeSpan.Zero && eventTime < leaseEnd)
            {
                await Task.Delay(wait, _timeProvider, cancellationToken).ConfigureAwait(false);
            }

            // Both checks: a late tick of the lease is not sent after the end of the lease either
            if (eventTime >= leaseEnd || _timeProvider.GetUtcNow() >= leaseEnd)
            {
                yield break;
            }

            if (TryTake(number))
            {
                yield return await _source.GetTickAsync(number, eventTime, cancellationToken).ConfigureAwait(false);
            }
        }
    }

    // True for the one step that may send the tick. Two messages can run steps of one slot at the same time, and both
    // reach the tick at its time. CompareExchange compares and stores as one atomic operation [ms-interlocked]: the
    // first step moves _lastTick to the number, the second finds it changed, sees the same number and leaves the tick
    // [ms-interlocked]: https://learn.microsoft.com/dotnet/api/system.threading.interlocked
    private bool TryTake(long number)
    {
        long last = Volatile.Read(ref _lastTick);
        while (number > last)
        {
            long seen = Interlocked.CompareExchange(ref _lastTick, number, last);
            if (seen == last)
            {
                return true;
            }

            last = seen;
        }

        return false;
    }
}
