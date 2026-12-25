using SignalLog.Common;
using SignalLog.Contracts;
using SignalLog.Domain;

namespace SignalLog.Adapters.Core;

/// <summary>
/// The replay source (ADR 0011): synthetic last prices of the front month of each product, marked
/// <see cref="SourceKind.Replay"/>.
/// </summary>
/// <remarks>
/// <para>
/// The front month is found on each run from the product's last-trading-day rule and its business day calendar, read
/// through <see cref="IBusinessCalendarSource"/> (ADR 0025). The trading date is the local date of the calendar's zone,
/// so a product rolls to the next contract month at midnight in that zone after the last trading day. Without the
/// calendar, or for a date it does not cover, the run fails rather than guess.
/// </para>
/// <para>
/// The price is a pure function of seed, instrument and time, because a timer function keeps no state between runs:
/// two slow noise layers (hourly and daily knots) and three fast ones (<see cref="ReplayFastNoise"/>, seconds and a
/// minute) with cosine interpolation between the knots, so the price ticks up and down within seconds and wanders
/// within ±<see cref="ReplayInstrument.Range"/> of the base price. The random numbers
/// come from SplitMix64 over a FNV-1a hash of the instrument id, not from <see cref="Random"/> or
/// <see cref="string.GetHashCode()"/>: the sequence of <see cref="Random"/> for a seed and string hash codes are not
/// guaranteed to stay the same across .NET versions and processes. The price depends on the instrument id, so the
/// line of the new front month starts at another level after a roll, as a real roll does.
/// </para>
/// </remarks>
public sealed class ReplaySource : IMarketDataSource
{
    /// <summary>
    /// Weight of the hourly noise layer in the replay price, as a share of the whole noise (no unit). The daily layer
    /// has the rest (<see cref="DailyWeight"/>), so the two weights add up to 1 and the noise stays in [-1, 1].
    /// </summary>
    /// <seealso href="https://alexeygane.github.io/signallog/domain/replay-price-generator/#two-layers"/>
    private const double HourlyWeight = 0.6;

    /// <summary>Weight of the daily noise layer, the rest of <see cref="HourlyWeight"/> (no unit).</summary>
    /// <seealso href="https://alexeygane.github.io/signallog/domain/replay-price-generator/#two-layers"/>
    private const double DailyWeight = 0.4;

    /// <summary>
    /// Salt XORed into the key of the daily layer, so that its knots do not reuse the values of the hourly layer
    /// (no unit): 2^64 divided by φ₃ ≈ 1.2207, rounded down. φ₃ is the third generalized golden ratio, the positive
    /// root of x⁴ = x + 1; the first, φ₁ = φ, is the golden ratio of <see cref="GoldenGamma"/>, the second, φ₂, the
    /// plastic constant [roberts-2018]. Like <see cref="GoldenGamma"/>, an odd number whose bits have no regular
    /// pattern; only that property is used here.
    /// </summary>
    /// <seealso href="https://alexeygane.github.io/signallog/domain/replay-price-generator/#instrument-key"/>
    /// <seealso href="https://alexeygane.github.io/signallog/domain/replay-price-generator/#generalized-golden-ratios"/>
    private const ulong DailySalt = 0xD1B54A32D192ED03; // 15_111_065_706_836_454_659UL

    /// <summary>
    /// The golden gamma of SplitMix64 (no unit): the golden ratio φ = φ₁ ≈ 1.618, the positive root of x² = x + 1,
    /// scaled to 64 bits, 2^64 / φ rounded down, an odd number [jdk8-splittablerandom]. SplitMix64 adds it before
    /// mixing; the generator also multiplies the knot by it, so that neighbouring knots start far apart.
    /// </summary>
    /// <seealso href="https://alexeygane.github.io/signallog/domain/replay-price-generator/#splitmix64"/>
    private const ulong GoldenGamma = 0x9E3779B97F4A7C15; // 11_400_714_819_323_198_485UL

    /// <summary>First multiplier of the Mix13 finalizer, an odd number (no unit) [stafford-2011].</summary>
    /// <seealso href="https://alexeygane.github.io/signallog/domain/replay-price-generator/#mix13"/>
    private const ulong MixMultiplier1 = 0xBF58476D1CE4E5B9; // 13_787_848_793_156_543_929UL

    /// <summary>Second multiplier of the Mix13 finalizer, an odd number (no unit) [stafford-2011].</summary>
    /// <seealso href="https://alexeygane.github.io/signallog/domain/replay-price-generator/#mix13"/>
    private const ulong MixMultiplier2 = 0x94D049BB133111EB; // 10_723_151_780_598_845_931UL

    /// <summary>First shift of the Mix13 finalizer, in bits [stafford-2011].</summary>
    /// <seealso href="https://alexeygane.github.io/signallog/domain/replay-price-generator/#mix13"/>
    private const int MixShift1 = 30;

