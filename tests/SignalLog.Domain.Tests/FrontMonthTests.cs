namespace SignalLog.Domain.Tests;

public sealed class FrontMonthTests
{
    private static readonly BusinessDaysBeforeDeliveryRule Ttf = new(2);
    private static readonly LastBusinessDayBeforeContractMonthRule Brent = new(2);

    // ADR 0014, section 4: on 2 November 2026 the front months are TTF December and Brent January
    [Fact]
    public void On_2_november_2026_the_front_months_are_ttf_december_and_brent_january()
    {
        DateOnly date = new(2026, 11, 2);

        Assert.Equal(new ContractMonth(2026, 12), FrontMonth.Find(Ttf, Calendars.UkBusinessDays, date));
        Assert.Equal(new ContractMonth(2027, 1), FrontMonth.Find(Brent, Calendars.UkBusinessDays, date));
    }

    // ADR 0025, confirmation: both products roll after 30 December 2026
    [Fact]
    public void On_the_last_trading_day_the_contract_is_still_the_front_month()
    {
        DateOnly date = new(2026, 12, 30);

        Assert.Equal(new ContractMonth(2027, 1), FrontMonth.Find(Ttf, Calendars.UkBusinessDays, date));
        Assert.Equal(new ContractMonth(2027, 2), FrontMonth.Find(Brent, Calendars.UkBusinessDays, date));
    }

    [Fact]
    public void The_day_after_the_last_trading_day_the_next_contract_is_the_front_month()
    {
        DateOnly date = new(2026, 12, 31);

        Assert.Equal(new ContractMonth(2027, 2), FrontMonth.Find(Ttf, Calendars.UkBusinessDays, date));
        Assert.Equal(new ContractMonth(2027, 3), FrontMonth.Find(Brent, Calendars.UkBusinessDays, date));
    }

    [Fact]
    public void A_holiday_has_a_front_month_too()
    {
        Assert.Equal(
            new ContractMonth(2027, 1),
            FrontMonth.Find(Ttf, Calendars.UkBusinessDays, new DateOnly(2026, 12, 25)));
    }

    [Fact]
    public void A_date_the_calendar_does_not_cover_fails()
    {
        Assert.Throws<ArgumentOutOfRangeException>(
            static () => FrontMonth.Find(Ttf, Calendars.UkBusinessDays, new DateOnly(2027, 12, 31)));
    }
}
