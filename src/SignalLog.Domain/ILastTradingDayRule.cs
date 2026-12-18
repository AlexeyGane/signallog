namespace SignalLog.Domain;

/// <summary>
/// A kind of last-trading-day rule (ADR 0025): how a product's contract of a month gets the last day on which it
/// trades, counted in a business day calendar. Rule kinds are code; which product uses which kind, with which
/// numbers and which calendar, is data.
/// </summary>
/// <seealso href="https://alexeygane.github.io/signallog/domain/market-conventions/#last-trading-day-rules"/>
public interface ILastTradingDayRule
{
    /// <summary>
    /// How many months before its contract month a contract stops trading: the contract of month M has its last
    /// trading day in month M - n. <see cref="FrontMonth"/> starts its search there, so it never asks the calendar
    /// about contracts that stopped trading long ago.
    /// </summary>
    /// <remarks>
    /// Every rule kind must keep the last trading day in month M - n for every contract month and every calendar,
    /// also after a shift for a holiday. <see cref="FrontMonth.Find"/> relies on it and doesn't check it: a last
    /// trading day later than month M - n makes it throw, but one earlier than month M - n makes it return a later
    /// contract while an earlier one still trades, with no error. A new rule kind needs a test of this, as
    /// <c>LastTradingDayRuleTests</c> has for the rules of TTF and Brent.
    /// </remarks>
    int MonthsBeforeContractMonth { get; }

    /// <summary>
    /// The last trading day of the contract of <paramref name="month"/>, a local date of the calendar.
    /// </summary>
    /// <exception cref="ArgumentOutOfRangeException">The calendar does not cover a date the rule needs.</exception>
    DateOnly GetLastTradingDay(ContractMonth month, BusinessCalendar calendar);
}
