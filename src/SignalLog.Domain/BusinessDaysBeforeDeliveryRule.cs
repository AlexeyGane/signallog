namespace SignalLog.Domain;

/// <summary>
/// A last-trading-day rule kind: trading ends a number of business days before the first calendar day of the
/// delivery month. ICE Endex Dutch TTF Natural Gas Futures stop two UK business days before it [ice-tfm].
/// </summary>
/// <seealso href="https://alexeygane.github.io/signallog/domain/market-conventions/#last-trading-day-rules"/>
/// <seealso href="https://www.ice.com/products/27996665/Dutch-TTF-Gas-Futures">[ice-tfm]</seealso>
public sealed class BusinessDaysBeforeDeliveryRule : ILastTradingDayRule
{
    /// <summary>
    /// The most business days the rule may count back, in business days. A month has about 20 business days, so up
    /// to 10 the last trading day always falls in the month before delivery, which
    /// <see cref="MonthsBeforeContractMonth"/> states.
    /// </summary>
    /// <seealso href="https://alexeygane.github.io/signallog/domain/market-conventions/#last-trading-day-rules"/>
    public const int MaxBusinessDays = 10;

    /// <summary>Creates the rule.</summary>
    /// <param name="businessDays">
    /// How many business days before the first day of the delivery month trading ends, in business days: 2 for TTF.
    /// </param>
    public BusinessDaysBeforeDeliveryRule(int businessDays)
    {
        ArgumentOutOfRangeException.ThrowIfNegativeOrZero(businessDays);
        ArgumentOutOfRangeException.ThrowIfGreaterThan(businessDays, MaxBusinessDays);

        BusinessDays = businessDays;
    }

    /// <summary>How many business days before the first day of the delivery month trading ends.</summary>
    public int BusinessDays { get; }

    /// <inheritdoc/>
    /// <remarks>One: trading ends in the month before delivery.</remarks>
    public int MonthsBeforeContractMonth => 1;

    /// <inheritdoc/>
    public DateOnly GetLastTradingDay(ContractMonth month, BusinessCalendar calendar)
    {
        ArgumentNullException.ThrowIfNull(calendar);

        DateOnly day = month.FirstDay;
        for (int counted = 0; counted < BusinessDays; counted++)
        {
            day = calendar.GetPreviousBusinessDay(day);
        }

        return day;
    }
}
