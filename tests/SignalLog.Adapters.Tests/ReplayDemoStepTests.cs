using System.Diagnostics.Metrics;

using SignalLog.Adapters.Core;
using SignalLog.Contracts;
using SignalLog.Testing;

namespace SignalLog.Adapters.Tests;

// One step of the chain that runs the replay adapter while the live demo runs (ADR 0024): it schedules the next slot
// and publishes while the lease lasts, and does nothing once it has ended or the demo is turned off.
public sealed class ReplayDemoStepTests
{
    private static readonly DateTimeOffset Now = new(2026, 12, 19, 12, 0, 3, TimeSpan.Zero);

    private static readonly DateTimeOffset SlotStart = new(2026, 12, 19, 12, 0, 0, TimeSpan.Zero);

    // The values of prod: main.bicep sets the defaults of the options
    private const int Rate = ReplayDemoOptions.DefaultTicksPerSecond;
    private static readonly TimeSpan Slot = ReplayDemoSlots.DefaultSlotLength;
    private static readonly int SlotSeconds = (int)Slot.TotalSeconds;

    [Theory]
    [InlineData(1, 1)]
    [InlineData(ReplayDemoOptions.DefaultTicksPerSecond, 2)]
    [InlineData(25, 7)]
    [InlineData(ReplayDemoOptions.MaxTicksPerSecond, 20)]
    public async Task While_the_lease_lasts_it_schedules_the_next_slot_and_sends_the_ticks_of_the_slot(
        int rate,
        int ticksPerEnvelope)
    {
        SkippingTimeProvider time = new(SlotStart);
        RecordingScheduler scheduler = new();
        RecordingPublisher publisher = new(time);

        AdapterRunResult? result = await NewStep(SlotStart.AddMinutes(2), scheduler, publisher, time, rate)
            .RunAsync(enabled: true, TestContext.Current.CancellationToken);

        Assert.NotNull(result);
        Assert.Equal(rate * SlotSeconds, result.Published);
        Assert.Equal([SlotStart + Slot], scheduler.Slots);

        // The ticks of 250 ms travel together; only the last envelope of the slot may hold fewer (ADR 0026)
        Assert.All(publisher.Envelopes.SkipLast(1), count => Assert.Equal(ticksPerEnvelope, count));
        Assert.InRange(publisher.Envelopes[^1], 1, ticksPerEnvelope);

        // Every tick has its own event time, waits no longer than the interval, and the products take turns
        Assert.Equal(rate * SlotSeconds, publisher.Sent.Select(static tick => tick.EventTime).Distinct().Count());
        Assert.All(publisher.Sent, static tick => Assert.InRange(
            tick.SentAt - tick.EventTime, TimeSpan.Zero, ReplayDemoOptions.DefaultEnvelopeInterval));
        Assert.All(publisher.Sent, static tick => Assert.InRange(tick.EventTime, SlotStart, SlotStart + Slot));
        IEnumerable<KeyValuePair<string, int>> perInstrument =
            publisher.Sent.CountBy(static tick => tick.InstrumentId);
        int half = rate * SlotSeconds / 2;
        Assert.Equal([half, half], perInstrument.Select(static count => count.Value));
    }

    // A zero interval is the way of the demo before the envelopes, to compare the cost of a tick
    [Fact]
    public async Task Without_an_interval_every_tick_travels_alone_at_the_time_of_its_event()
    {
        SkippingTimeProvider time = new(SlotStart);
        RecordingPublisher publisher = new(time);
        ReplayDemoOptions options = new() { MaxInFlight = 1, EnvelopeInterval = TimeSpan.Zero };

        _ = await NewStep(SlotStart.AddMinutes(2), new RecordingScheduler(), publisher, time, options)
            .RunAsync(enabled: true, TestContext.Current.CancellationToken);

        Assert.Equal(Rate * SlotSeconds, publisher.Envelopes.Count);
        Assert.All(publisher.Sent, static tick => Assert.Equal(tick.EventTime, tick.SentAt));
    }

    [Fact]
    public async Task A_full_envelope_is_sent_before_its_interval_ends()
    {
        const int maxTicks = 3;
        SkippingTimeProvider time = new(SlotStart);
        RecordingPublisher publisher = new(time);
        ReplayDemoOptions options = new()
        {
            MaxInFlight = 1,
            TicksPerSecond = ReplayDemoOptions.MaxTicksPerSecond,
            EnvelopeMaxTicks = maxTicks,
        };

        _ = await NewStep(SlotStart.AddMinutes(2), new RecordingScheduler(), publisher, time, options)
            .RunAsync(enabled: true, TestContext.Current.CancellationToken);

        Assert.Equal(options.TicksPerSecond * SlotSeconds, publisher.Count);
        Assert.All(publisher.Envelopes, static count => Assert.InRange(count, 1, maxTicks));
        Assert.Equal(publisher.Sent[maxTicks - 1].EventTime, publisher.Sent[0].SentAt);
    }

