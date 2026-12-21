using System.Globalization;

namespace SignalLog.Contracts.Tests;

// The slots of the live demo (ADR 0024): every moment of a slot names the same next slot and message ID, so the API and
// the adapter schedule one message per slot and duplicate detection of the queue drops the rest.
public sealed class ReplayDemoSlotsTests
{
    [Theory]
    [InlineData("2026-12-19T12:00:00.000Z", "2026-12-19T12:00:10.000Z", "replay-demo-1797681610")]
    [InlineData("2026-12-19T12:00:09.999Z", "2026-12-19T12:00:10.000Z", "replay-demo-1797681610")]
    [InlineData("2026-12-19T12:00:59.000Z", "2026-12-19T12:01:00.000Z", "replay-demo-1797681660")]
    public void Every_moment_of_a_slot_names_the_same_next_slot(string now, string next, string messageId)
    {
        DateTimeOffset slot = ReplayDemoSlots.NextSlot(Parse(now));

        Assert.Equal(Parse(next), slot);
        Assert.Equal(TimeSpan.Zero, slot.Offset);
        Assert.Equal(messageId, ReplayDemoSlots.MessageId(slot));
    }

    [Fact]
    public void A_moment_with_an_offset_gets_the_same_slot_in_utc()
    {
        DateTimeOffset istanbul = new(2026, 12, 19, 15, 0, 4, TimeSpan.FromHours(3));

        Assert.Equal(new DateTimeOffset(2026, 12, 19, 12, 0, 10, TimeSpan.Zero), ReplayDemoSlots.NextSlot(istanbul));
    }

    [Fact]
    public void A_slot_is_the_schedule_of_the_replay_adapter()
    {
        Assert.Equal(TimeSpan.FromSeconds(10), ReplayDemoSlots.SlotLength);
        Assert.Equal("replay-demo", ServiceBusEntities.ReplayDemoQueue);
    }

    private static DateTimeOffset Parse(string text)
    {
        return DateTimeOffset.Parse(text, CultureInfo.InvariantCulture, DateTimeStyles.AdjustToUniversal);
    }
}
