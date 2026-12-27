using Microsoft.Extensions.Time.Testing;

using SignalLog.Api.Core;
using SignalLog.Contracts;
using SignalLog.Store;

namespace SignalLog.Api.Tests;

// The lease of the live demo (ADR 0024): the heartbeat window, the length of a lease, the quota of the bare link and
// the global cap, checked on the server and charged once however many visitors send heartbeats.
public sealed class DemoLeasesTests
{
    private static readonly DateTimeOffset Noon = new(2026, 12, 19, 12, 0, 0, TimeSpan.Zero);
    private static readonly DateOnly Today = DateOnly.FromDateTime(Noon.UtcDateTime);
    // The quota of the bare link in seconds, by default
    private const int LinkSeconds = DemoOptions.DefaultLinkMinutesPerDay * 60;

    private static readonly TimeSpan Window = DemoOptions.DefaultHeartbeatWindow;

    [Fact]
    public async Task Start_runs_the_demo_for_the_heartbeat_window_and_charges_it()
    {
        (DemoLeases leases, FakeDemoStateStore store, _) = Create();

        DemoResult result = await leases.StartAsync(TestContext.Current.CancellationToken);

        Assert.Equal(DemoOutcome.Running, result.Outcome);
        Assert.True(result.Status.Running);
        Assert.Equal(Noon + Window, result.Status.EndsUtc);
        Assert.Equal(Noon, store.State!.LeaseStartedUtc);
        Assert.Equal(180, store.State.LinkSecondsUsed);
        Assert.Equal(180, store.State.GlobalSecondsUsed);
        Assert.Equal(LinkSeconds - 180, result.Status.SecondsLeftToday);
        Assert.Null(result.Status.AvailableAgainUtc);
    }

    [Fact]
    public async Task A_second_start_joins_the_running_demo_and_pays_only_the_extension()
    {
        (DemoLeases leases, FakeDemoStateStore store, FakeTimeProvider time) = Create();
        _ = await leases.StartAsync(TestContext.Current.CancellationToken);

        time.Advance(TimeSpan.FromSeconds(40));
        DemoResult result = await leases.StartAsync(TestContext.Current.CancellationToken);

        Assert.Equal(DemoOutcome.Running, result.Outcome);
        Assert.Equal(Noon, store.State!.LeaseStartedUtc);
        Assert.Equal(Noon.AddSeconds(40) + Window, result.Status.EndsUtc);
        Assert.Equal(180 + 40, store.State.LinkSecondsUsed);
    }

    [Fact]
    public async Task A_heartbeat_extends_the_lease_from_now()
    {
        (DemoLeases leases, FakeDemoStateStore store, FakeTimeProvider time) = Create();
        _ = await leases.StartAsync(TestContext.Current.CancellationToken);

        time.Advance(TimeSpan.FromMinutes(1));
        DemoResult result = await leases.HeartbeatAsync(TestContext.Current.CancellationToken);

        Assert.Equal(DemoOutcome.Running, result.Outcome);
        Assert.Equal(Noon.AddMinutes(1) + Window, result.Status.EndsUtc);
        Assert.Equal(240, store.State!.LinkSecondsUsed);
    }

    [Fact]
    public async Task A_heartbeat_after_the_window_finds_no_demo_and_starts_none()
    {
        (DemoLeases leases, FakeDemoStateStore store, FakeTimeProvider time) = Create();
        _ = await leases.StartAsync(TestContext.Current.CancellationToken);

        time.Advance(Window);
        DemoResult result = await leases.HeartbeatAsync(TestContext.Current.CancellationToken);

        Assert.Equal(DemoOutcome.NotRunning, result.Outcome);
        Assert.False(result.Status.Running);
        Assert.Null(result.Status.EndsUtc);
        Assert.Equal(1, store.Writes);
    }

