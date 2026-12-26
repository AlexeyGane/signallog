namespace SignalLog.Domain;

/// <summary>
/// A last-trading-day rule kind: trading ends on the last business day of a month a number of months before the
/// contract month, or one business day earlier when that day is the business day before Christmas Day or before New
/// Year's Day. ICE Brent Crude Futures count two months back: the March contract stops on the last business day of
/// January [ice-brn].
/// </summary>
/// <seealso href="https://alexeygane.github.io/signallog/domain/market-conventions/#last-trading-day-rules"/>
/// <seealso href="https://www.ice.com/products/219/Brent-Crude-Futures">[ice-brn]</seealso>
public sealed class LastBusinessDayBeforeContractMonthRule : ILastTradingDayRule
{
    /// <summary>The month of Christmas Day and of the eve of New Year's Day, December.</summary>
    private const int December = 12;

    /// <summary>The day of the month of Christmas Day, 25 December [ice-brn].</summary>
    /// <seealso href="https://alexeygane.github.io/signallog/domain/market-conventions/#last-trading-day-rules"/>
    /// <seealso href="https://www.ice.com/products/219/Brent-Crude-Futures">[ice-brn]</seealso>
    private const int ChristmasDay = 25;

    /// <summary>Creates the rule.</summary>
    /// <param name="monthsBefore">
    /// How many months before the contract month trading ends, in months: 2 for Brent.
    /// </param>
    public LastBusinessDayBeforeContractMonthRule(int monthsBefore)
    {
        ArgumentOutOfRangeException.ThrowIfNegativeOrZero(monthsBefore);

        MonthsBeforeContractMonth = monthsBefore;
    }

    /// <inheritdoc/>
    public int MonthsBeforeContractMonth { get; }

    /// <inheritdoc/>
    public DateOnly GetLastTradingDay(ContractMonth month, BusinessCalendar calendar)
    {
        ArgumentNullException.ThrowIfNull(calendar);

        // The last business day of month M - n is the business day before the first day of month M - n + 1
        ContractMonth followingMonth = month.AddMonths(1 - MonthsBeforeContractMonth);
        DateOnly lastBusinessDay = calendar.GetPreviousBusinessDay(followingMonth.FirstDay);

        // Both eves fall in December; checking only then keeps the calendar from being asked about other years
        if (lastBusinessDay.Month == December && IsEveOfChristmasOrNewYear(lastBusinessDay, calendar))
        {
            return calendar.GetPreviousBusinessDay(lastBusinessDay);
        }

        return lastBusinessDay;
    }

    // True for the business day before Christmas Day and the business day before New Year's Day
    private static bool IsEveOfChristmasOrNewYear(DateOnly day, BusinessCalendar calendar)
    {
        DateOnly christmasDay = new(day.Year, December, ChristmasDay);
        // The day is in December, so the first day of the next month is New Year's Day
        DateOnly newYearsDay = ContractMonth.FromDate(day).AddMonths(1).FirstDay;

        return day == calendar.GetPreviousBusinessDay(christmasDay)
            || day == calendar.GetPreviousBusinessDay(newYearsDay);
    }
}
