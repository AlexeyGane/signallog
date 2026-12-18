namespace SignalLog.Domain.Tests;

public sealed class BusinessCalendarTests
{
    private static readonly BusinessCalendar Uk = Calendars.UkBusinessDays;

    [Theory]
    [InlineData("2026-12-24", true)]
    [InlineData("2026-12-25", false)]
    [InlineData("2026-12-26", false)]
    [InlineData("2026-12-28", false)]
    [InlineData("2026-12-29", true)]
    [InlineData("2027-01-01", false)]
    public void A_date_is_a_business_day_unless_a_weekend_or_listed(string date, bool expected)
    {
        Assert.Equal(expected, Uk.IsBusinessDay(DateOnly.Parse(date, null)));
    }

    [Fact]
    public void A_date_outside_the_coverage_is_unknown_not_a_business_day()
    {
        ArgumentOutOfRangeException exception =
            Assert.Throws<ArgumentOutOfRangeException>(static () => Uk.IsBusinessDay(new DateOnly(2028, 1, 3)));

        Assert.Contains(
            "uk-business-days covers 2026-01-01 to 2027-12-31 only",
            exception.Message,
            StringComparison.Ordinal);
    }

    [Fact]
    public void The_previous_business_day_skips_the_holidays_and_the_weekend()
    {
        Assert.Equal(new DateOnly(2026, 12, 24), Uk.GetPreviousBusinessDay(new DateOnly(2026, 12, 29)));
    }

    [Fact]
    public void The_previous_business_day_does_not_count_the_date_itself()
    {
        Assert.Equal(new DateOnly(2026, 12, 29), Uk.GetPreviousBusinessDay(new DateOnly(2026, 12, 30)));
    }

    [Fact]
    public void The_search_fails_at_the_start_of_the_coverage()
    {
        Assert.Throws<ArgumentOutOfRangeException>(static () => Uk.GetPreviousBusinessDay(new DateOnly(2026, 1, 2)));
    }

    [Theory]
    [InlineData("2026-12-30T23:59:59Z", "2026-12-30")]
    [InlineData("2027-07-29T22:59:59Z", "2027-07-29")]
    [InlineData("2027-07-29T23:00:00Z", "2027-07-30")]
    public void The_local_date_is_the_date_in_London_in_winter_and_in_summer(string instant, string expected)
    {
        DateOnly date = Uk.GetLocalDate(DateTimeOffset.Parse(instant, null));

        Assert.Equal(DateOnly.Parse(expected, null), date);
    }
}
