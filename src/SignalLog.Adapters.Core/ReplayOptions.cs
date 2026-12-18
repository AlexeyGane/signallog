using SignalLog.Domain;

namespace SignalLog.Adapters.Core;

/// <summary>Settings of the replay source (ADR 0011).</summary>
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
    public const int TtfBusinessDaysBeforeDelivery = 2;

    /// <summary>
    /// Brent stops trading on the last business day of the second month before the contract month [ice-brn], in
    /// months.
    /// </summary>
    /// <seealso href="https://alexeygane.github.io/signallog/domain/market-conventions/#last-trading-day-rules"/>
    public const int BrentMonthsBeforeContractMonth = 2;

    /// <summary>
    /// How long a calendar is kept before it is read again, one day: ADR 0025 has the apps read a calendar once a
    /// day, which is about one request unit a day for each calendar.
    /// </summary>
    /// <seealso href="https://alexeygane.github.io/signallog/domain/replay-price-generator/#front-month"/>
    public static readonly TimeSpan DefaultCalendarCacheDuration = TimeSpan.FromDays(1);

    /// <summary>Seed of the generator; the same seed gives the same prices at the same time.</summary>
    public long Seed { get; init; } = 20261111;

    /// <summary>How long a business day calendar is kept before it is read again.</summary>
    public TimeSpan CalendarCacheDuration { get; init; } = DefaultCalendarCacheDuration;

    /// <summary>
    /// Products to replay, each priced in its front month. Until the products are reference data in the store
    /// (ADR 0025), the defaults name their rules here, with levels and bands near the market of November 2026 (Brent
    /// about 91 USD/bbl after daily moves of 5–8 %, TTF about 82–90 EUR/MWh after a weekly fall of 17.7 %).
    /// </summary>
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
}
