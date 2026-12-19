using SignalLog.Contracts;
using SignalLog.Store;

namespace SignalLog.Api.Core;

/// <summary>
/// The lease of the live demo for the bare link (ADR 0024): start, heartbeat and status, with the heartbeat window, the
/// length of a lease, the quota of the bare link and the global cap checked on the server, so a script that sends
/// heartbeats forever gains nothing. Everyone with the link shares one lease: a visitor who starts the demo while it
/// runs joins it, and the quota is charged once for the time the demo runs.
/// </summary>
/// <remarks>
/// A lease is paid in advance up to its end: a start or a heartbeat charges the time by which it moves the end, never
/// more than is left of the quotas, so the demo stops when the quota is spent even if nobody sends another heartbeat.
/// The time is charged to the UTC day of the request; a lease that crosses midnight is charged to the day it was
/// extended on.
/// </remarks>
public sealed class DemoLeases
{
    // A write that loses the race with another one reads the document again; two visitors at once settle in two
    // tries, a third is for safety
    private const int MaxWriteAttempts = 3;

    private const int SecondsPerMinute = 60;

    private readonly IDemoStateStore _store;
    private readonly DemoOptions _options;
    private readonly TimeProvider _timeProvider;

    /// <summary>
    /// Creates the leases over <paramref name="store"/> with the numbers of <paramref name="options"/>.
    /// </summary>
    public DemoLeases(IDemoStateStore store, DemoOptions options, TimeProvider timeProvider)
    {
        ArgumentNullException.ThrowIfNull(store);
        ArgumentNullException.ThrowIfNull(options);
        ArgumentNullException.ThrowIfNull(timeProvider);

        _store = store;
        _options = options;
        _timeProvider = timeProvider;
    }

    /// <summary>Whether the demo runs and how much of the quota is left today; only reads.</summary>
    public async Task<DemoStatusResponse> GetStatusAsync(CancellationToken cancellationToken)
    {
        DateTimeOffset now = _timeProvider.GetUtcNow();
        DemoStateRead read = await _store.ReadAsync(cancellationToken).ConfigureAwait(false);

        return ToStatus(OnDay(read.State, now), now);
    }

    /// <summary>
    /// Starts the demo, or joins the one that runs and extends it by the heartbeat window. Refused when the demo is
    /// turned off, or when nothing is left of the quotas and the demo does not run.
    /// </summary>
    public Task<DemoResult> StartAsync(CancellationToken cancellationToken)
    {
        return ChangeAsync(isStart: true, cancellationToken);
    }

    /// <summary>
    /// Extends the running demo by the heartbeat window, within the length of the lease and the quotas. Never starts a
    /// demo that has ended: the visitor starts it again, so a forgotten tab cannot keep it going.
    /// </summary>
    public Task<DemoResult> HeartbeatAsync(CancellationToken cancellationToken)
    {
        return ChangeAsync(isStart: false, cancellationToken);
    }

    private async Task<DemoResult> ChangeAsync(bool isStart, CancellationToken cancellationToken)
    {
        for (int attempt = 1; ; attempt++)
        {
            DateTimeOffset now = _timeProvider.GetUtcNow();
            DemoStateRead read = await _store.ReadAsync(cancellationToken).ConfigureAwait(false);
            DemoStateDocument state = OnDay(read.State, now);

            if (!_options.Enabled)
            {
                return new DemoResult(DemoOutcome.Disabled, ToStatus(state, now));
            }

            bool running = state.IsRunning(now);
            if (!isStart && !running)
            {
                return new DemoResult(DemoOutcome.NotRunning, ToStatus(state, now));
            }

            // A new lease starts now; a running one keeps its start, which bounds its length
            DateTimeOffset started = running ? state.LeaseStartedUtc ?? now : now;
            DateTimeOffset paidUntil = running ? state.LeaseEndsUtc!.Value : now;
            DateTimeOffset target = Min(now + _options.HeartbeatWindow, started + _options.LeaseLength);
            int seconds = Math.Min(SecondsLeft(state), WholeSeconds(target - paidUntil));
            if (seconds <= 0)
            {
                // Nothing to add: the quota is spent, or a running lease has reached its length and ends as it is
                DemoOutcome outcome = running && SecondsLeft(state) > 0 ? DemoOutcome.Running : DemoOutcome.QuotaSpent;
                return new DemoResult(outcome, ToStatus(state, now));
            }

            DemoStateDocument extended = state with
            {
                LeaseStartedUtc = started,
                LeaseEndsUtc = paidUntil.AddSeconds(seconds),

                // The bare link is the only source today, so the time it pays is the time the demo runs
                LinkSecondsUsed = state.LinkSecondsUsed + seconds,
                GlobalSecondsUsed = state.GlobalSecondsUsed + seconds,
            };
            if (await _store.TryWriteAsync(extended, read.ETag, cancellationToken).ConfigureAwait(false))
            {
                return new DemoResult(DemoOutcome.Running, ToStatus(extended, now));
            }

            if (attempt == MaxWriteAttempts)
            {
                throw new InvalidOperationException(
                    $"The state of the live demo changed under {MaxWriteAttempts} writes in a row.");
            }
        }
    }

    // The document as it counts on the UTC day of now: a new day starts both counts from zero and keeps the lease
    private static DemoStateDocument OnDay(DemoStateDocument? state, DateTimeOffset now)
    {
        DateOnly today = DateOnly.FromDateTime(now.UtcDateTime);
        if (state is null)
        {
            return new DemoStateDocument { Day = today, LinkSecondsUsed = 0, GlobalSecondsUsed = 0 };
        }

        return state.Day == today ? state : state with { Day = today, LinkSecondsUsed = 0, GlobalSecondsUsed = 0 };
    }

    private int SecondsLeft(DemoStateDocument state)
    {
        int link = (_options.LinkMinutesPerDay * SecondsPerMinute) - state.LinkSecondsUsed;
        int global = (_options.GlobalMinutesPerDay * SecondsPerMinute) - state.GlobalSecondsUsed;

        return Math.Max(0, Math.Min(link, global));
    }

    private DemoStatusResponse ToStatus(DemoStateDocument state, DateTimeOffset now)
    {
        bool running = _options.Enabled && state.IsRunning(now);
        int left = SecondsLeft(state);

        // The quotas count UTC days, so a spent quota is back at the next midnight UTC
        DateTimeOffset nextDay = new(state.Day.AddDays(1).ToDateTime(TimeOnly.MinValue), TimeSpan.Zero);

        return new DemoStatusResponse
        {
            Enabled = _options.Enabled,
            Running = running,
            EndsUtc = running ? state.LeaseEndsUtc : null,
            SecondsLeftToday = left,
            AvailableAgainUtc = left == 0 ? nextDay : null,
            IdleAfterSeconds = _options.IdleMinutes * SecondsPerMinute,
        };
    }

    // Rounds up, so a heartbeat moves the end to the second after the window; never negative
    private static int WholeSeconds(TimeSpan span)
    {
        return span <= TimeSpan.Zero ? 0 : (int)Math.Ceiling(span.TotalSeconds);
    }

    private static DateTimeOffset Min(DateTimeOffset first, DateTimeOffset second)
    {
        return first <= second ? first : second;
    }
}
