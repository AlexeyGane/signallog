using System.Globalization;

namespace SignalLog.Domain;

/// <summary>
/// The front month of a product (ADR 0014, ADR 0025): the nearest contract month that still trades on a trading
/// date. A contract trades until the end of its last trading day; the local date of the calendar stands in for the
/// trading day, so the front month moves on at midnight of the calendar's zone after the last trading day.
/// </summary>
/// <seealso href="https://alexeygane.github.io/signallog/adr/0025-reference-data-and-market-calendars/"/>
public static class FrontMonth
{
    /// <summary>
    /// The most contracts <see cref="Find"/> tries, in contracts. The first one tried stops trading in the month of
    /// the trading date or later; when it has stopped, the next one stops a month later, after the trading date.
    /// </summary>
    private const int MaxContractsTried = 2;

    /// <summary>
    /// The front month on <paramref name="tradingDate"/>, a local date of <paramref name="calendar"/>: the first
    /// contract month whose last trading day under <paramref name="rule"/> is that date or later.
    /// </summary>
    /// <exception cref="ArgumentOutOfRangeException">The calendar does not cover a date the rule needs.</exception>
    public static ContractMonth Find(ILastTradingDayRule rule, BusinessCalendar calendar, DateOnly tradingDate)
    {
        ArgumentNullException.ThrowIfNull(rule);
        ArgumentNullException.ThrowIfNull(calendar);

        // Contracts of earlier months stopped trading in a month before the trading date
        ContractMonth month = ContractMonth.FromDate(tradingDate).AddMonths(rule.MonthsBeforeContractMonth);
        for (int tried = 0; tried < MaxContractsTried; tried++)
        {
            if (tradingDate <= rule.GetLastTradingDay(month, calendar))
            {
                return month;
            }

            month = month.AddMonths(1);
        }

        // O: the round-trip format of a date, yyyy-MM-dd
        string message = string.Create(
            CultureInfo.InvariantCulture,
            $"None of {MaxContractsTried} contracts tried trades on {tradingDate:O} in the calendar {calendar.Id}.");
        throw new InvalidOperationException(message);
    }
}
