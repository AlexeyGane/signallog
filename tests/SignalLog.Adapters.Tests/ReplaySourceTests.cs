using System.Globalization;

using Microsoft.Extensions.Time.Testing;

using SignalLog.Adapters.Core;
using SignalLog.Contracts;
using SignalLog.Domain;

namespace SignalLog.Adapters.Tests;

// The replay source is a pure function of seed, instrument and time (ADR 0011): reproducible, bounded, on the tick
// grid; it prices the front month of each product on the UK business days of the reference data (ADR 0025).
public sealed class ReplaySourceTests
{
    private static readonly DateTimeOffset Now = new(2026, 11, 11, 9, 15, 2, 123, TimeSpan.Zero);
    private static readonly ReplayOptions Options = new();

    private static readonly IReadOnlyList<ReplayFastNoise> FastLayers = ReplayFastNoise.Layers;

    // The front months on 11 November 2026, the instruments the known prices were computed for
    private static readonly ReplayInstrument[] Instruments =
    [
        Options.Products[0].ToInstrument(new ContractMonth(2026, 12)),
        Options.Products[1].ToInstrument(new ContractMonth(2027, 1)),
    ];

    [Fact]
    public async Task Same_seed_and_time_give_the_same_ticks_in_another_instance()
    {
        CancellationToken cancellationToken = TestContext.Current.CancellationToken;
        IReadOnlyList<PriceTickData> first = await NewSource(Options, Now).GetTicksAsync(cancellationToken);
        IReadOnlyList<PriceTickData> second =
            await NewSource(new ReplayOptions(), Now).GetTicksAsync(cancellationToken);

        Assert.Equal(first, second);
    }

    // Prices of the default options before the constants were named (AB#53): a change of a constant changes them
    [Theory]
    [InlineData(0, 0, "82.725")]
    [InlineData(0, 1, "88.045")]
    [InlineData(0, 2, "84.015")]
    [InlineData(1, 0, "92.42")]
    [InlineData(1, 1, "91.23")]
    [InlineData(1, 2, "88.58")]
    public void Known_prices_without_the_fast_noise_stay_the_same(int instrument, int days, string expected)
    {
        ReplayInstrument replayInstrument = Instruments[instrument];

        decimal price = ReplaySource.PriceAt(replayInstrument, Options.Seed, Now.AddDays(days), []);

        Assert.Equal(decimal.Parse(expected, CultureInfo.InvariantCulture), price);
    }

    // AB#110: the movement of the price at 2.5 ticks per second for each instrument, the rate of the demo.
    // Without the fast noise the direction changes less than once an hour; with it, several times a minute
    [Fact]
    public void The_fast_noise_makes_the_price_go_up_and_down_within_seconds()
    {
        foreach (ReplayInstrument instrument in Instruments)
        {
            Movement before = Measure(instrument, []);
            Movement after = Measure(instrument, FastLayers);
            string text = $"{instrument.InstrumentId}: before {before}, after {after}";
            TestContext.Current.SendDiagnosticMessage(text);
            TestContext.Current.TestOutputHelper?.WriteLine(text);

            Assert.True(before.TurnsPerMinute < 0.1, text);
            Assert.True(after.TurnsPerMinute > 5, text);
            Assert.True(after.NewPrices > 1.5 * before.NewPrices, text);
            Assert.True(after.NewPollPrices > 0.5, text);
        }
    }

    [Fact]
    public void Another_seed_gives_other_prices()
    {
        ReplayInstrument ttf = Instruments[0];
        int differences = 0;
        for (int minute = 0; minute < 60; minute++)
        {
            DateTimeOffset time = Now.AddMinutes(minute);
            if (ReplaySource.PriceAt(ttf, 1, time, FastLayers) != ReplaySource.PriceAt(ttf, 2, time, FastLayers))
            {
                differences++;
            }
        }

        Assert.True(differences > 50, $"{differences} of 60 minutes differ");
    }

    [Fact]
    public void Prices_stay_in_the_band_on_the_tick_grid_and_move_between_runs()
    {
        foreach (ReplayInstrument instrument in Instruments)
        {
            decimal low = instrument.BasePrice * (decimal)(1.0 - instrument.Range);
            decimal high = instrument.BasePrice * (decimal)(1.0 + instrument.Range);
            HashSet<decimal> distinct = [];
            // three days, one run per minute
            for (int minute = 0; minute < 3 * 24 * 60; minute++)
            {
                decimal price = ReplaySource.PriceAt(instrument, Options.Seed, Now.AddMinutes(minute), FastLayers);
                Assert.InRange(price, low - instrument.TickSize, high + instrument.TickSize);
                Assert.Equal(0m, price % instrument.TickSize);
                _ = distinct.Add(price);
            }

            string text = $"{instrument.InstrumentId}: only {distinct.Count} distinct prices in three days";
            Assert.True(distinct.Count > 200, text);
        }
    }

    [Fact]
    public void Consecutive_minutes_move_by_small_steps()
    {
        foreach (ReplayInstrument instrument in Instruments)
        {
            decimal limit = instrument.BasePrice * (decimal)instrument.Range * 0.1m;
            for (int minute = 0; minute < 24 * 60; minute++)
            {
                DateTimeOffset time = Now.AddMinutes(minute);
                decimal price = ReplaySource.PriceAt(instrument, Options.Seed, time, FastLayers);
                decimal next = ReplaySource.PriceAt(instrument, Options.Seed, time.AddMinutes(1), FastLayers);
                decimal step = Math.Abs(next - price);
                Assert.True(step <= limit, $"{instrument.InstrumentId}: a step of {step} within one minute");
            }
        }
    }

