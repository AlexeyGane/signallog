using System.Globalization;

namespace SignalLog.Domain;

/// <summary>
/// A business day calendar (ADR 0025): the days on which a venue or a market counts business days. A date between
/// <see cref="CoversFrom"/> and <see cref="CoversThrough"/> is a business day unless it falls on one of the
/// non-business weekdays or is in the list of non-business dates; a date outside that range is unknown, and asking for
/// it is an error, so a missing year never turns into a year of weekdays only.
/// </summary>
/// <seealso href="https://alexeygane.github.io/signallog/adr/0025-reference-data-and-market-calendars/"/>
public sealed class BusinessCalendar
{
    private readonly HashSet<DayOfWeek> _nonBusinessWeekdays;
    private readonly HashSet<DateOnly> _nonBusinessDates;

    /// <summary>Creates a calendar.</summary>
    /// <param name="id">The ID that the products name, for example <c>uk-business-days</c>.</param>
    /// <param name="timeZoneId">The IANA zone in which the dates are local dates, for example Europe/London.</param>
    /// <param name="nonBusinessWeekdays">The days of the week that are never business days.</param>
    /// <param name="coversFrom">The first date for which the list of non-business dates is complete.</param>
    /// <param name="coversThrough">The last date for which the list of non-business dates is complete.</param>
    /// <param name="nonBusinessDates">The other non-business dates: holidays and closures.</param>
    public BusinessCalendar(
        string id,
        string timeZoneId,
        IEnumerable<DayOfWeek> nonBusinessWeekdays,
        DateOnly coversFrom,
        DateOnly coversThrough,
        IEnumerable<DateOnly> nonBusinessDates)
    {
        ArgumentException.ThrowIfNullOrWhiteSpace(id);
        ArgumentException.ThrowIfNullOrWhiteSpace(timeZoneId);
        ArgumentNullException.ThrowIfNull(nonBusinessWeekdays);
        ArgumentNullException.ThrowIfNull(nonBusinessDates);
        ArgumentOutOfRangeException.ThrowIfGreaterThan(coversFrom, coversThrough);

        Id = id;
        // An IANA ID works on Linux and, through ICU, on Windows
        TimeZone = TimeZoneInfo.FindSystemTimeZoneById(timeZoneId);
        CoversFrom = coversFrom;
        CoversThrough = coversThrough;
        _nonBusinessWeekdays = [.. nonBusinessWeekdays];
        _nonBusinessDates = [.. nonBusinessDates];
    }

    /// <summary>The ID that the products name.</summary>
    public string Id { get; }

    /// <summary>The zone in which the dates of the calendar are local dates (ADR 0017).</summary>
    public TimeZoneInfo TimeZone { get; }

    /// <summary>The first date that the calendar knows.</summary>
    public DateOnly CoversFrom { get; }

    /// <summary>The last date that the calendar knows.</summary>
    public DateOnly CoversThrough { get; }

    /// <summary>The local date of <paramref name="instant"/> in <see cref="TimeZone"/>.</summary>
    public DateOnly GetLocalDate(DateTimeOffset instant)
    {
        return DateOnly.FromDateTime(TimeZoneInfo.ConvertTime(instant, TimeZone).DateTime);
    }

    /// <summary>True when <paramref name="date"/> is a business day.</summary>
    /// <exception cref="ArgumentOutOfRangeException">The date is outside the dates the calendar covers.</exception>
    public bool IsBusinessDay(DateOnly date)
    {
        if (date < CoversFrom || date > CoversThrough)
        {
            // yyyy-MM-dd: the date as the calendar file writes it, ISO 8601 with four-digit year
            string message = string.Create(
                CultureInfo.InvariantCulture,
                $"The calendar {Id} covers {CoversFrom:yyyy-MM-dd} to {CoversThrough:yyyy-MM-dd} only.");
            throw new ArgumentOutOfRangeException(nameof(date), date, message);
        }

        return !_nonBusinessWeekdays.Contains(date.DayOfWeek) && !_nonBusinessDates.Contains(date);
    }

    /// <summary>The last business day before <paramref name="date"/>; the date itself is not counted.</summary>
    /// <exception cref="ArgumentOutOfRangeException">
    /// The search reaches a date that the calendar does not cover.
    /// </exception>
    public DateOnly GetPreviousBusinessDay(DateOnly date)
    {
        // Ends at the first business day, or at the start of the coverage, where IsBusinessDay throws
        DateOnly day = date.AddDays(-1);
        while (!IsBusinessDay(day))
        {
            day = day.AddDays(-1);
        }

        return day;
    }
}
