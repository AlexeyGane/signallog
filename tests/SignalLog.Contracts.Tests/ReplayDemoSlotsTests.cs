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
        DateTimeOffset slot = ReplayDemoSlots.NextSlot(Parse(now), ReplayDemoSlots.DefaultSlotLength);

        Assert.Equal(Parse(next), slot);
        Assert.Equal(TimeSpan.Zero, slot.Offset);
        Assert.Equal(messageId, ReplayDemoSlots.MessageId(slot));
    }

    [Fact]
    public void A_moment_with_an_offset_gets_the_same_slot_in_utc()
    {
        DateTimeOffset istanbul = new(2026, 12, 19, 15, 0, 4, TimeSpan.FromHours(3));

        DateTimeOffset slot = ReplayDemoSlots.NextSlot(istanbul, ReplayDemoSlots.DefaultSlotLength);

        Assert.Equal(new DateTimeOffset(2026, 12, 19, 12, 0, 10, TimeSpan.Zero), slot);
    }

    [Fact]
    public void Slots_of_another_length_start_at_its_multiples()
    {
        DateTimeOffset slot = ReplayDemoSlots.NextSlot(Parse("2026-12-19T12:00:20.000Z"), TimeSpan.FromSeconds(15));

        Assert.Equal(Parse("2026-12-19T12:00:30.000Z"), slot);
    }

    [Fact]
    public void A_slot_is_whole_seconds_up_to_the_longest()
    {
        Assert.True(ReplayDemoSlots.IsValidSlotLength(ReplayDemoSlots.DefaultSlotLength));
        Assert.True(ReplayDemoSlots.IsValidSlotLength(ReplayDemoSlots.MaxSlotLength));
        Assert.False(ReplayDemoSlots.IsValidSlotLength(ReplayDemoSlots.MaxSlotLength + TimeSpan.FromSeconds(1)));
        Assert.False(ReplayDemoSlots.IsValidSlotLength(TimeSpan.FromSeconds(1.5)));
        Assert.False(ReplayDemoSlots.IsValidSlotLength(TimeSpan.Zero));
    }

    [Fact]
    public void The_queue_has_the_name_of_the_template()
    {
        Assert.Equal("replay-demo", ServiceBusEntities.ReplayDemoQueue);
    }

    private static DateTimeOffset Parse(string text)
    {
        return DateTimeOffset.Parse(text, CultureInfo.InvariantCulture, DateTimeStyles.AdjustToUniversal);
    }
}
