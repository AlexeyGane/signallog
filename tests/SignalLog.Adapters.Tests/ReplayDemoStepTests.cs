using Microsoft.Extensions.Time.Testing;

using SignalLog.Adapters.Core;
using SignalLog.Contracts;

namespace SignalLog.Adapters.Tests;

// One step of the chain that runs the replay adapter while the live demo runs (ADR 0024): it schedules the next slot
// and publishes while the lease lasts, and does nothing once it has ended or the demo is turned off.
public sealed class ReplayDemoStepTests
{
    private static readonly DateTimeOffset Now = new(2026, 12, 19, 12, 0, 3, TimeSpan.Zero);

    [Fact]
    public async Task While_the_lease_lasts_it_schedules_the_next_slot_and_publishes()
    {
        RecordingScheduler scheduler = new();
        RecordingPublisher publisher = new();

        AdapterRunResult? result = await NewStep(Now.AddMinutes(2), scheduler, publisher)
            .RunAsync(enabled: true, TestContext.Current.CancellationToken);

        Assert.NotNull(result);
        Assert.Equal(2, result.Published);
        Assert.Equal(2, publisher.Count);
        Assert.Equal([new DateTimeOffset(2026, 12, 19, 12, 0, 10, TimeSpan.Zero)], scheduler.Slots);
    }

    [Fact]
    public async Task After_the_lease_it_neither_schedules_nor_publishes()
    {
        RecordingScheduler scheduler = new();
        RecordingPublisher publisher = new();

        AdapterRunResult? result = await NewStep(Now, scheduler, publisher)
            .RunAsync(enabled: true, TestContext.Current.CancellationToken);

        Assert.Null(result);
        Assert.Empty(scheduler.Slots);
        Assert.Equal(0, publisher.Count);
    }

    [Fact]
    public async Task Before_the_first_lease_it_does_nothing()
    {
        RecordingScheduler scheduler = new();

        AdapterRunResult? result = await NewStep(null, scheduler, new RecordingPublisher())
            .RunAsync(enabled: true, TestContext.Current.CancellationToken);

        Assert.Null(result);
        Assert.Empty(scheduler.Slots);
    }

    [Fact]
    public async Task The_kill_switch_stops_the_chain_while_the_lease_lasts()
    {
        RecordingScheduler scheduler = new();
        RecordingPublisher publisher = new();

        AdapterRunResult? result = await NewStep(Now.AddMinutes(2), scheduler, publisher)
            .RunAsync(enabled: false, TestContext.Current.CancellationToken);

        Assert.Null(result);
        Assert.Empty(scheduler.Slots);
        Assert.Equal(0, publisher.Count);
    }

    [Fact]
    public async Task The_next_slot_is_scheduled_before_the_run_so_a_failed_run_keeps_the_chain()
    {
        RecordingScheduler scheduler = new();
        FakeTimeProvider time = new(Now);
        ReplaySource source = new(new ReplayOptions(), FixedCalendarSource.Uk, time);
        ReplayDemoStep step = new(
            new FixedLease(Now.AddMinutes(2)),
            scheduler,
            new AdapterRunner(source, new FailingPublisher(), time),
            time);

        _ = await Assert.ThrowsAsync<HttpRequestException>(
            () => step.RunAsync(enabled: true, TestContext.Current.CancellationToken));

        Assert.Single(scheduler.Slots);
    }

    private static ReplayDemoStep NewStep(
        DateTimeOffset? leaseEnd,
        RecordingScheduler scheduler,
        RecordingPublisher publisher)
    {
        FakeTimeProvider time = new(Now);
        ReplaySource source = new(new ReplayOptions(), FixedCalendarSource.Uk, time);

        AdapterRunner runner = new(source, publisher, time);

        return new ReplayDemoStep(new FixedLease(leaseEnd), scheduler, runner, time);
    }

    private sealed class FixedLease(DateTimeOffset? end) : IDemoLeaseSource
    {
        public Task<DateTimeOffset?> GetLeaseEndAsync(CancellationToken cancellationToken)
        {
            return Task.FromResult(end);
        }
    }

    private sealed class RecordingScheduler : IReplaySlotScheduler
    {
        public List<DateTimeOffset> Slots { get; } = [];

        public Task ScheduleAsync(DateTimeOffset slotStart, CancellationToken cancellationToken)
        {
            Slots.Add(slotStart);
            return Task.CompletedTask;
        }
    }

    private sealed class RecordingPublisher : ITickPublisher
    {
        public int Count { get; private set; }

        public Task PublishAsync(IReadOnlyList<CloudEvent<PriceTickData>> events, CancellationToken cancellationToken)
        {
            Count += events.Count;
            return Task.CompletedTask;
        }
    }

    private sealed class FailingPublisher : ITickPublisher
    {
        public Task PublishAsync(IReadOnlyList<CloudEvent<PriceTickData>> events, CancellationToken cancellationToken)
        {
            throw new HttpRequestException("The gateway is down.");
        }
    }
}