    /// <summary>Second shift of the Mix13 finalizer, in bits [stafford-2011].</summary>
    /// <seealso href="https://alexeygane.github.io/signallog/domain/replay-price-generator/#mix13"/>
    private const int MixShift2 = 27;

    /// <summary>Last shift of the Mix13 finalizer, in bits [stafford-2011].</summary>
    /// <seealso href="https://alexeygane.github.io/signallog/domain/replay-price-generator/#mix13"/>
    private const int MixShift3 = 31;

    /// <summary>
    /// Bits in the significand of a <see cref="double"/>, 52 stored and 1 implicit: the number of random bits a
    /// value in [0, 1) can hold exactly [jdk8-splittablerandom].
    /// </summary>
    /// <seealso href="https://alexeygane.github.io/signallog/domain/replay-price-generator/#uniform"/>
    private const int SignificandBits = 53;

    /// <summary>
    /// Low bits of the 64-bit value that a <see cref="double"/> cannot hold, 64 - 53, in bits: the shift keeps the
    /// high <see cref="SignificandBits"/> bits [jdk8-splittablerandom].
    /// </summary>
    /// <seealso href="https://alexeygane.github.io/signallog/domain/replay-price-generator/#uniform"/>
    private const int DiscardedBits = 11;

    /// <summary>
    /// 2^-53, the step between neighbouring values in [0, 1) when the top <see cref="SignificandBits"/> bits of a
    /// 64-bit value are scaled, so every k / 2^53 is equally likely [jdk8-splittablerandom].
    /// </summary>
    /// <seealso href="https://alexeygane.github.io/signallog/domain/replay-price-generator/#uniform"/>
    private const double UnitIntervalStep = 1.0 / (1UL << SignificandBits);

    private const int SecondsPerMinute = 60;

    /// <summary>The start of replay time, 2026-01-01 00:00 UTC: knots are counted from it.</summary>
    /// <seealso href="https://alexeygane.github.io/signallog/domain/replay-price-generator/#knots"/>
    private static readonly DateTimeOffset Epoch = new(2026, 1, 1, 0, 0, 0, TimeSpan.Zero);

    private readonly ReplayOptions _options;
    private readonly IBusinessCalendarSource _calendars;
    private readonly TimeProvider _timeProvider;

    /// <summary>Creates the source.</summary>
    public ReplaySource(ReplayOptions options, IBusinessCalendarSource calendars, TimeProvider timeProvider)
    {
        ArgumentNullException.ThrowIfNull(options);
        ArgumentNullException.ThrowIfNull(calendars);
        ArgumentNullException.ThrowIfNull(timeProvider);

        _options = options;
        _calendars = calendars;
        _timeProvider = timeProvider;
    }

    /// <inheritdoc />
    public string AdapterId => "replay";

    /// <inheritdoc />
    public async ValueTask<IReadOnlyList<PriceTickData>> GetTicksAsync(CancellationToken cancellationToken)
    {
        cancellationToken.ThrowIfCancellationRequested();

        DateTimeOffset now = _timeProvider.GetUtcNow();
        // The wire format carries milliseconds (ADR 0017)
        DateTimeOffset eventTime = new(now.Ticks - (now.Ticks % TimeSpan.TicksPerMillisecond), TimeSpan.Zero);
        List<PriceTickData> ticks = new(_options.Products.Count);
        foreach (ReplayProduct product in _options.Products)
        {
            ticks.Add(await GetTickAsync(product, eventTime, cancellationToken).ConfigureAwait(false));
        }

        return ticks;
    }

    /// <summary>
    /// The tick with the number <paramref name="number"/> of a stream that takes the products in turn, at
    /// <paramref name="eventTime"/>, a whole millisecond (ADR 0017).
    /// </summary>
    public ValueTask<PriceTickData> GetTickAsync(
        long number,
        DateTimeOffset eventTime,
        CancellationToken cancellationToken)
    {
        ArgumentOutOfRangeException.ThrowIfNegative(number);

        ReplayProduct product = _options.Products[(int)(number % _options.Products.Count)];

        return GetTickAsync(product, eventTime, cancellationToken);
    }

    /// <summary>
    /// The instrument of the front month of <paramref name="product"/> at <paramref name="time"/>, on the local date
    /// of the product's calendar.
    /// </summary>
    /// <exception cref="InvalidOperationException">The calendar is not in the store.</exception>
    /// <exception cref="ArgumentOutOfRangeException">The calendar does not cover the date.</exception>
    public async ValueTask<ReplayInstrument> GetFrontMonthAsync(
        ReplayProduct product,
        DateTimeOffset time,
        CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(product);

        BusinessCalendar calendar =
            await _calendars.GetAsync(product.CalendarId, cancellationToken).ConfigureAwait(false);
        DateOnly tradingDate = calendar.GetLocalDate(time);
        ContractMonth month = FrontMonth.Find(product.LastTradingDayRule, calendar, tradingDate);

        return product.ToInstrument(month);
    }

