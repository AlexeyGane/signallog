namespace SignalLog.Domain.Tests;

// The examples of docs/domain/market-conventions.md and of ADR 0025 on the UK business days of 2026 and 2027
public sealed class LastTradingDayRuleTests
{
    private static readonly BusinessDaysBeforeDeliveryRule Ttf = new(2);
    private static readonly LastBusinessDayBeforeContractMonthRule Brent = new(2);

    [Theory]
    [InlineData(2026, 12, "2026-11-27")]
    [InlineData(2027, 1, "2026-12-30")]
    [InlineData(2027, 2, "2027-01-28")]
    [InlineData(2027, 8, "2027-07-29")]
    public void Ttf_stops_two_uk_business_days_before_delivery(int year, int month, string expected)
    {
        DateOnly lastTradingDay = Ttf.GetLastTradingDay(new ContractMonth(year, month), Calendars.UkBusinessDays);

        Assert.Equal(DateOnly.Parse(expected, null), lastTradingDay);
    }

    [Theory]
    [InlineData(2027, 1, "2026-11-30")]
    [InlineData(2027, 3, "2027-01-29")]
    public void Brent_stops_on_the_last_business_day_of_the_second_month_before(int year, int month, string expected)
    {
        DateOnly lastTradingDay = Brent.GetLastTradingDay(new ContractMonth(year, month), Calendars.UkBusinessDays);

        Assert.Equal(DateOnly.Parse(expected, null), lastTradingDay);
    }

    [Fact]
    public void Brent_stops_a_day_earlier_when_the_last_business_day_is_the_eve_of_new_year()
    {
        // 31 December 2026 is the last business day of December and the business day before New Year's Day
        DateOnly lastTradingDay = Brent.GetLastTradingDay(new ContractMonth(2027, 2), Calendars.UkBusinessDays);

        Assert.Equal(new DateOnly(2026, 12, 30), lastTradingDay);
    }

    [Fact]
    public void Brent_stops_a_day_earlier_when_the_last_business_day_is_the_eve_of_christmas()
    {
        // With 25 to 31 December closed, 24 December is the last business day and the eve of Christmas
        DateOnly lastTradingDay =
            Brent.GetLastTradingDay(new ContractMonth(2027, 2), Calendars.ClosedAfterChristmasEve);

        Assert.Equal(new DateOnly(2026, 12, 23), lastTradingDay);
    }

    [Fact]
    public void The_rules_say_in_which_month_before_the_contract_month_trading_ends()
    {
        Assert.Equal(1, Ttf.MonthsBeforeContractMonth);
        Assert.Equal(2, Brent.MonthsBeforeContractMonth);
    }

    // FrontMonth.Find relies on this for every contract month (ILastTradingDayRule.MonthsBeforeContractMonth)
    [Fact]
    public void Every_contract_stops_trading_in_the_month_the_rule_names()
    {
        ILastTradingDayRule[] rules = [Ttf, Brent];
        BusinessCalendar[] calendars = [Calendars.UkBusinessDays, Calendars.ClosedAfterChristmasEve];

        foreach (ILastTradingDayRule rule in rules)
        {
            foreach (BusinessCalendar calendar in calendars)
            {
                // Every contract that stops trading in a month the calendar covers from its first day to its last
                int monthsBefore = rule.MonthsBeforeContractMonth;
                ContractMonth last = ContractMonth.FromDate(calendar.CoversThrough).AddMonths(monthsBefore);
                for (ContractMonth month = ContractMonth.FromDate(calendar.CoversFrom).AddMonths(monthsBefore);
                    month.FirstDay <= last.FirstDay;
                    month = month.AddMonths(1))
                {
                    DateOnly lastTradingDay = rule.GetLastTradingDay(month, calendar);

                    Assert.Equal(month.AddMonths(-monthsBefore), ContractMonth.FromDate(lastTradingDay));
                }
            }
        }
    }

    [Theory]
    [InlineData(0)]
    [InlineData(BusinessDaysBeforeDeliveryRule.MaxBusinessDays + 1)]
    public void A_ttf_kind_rule_counts_1_to_10_business_days(int businessDays)
    {
        Assert.Throws<ArgumentOutOfRangeException>(() => new BusinessDaysBeforeDeliveryRule(businessDays));
    }
}
