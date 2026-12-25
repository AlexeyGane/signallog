namespace SignalLog.Adapters.Core;

/// <summary>How many ticks the live demo sends (ADR 0024, ADR 0026).</summary>
public sealed class ReplayDemoOptions
{
    /// <summary>
    /// The highest rate that the setting may ask for, in ticks per second for all instruments together: 10 until ticks
    /// travel packed, because above it the calls, the executions and the logs no longer fit the budget (ADR 0026).
    /// </summary>
    public const int MaxTicksPerSecond = 10;

    /// <summary>The default of <see cref="TicksPerSecond"/>.</summary>
    public const int DefaultTicksPerSecond = 5;

    /// <summary>Ticks per second for all instruments together, from 1 to <see cref="MaxTicksPerSecond"/>.</summary>
    public int TicksPerSecond { get; set; } = DefaultTicksPerSecond;

    /// <summary>
    /// The default of <see cref="MaxInFlight"/>: 4, so the rate holds while an answer takes up to 800 ms at 5 ticks per
    /// second, or 400 ms at 10.
    /// </summary>
    public const int DefaultMaxInFlight = 4;

    /// <summary>How many ticks may wait for the answer of the ingress at once, 1 or more.</summary>
    public int MaxInFlight { get; set; } = DefaultMaxInFlight;

    /// <summary>True when <see cref="MaxInFlight"/> is 1 or more.</summary>
    public bool HasValidMaxInFlight()
    {
        return MaxInFlight >= 1;
    }

    /// <summary>True when <see cref="TicksPerSecond"/> is from 1 to <see cref="MaxTicksPerSecond"/>.</summary>
    public bool HasValidTicksPerSecond()
    {
        return TicksPerSecond is >= 1 and <= MaxTicksPerSecond;
    }
}
