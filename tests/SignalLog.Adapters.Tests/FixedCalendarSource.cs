using SignalLog.Domain;

namespace SignalLog.Adapters.Tests;

// The calendars of a test by ID; an unknown ID fails as the store does when the reference data is not loaded
internal sealed class FixedCalendarSource(params BusinessCalendar[] calendars) : IBusinessCalendarSource
{
    private readonly Dictionary<string, BusinessCalendar> _calendars =
        calendars.ToDictionary(static calendar => calendar.Id, StringComparer.Ordinal);

    public static FixedCalendarSource Uk { get; } = new(ReferenceCalendars.UkBusinessDays);

    public Task<BusinessCalendar> GetAsync(string calendarId, CancellationToken cancellationToken)
    {
        return _calendars.TryGetValue(calendarId, out BusinessCalendar? calendar)
            ? Task.FromResult(calendar)
            : throw new InvalidOperationException($"The calendar {calendarId} is not in the store.");
    }
}