    [Fact]
    public async Task A_lease_never_runs_longer_than_its_length()
    {
        (DemoLeases leases, FakeDemoStateStore store, FakeTimeProvider time) =
            Create(new DemoOptions { LinkMinutesPerDay = 120, GlobalMinutesPerDay = 120 });
        _ = await leases.StartAsync(TestContext.Current.CancellationToken);

        for (int minute = 1; minute <= 59; minute++)
        {
            time.Advance(TimeSpan.FromMinutes(1));
            _ = await leases.HeartbeatAsync(TestContext.Current.CancellationToken);
        }

        Assert.Equal(Noon + DemoOptions.DefaultLeaseLength, store.State!.LeaseEndsUtc);
        Assert.Equal(60 * 60, store.State.LinkSecondsUsed);

        time.Advance(TimeSpan.FromMinutes(1));
        DemoResult ended = await leases.HeartbeatAsync(TestContext.Current.CancellationToken);
        DemoResult restarted = await leases.StartAsync(TestContext.Current.CancellationToken);

        Assert.Equal(DemoOutcome.NotRunning, ended.Outcome);
        Assert.Equal(DemoOutcome.Running, restarted.Outcome);
        Assert.Equal(Noon.AddHours(1), store.State.LeaseStartedUtc);
    }

    [Fact]
    public async Task The_lease_ends_where_the_quota_of_the_bare_link_does()
    {
        (DemoLeases leases, FakeDemoStateStore store, FakeTimeProvider time) =
            Create(new DemoOptions { LinkMinutesPerDay = 2 });

        DemoResult started = await leases.StartAsync(TestContext.Current.CancellationToken);
        time.Advance(TimeSpan.FromMinutes(1));
        DemoResult beat = await leases.HeartbeatAsync(TestContext.Current.CancellationToken);

        Assert.Equal(Noon.AddMinutes(2), started.Status.EndsUtc);
        Assert.Equal(DemoOutcome.QuotaSpent, beat.Outcome);
        Assert.True(beat.Status.Running);
        Assert.Equal(0, beat.Status.SecondsLeftToday);
        Assert.Equal(new DateTimeOffset(2026, 12, 20, 0, 0, 0, TimeSpan.Zero), beat.Status.AvailableAgainUtc);
        Assert.Equal(120, store.State!.LinkSecondsUsed);
    }

    [Fact]
    public async Task A_spent_quota_refuses_a_start_until_the_next_utc_day()
    {
        (DemoLeases leases, FakeDemoStateStore store, FakeTimeProvider time) = Create();
        store.Seed(new DemoStateDocument { Day = Today, LinkSecondsUsed = LinkSeconds, GlobalSecondsUsed = LinkSeconds });

        DemoResult refused = await leases.StartAsync(TestContext.Current.CancellationToken);
        time.Advance(TimeSpan.FromHours(12));
        DemoResult nextDay = await leases.StartAsync(TestContext.Current.CancellationToken);

        Assert.Equal(DemoOutcome.QuotaSpent, refused.Outcome);
        Assert.False(refused.Status.Running);
        Assert.Equal(DemoOutcome.Running, nextDay.Outcome);
        Assert.Equal(Today.AddDays(1), store.State!.Day);
        Assert.Equal(180, store.State.LinkSecondsUsed);
    }

    [Fact]
    public async Task The_global_cap_bounds_the_bare_link_too()
    {
        (DemoLeases leases, FakeDemoStateStore store, _) =
            Create(new DemoOptions { GlobalMinutesPerDay = 1 });

        DemoResult result = await leases.StartAsync(TestContext.Current.CancellationToken);

        Assert.Equal(Noon.AddMinutes(1), result.Status.EndsUtc);
        Assert.Equal(0, result.Status.SecondsLeftToday);
        Assert.Equal(60, store.State!.GlobalSecondsUsed);
    }

