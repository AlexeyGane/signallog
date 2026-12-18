namespace SignalLog.Domain.Tests;

// Calendars built in the tests, so a test shows the days it depends on
internal static class Calendars
{
    public const string UkBusinessDaysId = "uk-business-days";

    public const string London = "Europe/London";

    private static readonly DayOfWeek[] Weekend = [DayOfWeek.Saturday, DayOfWeek.Sunday];

    // The bank holidays of England and Wales in 2026 and 2027, as contracts/reference/business-calendars holds them
    private static readonly DateOnly[] UkBankHolidays =
    [
        new(2026, 1, 1), new(2026, 4, 3), new(2026, 4, 6), new(2026, 5, 4), new(2026, 5, 25), new(2026, 8, 31),
        new(2026, 12, 25), new(2026, 12, 28), new(2027, 1, 1), new(2027, 3, 26), new(2027, 3, 29), new(2027, 5, 3),
        new(2027, 5, 31), new(2027, 8, 30), new(2027, 12, 27), new(2027, 12, 28),
    ];

    public static BusinessCalendar UkBusinessDays { get; } =
        new(UkBusinessDaysId, London, Weekend, new DateOnly(2026, 1, 1), new DateOnly(2027, 12, 31), UkBankHolidays);

    // Every day from 25 to 31 December 2026 closed: the last business day of December is then the eve of Christmas
    public static BusinessCalendar ClosedAfterChristmasEve { get; } = new(
        "closed-after-christmas-eve",
        London,
        Weekend,
        new DateOnly(2026, 12, 1),
        new DateOnly(2027, 1, 31),
        [.. Enumerable.Range(25, 7).Select(static day => new DateOnly(2026, 12, day)), new DateOnly(2027, 1, 1)]);
}