    [Fact]
    public async Task Ticks_are_replay_last_prices_of_every_instrument_at_the_current_millisecond()
    {
        DateTimeOffset withSubMilliseconds = Now.AddTicks(4567);

        IReadOnlyList<PriceTickData> ticks =
            await NewSource(Options, withSubMilliseconds).GetTicksAsync(TestContext.Current.CancellationToken);

        Assert.Equal(["NDEX.TFM.2026-12", "IFEU.BRN.2027-01"], ticks.Select(static t => t.InstrumentId));
        Assert.All(ticks, static t =>
        {
            Assert.Equal(SourceKind.Replay, t.SourceKind);
            Assert.Equal(PriceType.Last, t.PriceType);
            Assert.Equal(Now, t.EventTimeUtc);
        });
        Assert.Equal("EUR", ticks[0].Currency);
        Assert.Equal("bbl", ticks[1].Unit);
    }

    [Fact]
    public async Task Default_instruments_are_valid_instrument_ids()
    {
        IReadOnlyList<PriceTickData> ticks =
            await NewSource(Options, Now).GetTicksAsync(TestContext.Current.CancellationToken);

        Assert.All(ticks, static t => Assert.True(Identifiers.IsInstrumentId(t.InstrumentId), t.InstrumentId));
    }

    // ADR 0025, confirmation: both products roll at midnight in London after their last trading day, 30 December 2026
    [Theory]
    [InlineData("2026-12-30T23:59:59.999Z", "NDEX.TFM.2027-01", "IFEU.BRN.2027-02")]
    [InlineData("2026-12-31T00:00:00.000Z", "NDEX.TFM.2027-02", "IFEU.BRN.2027-03")]
    public async Task The_front_months_roll_at_midnight_in_london(string time, string ttf, string brent)
    {
        DateTimeOffset now = DateTimeOffset.Parse(time, CultureInfo.InvariantCulture);

        IReadOnlyList<PriceTickData> ticks =
            await NewSource(Options, now).GetTicksAsync(TestContext.Current.CancellationToken);

        Assert.Equal([ttf, brent], ticks.Select(static t => t.InstrumentId));
    }

    // In summer London is an hour ahead of UTC: TTF August 2027 stops on 29 July, and 23:00 UTC is already 30 July
    [Theory]
    [InlineData("2027-07-29T22:59:59Z", "NDEX.TFM.2027-08")]
    [InlineData("2027-07-29T23:00:00Z", "NDEX.TFM.2027-09")]
    public async Task The_trading_date_is_the_date_in_london_in_summer_too(string time, string expected)
    {
        DateTimeOffset now = DateTimeOffset.Parse(time, CultureInfo.InvariantCulture);

        ReplayInstrument instrument = await NewSource(Options, now)
            .GetFrontMonthAsync(Options.Products[0], now, TestContext.Current.CancellationToken);

        Assert.Equal(expected, instrument.InstrumentId);
    }

    [Fact]
    public async Task Without_the_calendar_the_run_fails()
    {
        ReplaySource source = new(Options, new FixedCalendarSource(), new FakeTimeProvider(Now));

        InvalidOperationException exception = await Assert.ThrowsAsync<InvalidOperationException>(
            async () => await source.GetTicksAsync(TestContext.Current.CancellationToken));

        Assert.Contains(ReplayOptions.UkBusinessDays, exception.Message, StringComparison.Ordinal);
    }

    [Fact]
    public async Task On_a_date_the_calendar_does_not_cover_the_run_fails()
    {
        // The day comes from the calendar, so the test still holds when the calendar gets another year
        DateOnly firstUnknownDay = ReferenceCalendars.UkBusinessDays.CoversThrough.AddDays(1);
        DateTimeOffset afterTheCoverage = new(firstUnknownDay, new TimeOnly(9, 0), TimeSpan.Zero);

        ReplaySource source = NewSource(Options, afterTheCoverage);

        await Assert.ThrowsAsync<ArgumentOutOfRangeException>(
            async () => await source.GetTicksAsync(TestContext.Current.CancellationToken));
    }

    // The movement over 6 hours, from 09:15 UTC: long enough to see both directions of the hourly layer
    private static Movement Measure(ReplayInstrument instrument, IReadOnlyList<ReplayFastNoise> layers)
    {
        const int hours = 6;
        const int ticksPerPoll = 5;
        TimeSpan step = TimeSpan.FromMilliseconds(400);
        int count = (int)(TimeSpan.FromHours(hours) / step);
        decimal[] prices = [.. Enumerable.Range(0, count)
            .Select(i => ReplaySource.PriceAt(instrument, Options.Seed, Now + (i * step), layers))];

        int[] moves = [.. prices.Zip(prices.Skip(1), static (a, b) => Math.Sign(b - a)).Where(static m => m != 0)];
        decimal[] polls = [.. prices.Where(static (_, i) => i % ticksPerPoll == 0)];
        int turns = moves.Zip(moves.Skip(1), static (a, b) => a != b).Count(static turned => turned);
        int newPolls = polls.Zip(polls.Skip(1), static (a, b) => a != b).Count(static isNew => isNew);

        return new Movement(
            (double)moves.Length / (count - 1),
            (double)newPolls / (polls.Length - 1),
            turns / TimeSpan.FromHours(hours).TotalMinutes);
    }

    // Shares of ticks and of polls of the page (every 2 seconds) with a new price, and changes of direction
    private sealed record Movement(double NewPrices, double NewPollPrices, double TurnsPerMinute);

    private static ReplaySource NewSource(ReplayOptions options, DateTimeOffset now)
    {
        return new ReplaySource(options, FixedCalendarSource.Uk, new FakeTimeProvider(now));
    }
}