    [Fact]
    public async Task The_kill_switch_refuses_a_start_and_a_heartbeat_and_reports_no_demo()
    {
        FakeDemoStateStore store = new();
        store.Seed(new DemoStateDocument
        {
            Day = Today,
            LinkSecondsUsed = 180,
            GlobalSecondsUsed = 180,
            LeaseStartedUtc = Noon,
            LeaseEndsUtc = Noon + Window,
        });
        (DemoLeases leases, _, _) = Create(new DemoOptions { Enabled = false }, store);

        DemoResult start = await leases.StartAsync(TestContext.Current.CancellationToken);
        DemoResult beat = await leases.HeartbeatAsync(TestContext.Current.CancellationToken);
        DemoStatusResponse status = await leases.GetStatusAsync(TestContext.Current.CancellationToken);

        Assert.Equal(DemoOutcome.Disabled, start.Outcome);
        Assert.Equal(DemoOutcome.Disabled, beat.Outcome);
        Assert.False(status.Enabled);
        Assert.False(status.Running);
        Assert.Equal(0, store.Writes);
    }

    [Fact]
    public async Task A_write_that_loses_the_race_reads_again_and_charges_once()
    {
        (DemoLeases leases, FakeDemoStateStore store, _) = Create();
        store.LostWrites = 2;

        DemoResult result = await leases.StartAsync(TestContext.Current.CancellationToken);

        Assert.Equal(DemoOutcome.Running, result.Outcome);
        Assert.Equal(1, store.Writes);
        Assert.Equal(180, store.State!.LinkSecondsUsed);
    }

    [Fact]
    public async Task Three_lost_races_in_a_row_fail_the_request()
    {
        (DemoLeases leases, FakeDemoStateStore store, _) = Create();
        store.LostWrites = 3;

        _ = await Assert.ThrowsAsync<InvalidOperationException>(
            () => leases.StartAsync(TestContext.Current.CancellationToken));
    }

    [Fact]
    public async Task Status_only_reads_and_starts_from_a_full_quota()
    {
        (DemoLeases leases, FakeDemoStateStore store, _) = Create();

        DemoStatusResponse status = await leases.GetStatusAsync(TestContext.Current.CancellationToken);

        Assert.True(status.Enabled);
        Assert.False(status.Running);
        Assert.Equal(LinkSeconds, status.SecondsLeftToday);
        Assert.Equal(5 * 60, status.IdleAfterSeconds);
        Assert.Equal(0, store.Writes);
    }

    [Fact]
    public async Task Status_tells_the_web_ui_the_idle_time_of_the_settings()
    {
        (DemoLeases leases, _, _) = Create(new DemoOptions { IdleMinutes = 1 });

        DemoStatusResponse status = await leases.GetStatusAsync(TestContext.Current.CancellationToken);

        Assert.Equal(60, status.IdleAfterSeconds);
    }

    [Fact]
    public void The_first_values_are_those_of_adr_0024_and_the_bare_link_has_the_whole_global_cap()
    {
        DemoOptions options = new();

        Assert.True(options.IsValid());
        Assert.Equal(TimeSpan.FromMinutes(3), options.HeartbeatWindow);
        Assert.Equal(TimeSpan.FromMinutes(60), options.LeaseLength);
        Assert.Equal(60, options.LinkMinutesPerDay);
        Assert.Equal(60, options.GlobalMinutesPerDay);
        Assert.Equal(5, options.IdleMinutes);
        Assert.False(new DemoOptions { IdleMinutes = 0 }.IsValid());
        Assert.False(new DemoOptions { HeartbeatWindow = TimeSpan.Zero }.IsValid());
        Assert.False(new DemoOptions { LinkMinutesPerDay = -1 }.IsValid());
    }

    private static (DemoLeases Leases, FakeDemoStateStore Store, FakeTimeProvider Time) Create(
        DemoOptions? options = null,
        FakeDemoStateStore? store = null)
    {
        FakeTimeProvider time = new(Noon);
        store ??= new FakeDemoStateStore();

        return (new DemoLeases(store, options ?? new DemoOptions(), time), store, time);
    }
}