    /// <summary>The synthetic price of an instrument at a time, rounded to its tick size.</summary>
    public static decimal PriceAt(ReplayInstrument instrument, long seed, DateTimeOffset time)
    {
        ArgumentNullException.ThrowIfNull(instrument);

        ulong key = SplitMix64(unchecked((ulong)seed) ^ Fnv1a.Hash64(instrument.InstrumentId));
        double minutes = (time - Epoch).TotalMinutes;
        double hourly = Smooth(key, minutes / TimeSpan.MinutesPerHour);
        double daily = Smooth(key ^ DailySalt, minutes / TimeSpan.MinutesPerDay);
        double noise = (HourlyWeight * hourly) + (DailyWeight * daily);

        // The slow layers get the band without the reach of the fast ones, so the price never leaves the band
        double tickSize = (double)instrument.TickSize;
        double fastReach = ReplayFastNoise.ReachTicks * instrument.FastNoise * tickSize;
        double slowReach = ((double)instrument.BasePrice * instrument.Range) - fastReach;
        double fast = 0.0;
        foreach (ReplayFastNoise layer in ReplayFastNoise.Layers)
        {
            // Another salt per layer, so that its knots do not reuse the values of the other layers
            ulong layerKey = key ^ SplitMix64((ulong)layer.KnotSeconds);
            fast += layer.AmplitudeTicks * Smooth(layerKey, minutes * SecondsPerMinute / layer.KnotSeconds);
        }

        double offset = (slowReach * noise) + (fast * instrument.FastNoise * tickSize);
        decimal price = instrument.BasePrice + (decimal)offset;

        return Math.Round(price / instrument.TickSize, MidpointRounding.ToEven) * instrument.TickSize;
    }

    private async ValueTask<PriceTickData> GetTickAsync(
        ReplayProduct product,
        DateTimeOffset eventTime,
        CancellationToken cancellationToken)
    {
        ReplayInstrument instrument =
            await GetFrontMonthAsync(product, eventTime, cancellationToken).ConfigureAwait(false);

        return new PriceTickData
        {
            InstrumentId = instrument.InstrumentId,
            Price = PriceAt(instrument, _options.Seed, eventTime),
            Currency = instrument.Currency,
            Unit = instrument.Unit,
            PriceType = PriceType.Last,
            EventTimeUtc = eventTime,
            SourceKind = SourceKind.Replay,
        };
    }

    // Value noise in [-1, 1]: random values at whole knots, cosine interpolation in between
    private static double Smooth(ulong key, double x)
    {
        double knot = Math.Floor(x);
        double fraction = x - knot;
        long k = (long)knot;
        double a = Uniform(key, k);
        double b = Uniform(key, k + 1);

        return a + ((b - a) * CosineWeight(fraction));
    }

    /// <summary>
    /// The weight of cosine interpolation, (1 - cos(π · f)) / 2 [bourke-1999]: 0 at f = 0 and 1 at f = 1, with zero
    /// slope at both ends, so the curve has no corner at a knot. The 1 and the 2 move cos(π · f), which falls from 1
    /// to -1, into a weight that rises from 0 to 1.
    /// </summary>
    /// <seealso href="https://alexeygane.github.io/signallog/domain/replay-price-generator/#cosine-interpolation"/>
    private static double CosineWeight(double fraction)
    {
        return (1.0 - Math.Cos(Math.PI * fraction)) / 2.0;
    }

    // A value in [-1, 1) determined by key and knot: the top 53 bits scaled to [0, 1), then stretched to [-1, 1)
    private static double Uniform(ulong key, long knot)
    {
        ulong bits = SplitMix64(key ^ unchecked((ulong)knot * GoldenGamma));
        double unit = (bits >> DiscardedBits) * UnitIntervalStep;

        return (unit * 2.0) - 1.0;
    }

    /// <summary>
    /// SplitMix64, the generator of Steele, Lea and Flood [steele-2014] as Java's <c>SplittableRandom</c> implements
    /// it [jdk8-splittablerandom]: it adds <see cref="GoldenGamma"/> and mixes the bits with Stafford's Mix13
    /// finalizer [stafford-2011]. Every step is a bijection modulo 2^64, and one flipped input bit flips about half
    /// of the output bits.
    /// </summary>
    /// <seealso href="https://alexeygane.github.io/signallog/domain/replay-price-generator/#splitmix64"/>
    private static ulong SplitMix64(ulong value)
    {
        unchecked
        {
            ulong z = value + GoldenGamma;
            z = (z ^ (z >> MixShift1)) * MixMultiplier1;
            z = (z ^ (z >> MixShift2)) * MixMultiplier2;

            return z ^ (z >> MixShift3);
        }
    }
}
