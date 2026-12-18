using System.Collections.Concurrent;

namespace SignalLog.Domain;

/// <summary>
/// Keeps each calendar of another source for a while (ADR 0025): calendars change a few times a year, so one read a
/// day is enough. A read that fails is not kept, and an expired calendar is not used when the new read fails: the
/// caller fails and the next call reads again.
/// </summary>
/// <remarks>
/// Two calls that find no calendar at the same moment both read it; the second read replaces the first. That costs
/// one extra point read, which is cheaper than a lock held over a network call.
/// </remarks>
public sealed class CachingBusinessCalendarSource : IBusinessCalendarSource
{
    private readonly ConcurrentDictionary<string, CachedCalendar> _calendars = new(StringComparer.Ordinal);
    private readonly IBusinessCalendarSource _source;
    private readonly TimeProvider _timeProvider;
    private readonly TimeSpan _cacheDuration;

    /// <summary>Creates the cache.</summary>
    /// <param name="source">Where the calendars are read when the cache has none or an expired one.</param>
    /// <param name="timeProvider">The clock that ages the calendars.</param>
    /// <param name="cacheDuration">How long a calendar is kept, a positive time span.</param>
    public CachingBusinessCalendarSource(
        IBusinessCalendarSource source,
        TimeProvider timeProvider,
        TimeSpan cacheDuration)
    {
        ArgumentNullException.ThrowIfNull(source);
        ArgumentNullException.ThrowIfNull(timeProvider);
        ArgumentOutOfRangeException.ThrowIfLessThanOrEqual(cacheDuration, TimeSpan.Zero);

        _source = source;
        _timeProvider = timeProvider;
        _cacheDuration = cacheDuration;
    }

    /// <inheritdoc/>
    public async Task<BusinessCalendar> GetAsync(string calendarId, CancellationToken cancellationToken)
    {
        ArgumentException.ThrowIfNullOrWhiteSpace(calendarId);

        DateTimeOffset now = _timeProvider.GetUtcNow();
        if (_calendars.TryGetValue(calendarId, out CachedCalendar? cached) && now < cached.ExpiresAt)
        {
            return cached.Calendar;
        }

        BusinessCalendar calendar = await _source.GetAsync(calendarId, cancellationToken).ConfigureAwait(false);
        _calendars[calendarId] = new CachedCalendar(calendar, now + _cacheDuration);

        return calendar;
    }

    private sealed record CachedCalendar(BusinessCalendar Calendar, DateTimeOffset ExpiresAt);
}
