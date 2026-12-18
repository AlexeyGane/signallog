using System.Text.Json;

using SignalLog.Adapters.Core;
using SignalLog.Contracts;
using SignalLog.Domain;
using SignalLog.Store;

namespace SignalLog.Adapters.Tests;

// The store reads a calendar with the JSON options of the Cosmos DB client (ADR 0025): the reference file must map
// to the calendar the replay counts in
public sealed class BusinessCalendarDocumentTests
{
    [Fact]
    public void The_uk_calendar_maps_from_the_reference_file()
    {
        BusinessCalendar calendar = ReferenceCalendars.UkBusinessDays;

        Assert.Equal(ReplayOptions.UkBusinessDays, calendar.Id);
        Assert.Equal(new DateOnly(2026, 1, 1), calendar.CoversFrom);
        Assert.False(calendar.IsBusinessDay(new DateOnly(2026, 12, 26)));
        Assert.False(calendar.IsBusinessDay(new DateOnly(2026, 12, 28)));
        Assert.True(calendar.IsBusinessDay(new DateOnly(2026, 12, 29)));
    }

    [Fact]
    public void The_dates_of_the_calendar_are_london_dates()
    {
        BusinessCalendar calendar = ReferenceCalendars.UkBusinessDays;
        DateTimeOffset summerMidnight = new(2027, 7, 29, 23, 0, 0, TimeSpan.Zero);

        Assert.Equal(new DateOnly(2027, 7, 30), calendar.GetLocalDate(summerMidnight));
    }

    [Fact]
    public void A_weekday_that_is_not_an_english_day_name_is_refused()
    {
        BusinessCalendarDocument document =
            ReferenceCalendars.ReadDocument(ReplayOptions.UkBusinessDays) with { NonBusinessWeekdays = ["SATURDAY"] };

        Assert.Throws<FormatException>(document.ToCalendar);
    }

    [Fact]
    public void Fields_for_people_are_not_needed_to_read_a_calendar()
    {
        const string json = """
            {"id":"x","timeZone":"Europe/London","nonBusinessWeekdays":["Sunday"],
             "coversFrom":"2027-01-01","coversThrough":"2027-01-31","nonBusinessDays":[{"date":"2027-01-01"}],
             "_rid":"abc","_ts":1798761600}
            """;

        BusinessCalendar calendar =
            JsonSerializer.Deserialize<BusinessCalendarDocument>(json, ContractJson.Options)!.ToCalendar();

        Assert.False(calendar.IsBusinessDay(new DateOnly(2027, 1, 1)));
        Assert.True(calendar.IsBusinessDay(new DateOnly(2027, 1, 2)));
    }
}
