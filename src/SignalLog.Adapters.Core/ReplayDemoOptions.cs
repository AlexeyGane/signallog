using SignalLog.Contracts;

namespace SignalLog.Adapters.Core;

/// <summary>
/// The ticks of the live demo (ADR 0024, ADR 0026), bound to the section <c>Demo</c> of the app settings. The page of
/// each number says where the value comes from.
/// </summary>
/// <seealso href="https://alexeygane.github.io/signallog/adr/0024-public-demo-and-cost-guard/#demo-numbers"/>
public sealed class ReplayDemoOptions
{
    /// <summary>
    /// The highest rate that the setting may ask for, in ticks per second for all instruments together: 80, the mean of
    /// the peak mode, which the database stores with room for the page (ADR 0026). Production stays at
    /// <see cref="DefaultTicksPerSecond"/>, which the template sets.
    /// </summary>
    /// <seealso href="https://alexeygane.github.io/signallog/adr/0026-market-activity-model-and-load-targets/#ingestion-limits"/>
    public const int MaxTicksPerSecond = 80;

    /// <summary>
    /// The default of <see cref="TicksPerSecond"/>, in ticks per second: 5, the decision of the owner.
    /// </summary>
    /// <seealso href="https://alexeygane.github.io/signallog/adr/0024-public-demo-and-cost-guard/#demo-numbers"/>
    public const int DefaultTicksPerSecond = 5;

    /// <summary>
    /// The default of <see cref="MaxInFlight"/>, in envelopes: 4, so the rate holds while an answer takes up to 1
    /// second (4 envelopes, one every 250 ms), whatever the rate of ticks. An assumption: the answers of the gateway
    /// are not measured yet.
    /// </summary>
    /// <seealso href="https://alexeygane.github.io/signallog/adr/0024-public-demo-and-cost-guard/#demo-numbers"/>
    public const int DefaultMaxInFlight = 4;

    /// <summary>
    /// The default of <see cref="MaxLateness"/>: 2 seconds, the age that a tick may have when it is stored while the
    /// apps are warm, the p95 of NFR-PERF-02.
    /// </summary>
    /// <seealso href="https://alexeygane.github.io/signallog/adr/0024-public-demo-and-cost-guard/#demo-numbers"/>
    public static readonly TimeSpan DefaultMaxLateness = TimeSpan.FromSeconds(2);

    /// <summary>
    /// The default of <see cref="EnvelopeInterval"/>: 250 ms, which stays within the free calls of API Management and
    /// adds a quarter of a second to the age of a price (ADR 0026).
    /// </summary>
    /// <seealso href="https://alexeygane.github.io/signallog/adr/0026-market-activity-model-and-load-targets/#packing"/>
    public static readonly TimeSpan DefaultEnvelopeInterval = TimeSpan.FromMilliseconds(250);

    /// <summary>
    /// The default of <see cref="EnvelopeMaxTicks"/>: 100, about 55 KB of the 64 KiB that the gateway lets through
    /// (ADR 0026). The template gives the gateway the same number.
    /// </summary>
    /// <seealso href="https://alexeygane.github.io/signallog/adr/0026-market-activity-model-and-load-targets/#packing"/>
    public const int DefaultEnvelopeMaxTicks = 100;

    /// <summary>Ticks per second for all instruments together, from 1 to <see cref="MaxTicksPerSecond"/>.</summary>
    public int TicksPerSecond { get; set; } = DefaultTicksPerSecond;

    /// <summary>How many envelopes may wait for the answer of the ingress at once, 1 or more.</summary>
    public int MaxInFlight { get; set; } = DefaultMaxInFlight;

    /// <summary>
    /// How late a tick may be sent: long enough for a message that comes a little after the start of its slot. An older
    /// tick is left out, so after a pause the demo goes on with the current price instead of a burst of old ones.
    /// </summary>
    public TimeSpan MaxLateness { get; set; } = DefaultMaxLateness;

    /// <summary>
    /// How long one run lasts; the API has the same setting, so both name the same slots
    /// (<see cref="ReplayDemoSlots"/>).
    /// </summary>
    public TimeSpan SlotLength { get; set; } = ReplayDemoSlots.DefaultSlotLength;

    /// <summary>
    /// How long the first tick of an envelope waits for others. Zero sends every tick on its own, to compare the cost.
    /// </summary>
    public TimeSpan EnvelopeInterval { get; set; } = DefaultEnvelopeInterval;

    /// <summary>The most ticks of one envelope, 1 or more; a full envelope is sent at once.</summary>
    public int EnvelopeMaxTicks { get; set; } = DefaultEnvelopeMaxTicks;

    /// <summary>
    /// True when <see cref="EnvelopeInterval"/> is zero or more and not above <see cref="MaxLateness"/>, so packing
    /// alone never makes a tick too old, and <see cref="EnvelopeMaxTicks"/> is 1 or more.
    /// </summary>
    public bool HasValidEnvelope()
    {
        return EnvelopeInterval >= TimeSpan.Zero && EnvelopeInterval <= MaxLateness && EnvelopeMaxTicks >= 1;
    }

    /// <summary>True when <see cref="TicksPerSecond"/> is from 1 to <see cref="MaxTicksPerSecond"/>.</summary>
    public bool HasValidTicksPerSecond()
    {
        return TicksPerSecond is >= 1 and <= MaxTicksPerSecond;
    }

    /// <summary>True when <see cref="MaxInFlight"/> is 1 or more.</summary>
    public bool HasValidMaxInFlight()
    {
        return MaxInFlight >= 1;
    }

    /// <summary>True when <see cref="MaxLateness"/> is zero or more.</summary>
    public bool HasValidMaxLateness()
    {
        return MaxLateness >= TimeSpan.Zero;
    }

    /// <summary>True when <see cref="ReplayDemoSlots.IsValidSlotLength"/> accepts the slot.</summary>
    public bool HasValidSlotLength()
    {
        return ReplayDemoSlots.IsValidSlotLength(SlotLength);
    }
}
