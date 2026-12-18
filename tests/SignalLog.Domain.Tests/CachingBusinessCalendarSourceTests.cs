using Microsoft.Extensions.Time.Testing;

namespace SignalLog.Domain.Tests;

public sealed class CachingBusinessCalendarSourceTests
{
    private static readonly DateTimeOffset Now = new(2026, 12, 30, 9, 0, 0, TimeSpan.Zero);
    private static readonly TimeSpan OneDay = TimeSpan.FromDays(1);

    [Fact]
    public async Task A_calendar_is_read_once_a_day()
    {
        CountingSource source = new();
        FakeTimeProvider time = new(Now);
        CachingBusinessCalendarSource cache = new(source, time, OneDay);
        CancellationToken cancellationToken = TestContext.Current.CancellationToken;

        BusinessCalendar first = await cache.GetAsync(Calendars.UkBusinessDaysId, cancellationToken);
        time.Advance(OneDay - TimeSpan.FromSeconds(1));
        BusinessCalendar second = await cache.GetAsync(Calendars.UkBusinessDaysId, cancellationToken);

        Assert.Same(first, second);
        Assert.Equal(1, source.Reads);
    }

    [Fact]
    public async Task An_expired_calendar_is_read_again()
    {
        CountingSource source = new();
        FakeTimeProvider time = new(Now);
        CachingBusinessCalendarSource cache = new(source, time, OneDay);
        CancellationToken cancellationToken = TestContext.Current.CancellationToken;

        await cache.GetAsync(Calendars.UkBusinessDaysId, cancellationToken);
        time.Advance(OneDay);
        await cache.GetAsync(Calendars.UkBusinessDaysId, cancellationToken);

        Assert.Equal(2, source.Reads);
    }

    [Fact]
    public async Task A_failed_read_is_not_kept_and_the_next_call_reads_again()
    {
        CountingSource source = new() { FailNextRead = true };
        CachingBusinessCalendarSource cache = new(source, new FakeTimeProvider(Now), OneDay);
        CancellationToken cancellationToken = TestContext.Current.CancellationToken;

        await Assert.ThrowsAsync<InvalidOperationException>(
            () => cache.GetAsync(Calendars.UkBusinessDaysId, cancellationToken));
        BusinessCalendar calendar = await cache.GetAsync(Calendars.UkBusinessDaysId, cancellationToken);

        Assert.Equal(Calendars.UkBusinessDaysId, calendar.Id);
        Assert.Equal(2, source.Reads);
    }

    [Fact]
    public void A_cache_duration_of_zero_is_refused()
    {
        FakeTimeProvider time = new(Now);

        Assert.Throws<ArgumentOutOfRangeException>(
            () => new CachingBusinessCalendarSource(new CountingSource(), time, TimeSpan.Zero));
    }

    // Returns the UK calendar and counts the reads; fails the next read when asked to
    private sealed class CountingSource : IBusinessCalendarSource
    {
        public int Reads { get; private set; }

        public bool FailNextRead { get; set; }

        public Task<BusinessCalendar> GetAsync(string calendarId, CancellationToken cancellationToken)
        {
            Reads++;
            if (FailNextRead)
            {
                FailNextRead = false;
                throw new InvalidOperationException($"The calendar {calendarId} is not in the store.");
            }

            return Task.FromResult(Calendars.UkBusinessDays);
        }
    }
}