    [Theory]
    [InlineData(-1, 1)]
    [InlineData(2001, 1)]
    [InlineData(250, 0)]
    public void An_interval_beyond_the_lateness_or_an_envelope_without_ticks_is_refused(int milliseconds, int maxTicks)
    {
        ReplayDemoOptions options = new()
        {
            EnvelopeInterval = TimeSpan.FromMilliseconds(milliseconds),
            EnvelopeMaxTicks = maxTicks,
        };

        Assert.False(options.HasValidEnvelope());
        Assert.True(new ReplayDemoOptions().HasValidEnvelope());
    }

    [Fact]
    public async Task No_tick_is_sent_after_the_end_of_the_lease()
    {
        SkippingTimeProvider time = new(SlotStart);
        RecordingPublisher publisher = new(time);
        const int leaseSeconds = 4;
        DateTimeOffset end = SlotStart.AddSeconds(leaseSeconds);

        _ = await NewStep(end, new RecordingScheduler(), publisher, time)
            .RunAsync(enabled: true, TestContext.Current.CancellationToken);

        Assert.Equal(leaseSeconds * Rate, publisher.Count);
        Assert.All(publisher.Sent, tick => Assert.True(tick.SentAt < end));
    }

    // The host cancels the step when the app restarts, as the kill switch makes it do
    [Fact]
    public async Task A_cancelled_step_stops_between_two_envelopes()
    {
        const int ticksBeforeRestart = 6;
        SkippingTimeProvider time = new(SlotStart);
        using CancellationTokenSource restart = new();
        using MetricRecorder recorder = new();
        RecordingPublisher publisher = new(time, count =>
        {
            if (count == ticksBeforeRestart)
            {
                restart.Cancel();
            }
        });

        _ = await Assert.ThrowsAnyAsync<OperationCanceledException>(
            () => NewStep(SlotStart.AddMinutes(2), new RecordingScheduler(), publisher, time, meters: recorder)
                .RunAsync(enabled: true, restart.Token));

        // The ticks sent before the restart are counted
        Assert.Equal(ticksBeforeRestart, publisher.Count);
        Assert.Equal(ticksBeforeRestart, recorder.Measurements.Sum(static measured => measured.Value));
    }

    [Fact]
    public async Task A_late_message_leaves_out_the_ticks_that_are_too_old()
    {
        TimeSpan delay = TimeSpan.FromSeconds(6);
        SkippingTimeProvider time = new(SlotStart + delay);
        RecordingPublisher publisher = new(time);

        _ = await NewStep(SlotStart.AddMinutes(2), new RecordingScheduler(), publisher, time)
            .RunAsync(enabled: true, TestContext.Current.CancellationToken);

        // The slot without its first seconds: the delay of the message less the lateness that a tick may have
        TimeSpan sent = Slot - (delay - ReplayDemoOptions.DefaultMaxLateness);
        Assert.Equal((int)sent.TotalSeconds * Rate, publisher.Count);
    }

    // Messages that waited, or were delivered again, run at the same time as the message of the slot
    [Fact]
    public async Task Several_messages_in_one_slot_send_every_tick_once()
    {
        SkippingTimeProvider time = new(SlotStart);
        RecordingPublisher publisher = new(time);
        ReplayDemoStep step = NewStep(SlotStart.AddMinutes(2), new RecordingScheduler(), publisher, time);
        CancellationToken cancellationToken = TestContext.Current.CancellationToken;

        _ = await step.RunAsync(enabled: true, cancellationToken);
        time.Advance(-Slot);
        AdapterRunResult? again = await step.RunAsync(enabled: true, cancellationToken);

        Assert.Equal(0, again?.Published);
        Assert.Equal(SlotSeconds * Rate, publisher.Count);
    }

    // The first answers come only when several envelopes are on their way: one at a time would never finish
    [Fact]
    public async Task A_slow_answer_does_not_hold_up_the_next_envelope()
    {
        SkippingTimeProvider time = new(SlotStart);
        const int maxInFlight = ReplayDemoOptions.DefaultMaxInFlight;
        WaitingPublisher publisher = new(maxInFlight);

        AdapterRunResult? result = await NewStep(
                SlotStart.AddMinutes(2), new RecordingScheduler(), publisher, time, maxInFlight: maxInFlight)
            .RunAsync(enabled: true, TestContext.Current.CancellationToken);

        Assert.True(result?.Published >= maxInFlight);
        Assert.Equal(maxInFlight, publisher.MostInFlight);
    }

