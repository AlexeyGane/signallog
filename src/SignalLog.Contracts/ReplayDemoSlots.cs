using System.Globalization;

namespace SignalLog.Contracts;

/// <summary>
/// The messages of <see cref="ServiceBusEntities.ReplayDemoQueue"/> that run the replay adapter while the live demo
/// runs (ADR 0024): one message per slot, scheduled for the start of its slot. The message
/// ID names the slot, so duplicate detection of the queue keeps one message per slot, however many senders schedule it:
/// the API on every start and heartbeat, and the adapter after every run.
/// </summary>
public static class ReplayDemoSlots
{
    /// <summary>
    /// The default length of a slot, 10 seconds: the app setting <c>Demo__SlotLength</c> of the API and of the adapters,
    /// the same value in both. One run of the replay adapter lasts for one slot. A shorter slot needs more messages and
    /// reads of the lease; after a longer one the kill switch can take longer to stop the demo.
    /// </summary>
    /// <seealso href="https://alexeygane.github.io/signallog/adr/0024-public-demo-and-cost-guard/#demo-numbers"/>
    public static readonly TimeSpan DefaultSlotLength = TimeSpan.FromSeconds(10);

    /// <summary>
    /// The longest slot, 1 minute: the lock of a message on the queue (<c>lockDuration</c> in messaging.bicep), so a
    /// run ends about when the lock would have to be renewed [ms-functions-service-bus-trigger].
    /// </summary>
    /// <seealso href="https://alexeygane.github.io/signallog/adr/0024-public-demo-and-cost-guard/#demo-numbers"/>
    /// <seealso href="https://learn.microsoft.com/azure/azure-functions/functions-bindings-service-bus-trigger">[ms-functions-service-bus-trigger]</seealso>
    public static readonly TimeSpan MaxSlotLength = TimeSpan.FromMinutes(1);

    private const string MessageIdPrefix = "replay-demo-";

    /// <summary>
    /// True for whole seconds from 1 second to <see cref="MaxSlotLength"/>; the message ID holds whole seconds.
    /// </summary>
    public static bool IsValidSlotLength(TimeSpan slotLength)
    {
        return slotLength > TimeSpan.Zero
            && slotLength <= MaxSlotLength
            && slotLength.Ticks % TimeSpan.TicksPerSecond == 0;
    }

    /// <summary>
    /// The start of the first slot of <paramref name="slotLength"/> after <paramref name="now"/>, in UTC.
    /// </summary>
    public static DateTimeOffset NextSlot(DateTimeOffset now, TimeSpan slotLength)
    {
        ArgumentOutOfRangeException.ThrowIfLessThanOrEqual(slotLength, TimeSpan.Zero);

        long slotTicks = slotLength.Ticks;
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
