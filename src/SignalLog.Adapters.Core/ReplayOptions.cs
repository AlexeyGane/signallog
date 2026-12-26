using SignalLog.Domain;

namespace SignalLog.Adapters.Core;

/// <summary>Settings of the replay source (ADR 0011), bound to the section <c>Replay</c> of the app settings.</summary>
public sealed class ReplayOptions
{
    /// <summary>
    /// The calendar of the defaults, the bank holidays of England and Wales, in which ICE counts the business days of
    /// TTF and Brent (ADR 0025).
    /// </summary>
    /// <seealso href="https://alexeygane.github.io/signallog/domain/market-conventions/#last-trading-day-rules"/>
    public const string UkBusinessDays = "uk-business-days";

    /// <summary>
    /// TTF stops trading two UK business days before the first day of the delivery month [ice-tfm], in business days.
    /// </summary>
    /// <seealso href="https://alexeygane.github.io/signallog/domain/market-conventions/#last-trading-day-rules"/>
    /// <seealso href="https://www.ice.com/products/27996665/Dutch-TTF-Gas-Futures">[ice-tfm]</seealso>
    public const int TtfBusinessDaysBeforeDelivery = 2;

    /// <summary>
    /// Brent stops trading on the last business day of the second month before the contract month [ice-brn], in
    /// months.
    /// </summary>
    /// <seealso href="https://alexeygane.github.io/signallog/domain/market-conventions/#last-trading-day-rules"/>
    /// <seealso href="https://www.ice.com/products/219/Brent-Crude-Futures">[ice-brn]</seealso>
    public const int BrentMonthsBeforeContractMonth = 2;

    /// <summary>
    /// How long a calendar is kept before it is read again, one day: ADR 0025 has the apps read a calendar once a
    /// day, which is about one request unit a day for each calendar.
    /// </summary>
    /// <seealso href="https://alexeygane.github.io/signallog/domain/replay-price-generator/#front-month"/>
    public static readonly TimeSpan DefaultCalendarCacheDuration = TimeSpan.FromDays(1);

    /// <summary>
    /// The default of <see cref="FastLayers"/>: 1 price step with knots every 2 seconds, 3 steps every 15 seconds and
    /// 6 steps every 60 seconds. Assumptions of the author, not measurements of a market; for the 1 step of the fastest
    /// layer, [benzaquen-2016] (equation 6, table III) finds noise of the order of the price step.
    /// </summary>
    /// <seealso href="https://alexeygane.github.io/signallog/domain/replay-price-generator/#fast-layers"/>
    /// <seealso href="https://arxiv.org/abs/1602.03011">[benzaquen-2016]</seealso>
    public const string DefaultFastLayers = "2:1, 15:3, 60:6";

    /// <summary>
    /// The default of <see cref="Seed"/> (no unit), the date on which the generator was written, 2026-11-11: any number
    /// would do, and it must not change, because another one gives other prices.
    /// </summary>
    /// <seealso href="https://alexeygane.github.io/signallog/domain/replay-price-generator/#instrument-key"/>
    public const long DefaultSeed = 20261111;

    /// <summary>Seed of the generator; the same seed gives the same prices at the same time.</summary>
    public long Seed { get; init; } = DefaultSeed;

    /// <summary>How long a business day calendar is kept before it is read again.</summary>
    public TimeSpan CalendarCacheDuration { get; init; } = DefaultCalendarCacheDuration;

    /// <summary>
    /// The fast noise layers: for each the seconds between two knots, a colon and the most that it moves the price, in
    /// minimum price steps, with a comma between layers. Empty for none. One text and not a list, so it is one app
    /// setting. Another value gives other prices for the same seed and time.
    /// </summary>
    public string FastLayers { get; init; } = DefaultFastLayers;

    /// <summary>
    /// Products to replay, each priced in its front month. Until the products are reference data in the store
    /// (ADR 0025), the defaults name their rules here, with levels and bands near the market of November 2026 (Brent
    /// about 91 USD/bbl after daily moves of 5–8 %, TTF about 82–90 EUR/MWh after a weekly fall of 17.7 %).
    /// The price steps are those of the contracts [ice-tfm] [ice-brn].
    /// </summary>
    /// <seealso href="https://alexeygane.github.io/signallog/domain/replay-price-generator/#band"/>
    /// <seealso href="https://www.ice.com/products/27996665/Dutch-TTF-Gas-Futures">[ice-tfm]</seealso>
    /// <seealso href="https://www.ice.com/products/219/Brent-Crude-Futures">[ice-brn]</seealso>
    public IReadOnlyList<ReplayProduct> Products { get; init; } =
    [
        new ReplayProduct
        {
            ProductId = "NDEX.TFM",
            CalendarId = UkBusinessDays,
            LastTradingDayRule = new BusinessDaysBeforeDeliveryRule(TtfBusinessDaysBeforeDelivery),
            BasePrice = 85.000m,
            Currency = "EUR",
            Unit = "MWh",
            TickSize = 0.005m,
            Range = 0.08,
        },
        new ReplayProduct
        {
            ProductId = "IFEU.BRN",
            CalendarId = UkBusinessDays,
            LastTradingDayRule = new LastBusinessDayBeforeContractMonthRule(BrentMonthsBeforeContractMonth),
            BasePrice = 91.00m,
            Currency = "USD",
            Unit = "bbl",
            TickSize = 0.01m,
            Range = 0.06,
        },
    ];

    /// <summary>
    /// True when <see cref="FastLayers"/> can be read and together the layers stay inside the band of every product.
    /// </summary>
    public bool HasValidFastLayers()
    {
        if (ReplayFastNoise.Parse(FastLayers) is not { } layers)
        {
            return false;
        }

        double reachTicks = layers.Sum(static layer => layer.AmplitudeTicks);

        return Products.All(product =>
            reachTicks * (double)product.TickSize <= (double)product.BasePrice * product.Range);
    }
}
