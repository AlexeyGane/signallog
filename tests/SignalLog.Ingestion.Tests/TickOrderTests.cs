using SignalLog.Store;

namespace SignalLog.Ingestion.Tests;

// ADR 0008: the order key compares as an ordinal string exactly like the time and then the event id
public sealed class TickOrderTests
{
    private const string SmallerId = "019ad3f4-5b2e-7c41-9a8e-3f2b1c0d4e5f";
    private const string LargerId = "019ad3f4-5b2e-7c41-9a8e-3f2b1c0d4e60";

    [Fact]
    public void The_key_writes_the_utc_time_with_seven_fractional_digits_and_the_id()
    {
        DateTimeOffset pricedAt = new(2026, 12, 3, 12, 15, 2, 123, TimeSpan.FromHours(3));

        string key = TickOrder.CreateKey(pricedAt, SmallerId);

        Assert.Equal($"2026-12-03T09:15:02.1230000Z|{SmallerId}", key);
    }

    // The trap of timestamps as JSON writes them: "...:02Z" sorts after "...:02.123Z" as text
    [Fact]
    public void A_later_time_has_a_larger_key_whatever_its_fraction()
    {
        DateTimeOffset wholeSecond = new(2026, 12, 3, 9, 15, 2, TimeSpan.Zero);

        string earlier = TickOrder.CreateKey(wholeSecond, LargerId);
        string later = TickOrder.CreateKey(wholeSecond.AddMilliseconds(123), SmallerId);

        Assert.True(string.CompareOrdinal(later, earlier) > 0);
    }

    [Fact]
    public void For_the_same_time_the_larger_event_id_has_the_larger_key()
    {
        DateTimeOffset pricedAt = new(2026, 12, 3, 9, 15, 2, TimeSpan.Zero);

        string smaller = TickOrder.CreateKey(pricedAt, SmallerId);
        string larger = TickOrder.CreateKey(pricedAt, LargerId);

        Assert.True(string.CompareOrdinal(larger, smaller) > 0);
    }
}
