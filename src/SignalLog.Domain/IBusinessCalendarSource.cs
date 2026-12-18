namespace SignalLog.Domain;

/// <summary>Where the business day calendars come from: the reference data in the store (ADR 0025).</summary>
public interface IBusinessCalendarSource
{
    /// <summary>The calendar <paramref name="calendarId"/>.</summary>
    /// <exception cref="InvalidOperationException">There is no calendar with that ID.</exception>
    Task<BusinessCalendar> GetAsync(string calendarId, CancellationToken cancellationToken);
}