    [Theory]
    [InlineData(0)]
    [InlineData(ReplayDemoOptions.MaxTicksPerSecond + 1)]
    public void A_rate_outside_the_cap_is_refused(int rate)
    {
        SkippingTimeProvider time = new(SlotStart);

        Assert.False(new ReplayDemoOptions { TicksPerSecond = rate }.HasValidTicksPerSecond());
        Assert.Throws<ArgumentOutOfRangeException>(
            () => NewStep(SlotStart.AddMinutes(2), new RecordingScheduler(), new RecordingPublisher(time), time, rate));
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
        SkippingTimeProvider time = new(Now);
        ReplayDemoStep step = NewStep(Now.AddMinutes(2), scheduler, new FailingPublisher(), time);

        _ = await Assert.ThrowsAsync<HttpRequestException>(
            () => step.RunAsync(enabled: true, TestContext.Current.CancellationToken));

        Assert.Single(scheduler.Slots);
    }

    private static ReplayDemoStep NewStep(
        DateTimeOffset? leaseEnd,
        RecordingScheduler scheduler,
        ITickPublisher publisher,
        TimeProvider? timeProvider = null,
        int ticksPerSecond = Rate,
        int maxInFlight = 1,
        IMeterFactory? meters = null)
    {
        ReplayDemoOptions options = new() { TicksPerSecond = ticksPerSecond, MaxInFlight = maxInFlight };

        return NewStep(leaseEnd, scheduler, publisher, timeProvider ?? new SkippingTimeProvider(Now), options, meters);
    }

    private static ReplayDemoStep NewStep(
        DateTimeOffset? leaseEnd,
        RecordingScheduler scheduler,
        ITickPublisher publisher,
        TimeProvider time,
        ReplayDemoOptions options,
        IMeterFactory? meters = null)
    {
        ReplaySource source = new(new ReplayOptions(), FixedCalendarSource.Uk, time);
        AdapterMetrics metrics = new(meters ?? new MetricRecorder());

        return new ReplayDemoStep(new FixedLease(leaseEnd), scheduler, source, publisher, options, metrics, time);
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

    private sealed record SentTick(string InstrumentId, DateTimeOffset EventTime, DateTimeOffset SentAt);

    private sealed class RecordingPublisher(TimeProvider? time = null, Action<int>? afterEnvelope = null) : ITickPublisher
    {
        public List<SentTick> Sent { get; } = [];

        // The number of ticks of each envelope
        public List<int> Envelopes { get; } = [];

        public int Count => Sent.Count;

        public Task<PublishResult> PublishAsync(
            IReadOnlyList<CloudEvent<PriceTickData>> events,
            CancellationToken cancellationToken)
        {
            DateTimeOffset now = time?.GetUtcNow() ?? Now;
            Sent.AddRange(events.Select(tick => new SentTick(tick.Data.InstrumentId, tick.Data.EventTimeUtc, now)));
            Envelopes.Add(events.Count);
            afterEnvelope?.Invoke(Count);

            return Task.FromResult(new PublishResult(events.Count, 0));
        }
    }

    // Answers nobody until the given number of envelopes wait, and then everybody
    private sealed class WaitingPublisher(int count) : ITickPublisher
    {
        private readonly TaskCompletionSource _enough = new(TaskCreationOptions.RunContinuationsAsynchronously);
        private readonly Lock _lock = new();
        private int _inFlight;

        public int MostInFlight { get; private set; }

        public async Task<PublishResult> PublishAsync(
            IReadOnlyList<CloudEvent<PriceTickData>> events,
            CancellationToken cancellationToken)
        {
            lock (_lock)
            {
                MostInFlight = Math.Max(MostInFlight, ++_inFlight);
                if (_inFlight == count)
                {
                    _ = _enough.TrySetResult();
                }
            }

            await _enough.Task.WaitAsync(cancellationToken);
            lock (_lock)
            {
                _inFlight--;
            }

            return new PublishResult(events.Count, 0);
        }
    }

    private sealed class FailingPublisher : ITickPublisher
    {
        public Task<PublishResult> PublishAsync(
            IReadOnlyList<CloudEvent<PriceTickData>> events,
            CancellationToken cancellationToken)
        {
            throw new HttpRequestException("The gateway is down.");
        }
    }
}
