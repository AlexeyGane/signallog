using System.Globalization;

namespace SignalLog.Contracts;

/// <summary>
/// The messages of <see cref="ServiceBusEntities.ReplayDemoQueue"/> that run the replay adapter while the live demo
/// runs (ADR 0024): one message per slot of <see cref="SlotLength"/>, scheduled for the start of its slot. The message
/// ID names the slot, so duplicate detection of the queue keeps one message per slot, however many senders schedule it:
/// the API on every start and heartbeat, and the adapter after every run.
/// </summary>
public static class ReplayDemoSlots
{
    /// <summary>
    /// One run of the replay adapter per slot: 10 seconds. The run lasts for the whole slot and sends each of its ticks
    /// at the time of its event.
    /// </summary>
    public static readonly TimeSpan SlotLength = TimeSpan.FromSeconds(10);

    private const string MessageIdPrefix = "replay-demo-";

    /// <summary>The start of the first slot after <paramref name="now"/>, in UTC.</summary>
    public static DateTimeOffset NextSlot(DateTimeOffset now)
    {
        long slotTicks = SlotLength.Ticks;
        long utcTicks = now.UtcTicks;

        // Integer division rounds down to the start of the current slot; one slot more is the next one
        long next = ((utcTicks / slotTicks) + 1) * slotTicks;
        return new DateTimeOffset(next, TimeSpan.Zero);
    }

    /// <summary>
    /// The message ID of the slot that starts at <paramref name="slotStart"/>: the prefix and the Unix time in seconds.
    /// </summary>
    public static string MessageId(DateTimeOffset slotStart)
    {
        return MessageIdPrefix + slotStart.ToUnixTimeSeconds().ToString(CultureInfo.InvariantCulture);
    }
}
