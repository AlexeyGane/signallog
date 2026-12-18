using SignalLog.Domain;

namespace SignalLog.Store;

/// <summary>
/// The document of one calendar in the container <see cref="CosmosResources.BusinessCalendars"/>, as
/// <c>contracts/reference/schemas/business-calendar.json</c> describes it (ADR 0025). Only the fields that decide
/// whether a date is a business day are read; the names and sources of the days are for people.
/// </summary>
public sealed record BusinessCalendarDocument
{
    /// <summary>The calendar ID, also the document id and the partition key.</summary>
    public required string Id { get; init; }

    /// <summary>The IANA zone in which the dates are local dates.</summary>
    public required string TimeZone { get; init; }

    /// <summary>
    /// The days of the week that are never business days, as English names (<c>Saturday</c>). Strings, not
    /// <see cref="DayOfWeek"/>: the contract options write enums in upper snake case, and the file does not.
    /// </summary>
    public required IReadOnlyList<string> NonBusinessWeekdays { get; init; }

    /// <summary>The first date for which the list of non-business days is complete.</summary>
    public required DateOnly CoversFrom { get; init; }

    /// <summary>The last date for which the list of non-business days is complete.</summary>
    public required DateOnly CoversThrough { get; init; }

    /// <summary>Every other non-business date in the covered range.</summary>
    public required IReadOnlyList<BusinessCalendarDay> NonBusinessDays { get; init; }

    /// <summary>The calendar that the document describes.</summary>
    /// <exception cref="FormatException">A weekday name is not an English day name.</exception>
    public BusinessCalendar ToCalendar()
    {
        return new BusinessCalendar(
            Id,
            TimeZone,
            NonBusinessWeekdays.Select(ParseWeekday),
            CoversFrom,
            CoversThrough,
            NonBusinessDays.Select(static day => day.Date));
    }

    // The schema allows the seven English names exactly as DayOfWeek spells them
    private static DayOfWeek ParseWeekday(string name)
    {
        return Enum.TryParse(name, ignoreCase: false, out DayOfWeek day) && Enum.IsDefined(day)
            ? day
            : throw new FormatException($"'{name}' is not a day of the week.");
    }
}
