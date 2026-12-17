using System.Globalization;

using SignalLog.Api.Core;
using SignalLog.Contracts;

namespace SignalLog.Api.Tests;

public sealed class BarBuilderTests
{
    private static readonly TimeSpan OneMinute = TimeSpan.FromMinutes(1);

    [Theory]
    [InlineData("2026-12-17T09:14:59.999Z", 1, "2026-12-17T09:14:00Z")]
    [InlineData("2026-12-17T09:15:00.000Z", 1, "2026-12-17T09:15:00Z")]
    [InlineData("2026-12-17T09:14:59.999Z", 5, "2026-12-17T09:10:00Z")]
    [InlineData("2026-12-17T09:14:59.999Z", 15, "2026-12-17T09:00:00Z")]
    [InlineData("2026-12-17T00:07:00.000Z", 15, "2026-12-17T00:00:00Z")]
    public void An_interval_starts_at_a_whole_multiple_of_its_length_since_midnight_utc(
        string time,
        int minutes,
        string start)
    {
        DateTimeOffset tickTime = DateTimeOffset.Parse(time, CultureInfo.InvariantCulture);

        DateTimeOffset actual = BarBuilder.GetBarStart(tickTime, TimeSpan.FromMinutes(minutes));

        Assert.Equal(DateTimeOffset.Parse(start, CultureInfo.InvariantCulture), actual);
        Assert.Equal(TimeSpan.Zero, actual.Offset);
    }

    [Fact]
    public void A_bar_holds_the_open_high_low_close_and_count_of_its_ticks()
    {
        BarBuilder builder = new(OneMinute, 10);
        AddNewestFirst(
            builder,
            Ticks.Create(Ticks.Start.AddSeconds(10), 38.0m),
            Ticks.Create(Ticks.Start.AddSeconds(20), 38.6m),
            Ticks.Create(Ticks.Start.AddSeconds(30), 37.9m),
            Ticks.Create(Ticks.Start.AddSeconds(40), 38.2m));

        PriceBar bar = Assert.Single(builder.ToBars(oldestIsComplete: true));

        Assert.Equal(Ticks.Start, bar.StartUtc);
        Assert.Equal(38.0m, bar.Open);
        Assert.Equal(38.6m, bar.High);
        Assert.Equal(37.9m, bar.Low);
        Assert.Equal(38.2m, bar.Close);
        Assert.Equal(4, bar.TickCount);
        Assert.Equal("EUR", bar.Currency);
        Assert.Equal("MWh", bar.Unit);
        Assert.Equal([SourceKind.Replay], bar.SourceKinds);
    }

    [Fact]
    public void Bars_come_oldest_first_and_only_for_intervals_with_ticks()
    {
        BarBuilder builder = new(OneMinute, 10);
        AddNewestFirst(
            builder,
            Ticks.Create(Ticks.Start, 38m),
            Ticks.Create(Ticks.Start.AddMinutes(1), 39m),
            Ticks.Create(Ticks.Start.AddHours(3), 40m));

        IReadOnlyList<PriceBar> bars = builder.ToBars(oldestIsComplete: true);

        Assert.Equal(
            [Ticks.Start, Ticks.Start.AddMinutes(1), Ticks.Start.AddHours(3)],
            bars.Select(static bar => bar.StartUtc));
    }

    [Fact]
    public void For_the_same_time_the_event_id_decides_the_open_and_the_close_in_any_order()
    {
        StoredTick smaller = Ticks.Create(Ticks.Start, 38m, id: "019b2c3d-4e5f-7000-8000-00000000000a");
        StoredTick larger = Ticks.Create(Ticks.Start, 39m, id: "019b2c3d-4e5f-7000-8000-00000000000b");
        BarBuilder inOrder = new(OneMinute, 1);
        BarBuilder reversed = new(OneMinute, 1);

        Assert.True(inOrder.TryAdd(smaller) && inOrder.TryAdd(larger));
        Assert.True(reversed.TryAdd(larger) && reversed.TryAdd(smaller));

        foreach (PriceBar bar in inOrder.ToBars(true).Concat(reversed.ToBars(true)))
        {
            Assert.Equal(38m, bar.Open);
            Assert.Equal(39m, bar.Close);
        }
    }

    [Fact]
    public void A_full_builder_refuses_a_tick_older_than_all_its_bars()
    {
        BarBuilder builder = new(OneMinute, 2);
        Assert.True(builder.TryAdd(Ticks.Create(Ticks.Start.AddMinutes(5), 38m)));
        Assert.True(builder.TryAdd(Ticks.Create(Ticks.Start.AddMinutes(4), 38m)));

        Assert.True(builder.TryAdd(Ticks.Create(Ticks.Start.AddMinutes(4).AddSeconds(1), 38m)));
        Assert.False(builder.TryAdd(Ticks.Create(Ticks.Start.AddMinutes(3).AddSeconds(59), 38m)));
        Assert.Equal(3, builder.TickCount);
        Assert.Equal(2, builder.ToBars(true).Count);
    }

    [Fact]
    public void A_builder_is_full_once_it_has_the_limit_of_bars()
    {
        BarBuilder builder = new(OneMinute, 2);
        Assert.True(builder.TryAdd(Ticks.Create(Ticks.Start.AddMinutes(1), 38m)));
        Assert.False(builder.IsFull);

        Assert.True(builder.TryAdd(Ticks.Create(Ticks.Start, 38m)));

        Assert.True(builder.IsFull);
    }

    [Fact]
    public void An_incomplete_oldest_bar_is_left_out()
    {
        BarBuilder builder = new(OneMinute, 10);
        AddNewestFirst(builder, Ticks.Create(Ticks.Start, 38m), Ticks.Create(Ticks.Start.AddMinutes(1), 39m));

        PriceBar bar = Assert.Single(builder.ToBars(oldestIsComplete: false));

        Assert.Equal(Ticks.Start.AddMinutes(1), bar.StartUtc);
    }

    [Fact]
    public void A_bar_names_live_before_replay_when_it_has_both()
    {
        BarBuilder builder = new(OneMinute, 1);
        AddNewestFirst(
            builder,
            Ticks.Create(Ticks.Start, 38m, SourceKind.Replay),
            Ticks.Create(Ticks.Start.AddSeconds(1), 38m, SourceKind.Live));

        Assert.Equal([SourceKind.Live, SourceKind.Replay], Assert.Single(builder.ToBars(true)).SourceKinds);
    }

    [Fact]
    public void A_builder_without_ticks_has_no_bars()
    {
        Assert.Empty(new BarBuilder(OneMinute, 1).ToBars(oldestIsComplete: false));
    }

    // The store returns ticks newest first; the tests list them oldest first, as one reads a chart
    private static void AddNewestFirst(BarBuilder builder, params StoredTick[] oldestFirst)
    {
        foreach (StoredTick tick in oldestFirst.Reverse())
        {
            Assert.True(builder.TryAdd(tick));
        }
    }
}
