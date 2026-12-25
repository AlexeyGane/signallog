using System.Diagnostics.Metrics;

namespace SignalLog.Ingestion.Core;

/// <summary>
/// The metrics of the ingestion (ADR 0007). In Azure they replace the log records of each tick, whose volume grew with
/// the rate of ticks.
/// </summary>
public sealed class IngestionMetrics
{
    /// <summary>Name of the meter.</summary>
    public const string MeterName = "SignalLog.Ingestion";

    /// <summary>Messages that the ingestion handled, by <see cref="OutcomeTag"/>.</summary>
    public const string TicksName = "signallog.ingestion.ticks";

    /// <summary>Age of a tick when it is stored for the first time: now minus its event time (NFR-PERF-02).</summary>
    public const string TickAgeName = "signallog.tick.age_seconds";

    /// <summary>Tag with the outcome, one of the names of <see cref="PersistOutcome"/>.</summary>
    public const string OutcomeTag = "outcome";

    /// <summary>
    /// Tag with the target that the age met: <see cref="WithinTarget"/>, <see cref="WithinColdStartTarget"/> or
    /// <see cref="OverTarget"/>. Azure Monitor keeps the count, sum, minimum and maximum of a histogram but not its
    /// buckets, so a percentile cannot be read from it; the share of ticks per tag value can.
    /// </summary>
    public const string TargetTag = "target";

    /// <summary>The age is at most <see cref="Target"/>.</summary>
    public const string WithinTarget = "2s";

    /// <summary>The age is over <see cref="Target"/> and at most <see cref="ColdStartTarget"/>.</summary>
    public const string WithinColdStartTarget = "10s";

    /// <summary>The age is over <see cref="ColdStartTarget"/>.</summary>
    public const string OverTarget = "over";

    /// <summary>95 % of ticks are stored within this time while the apps are warm (NFR-PERF-02).</summary>
    public static readonly TimeSpan Target = TimeSpan.FromSeconds(2);

    /// <summary>99 % of ticks are stored within this time, cold starts included (NFR-PERF-02).</summary>
    public static readonly TimeSpan ColdStartTarget = TimeSpan.FromSeconds(10);

    /// <summary>
    /// Upper bounds of the buckets of the age, in seconds, with both targets among them. The default bounds start with
    /// 5, made for milliseconds, so the Aspire dashboard would show every age under 5 seconds as 5.
    /// </summary>
    private static readonly double[] AgeBounds =
        [0.05, 0.1, 0.25, 0.5, 1, Target.TotalSeconds, 5, ColdStartTarget.TotalSeconds, 30, 60];

    private readonly Counter<long> _ticks;
    private readonly Histogram<double> _tickAge;

    /// <summary>Creates the instruments with the meter factory of the host.</summary>
    public IngestionMetrics(IMeterFactory meterFactory)
    {
        ArgumentNullException.ThrowIfNull(meterFactory);

        Meter meter = meterFactory.Create(MeterName);
        _ticks = meter.CreateCounter<long>(TicksName, "{tick}", "Ticks stored, already stored or dead-lettered.");
        _tickAge = meter.CreateHistogram(
            TickAgeName,
            "s",
            "Age of a tick when it is stored.",
            tags: null,
            new InstrumentAdvice<double> { HistogramBucketBoundaries = AgeBounds });
    }

    /// <summary>Counts one handled message.</summary>
    public void Record(PersistOutcome outcome)
    {
        _ticks.Add(1, new KeyValuePair<string, object?>(OutcomeTag, outcome.ToString()));
    }

    /// <summary>Records the age of a tick that was stored now.</summary>
    public void RecordAge(TimeSpan age)
    {
        _tickAge.Record(age.TotalSeconds, new KeyValuePair<string, object?>(TargetTag, SelectTarget(age)));
    }

    private static string SelectTarget(TimeSpan age)
    {
        if (age <= Target)
        {
            return WithinTarget;
        }

        return age <= ColdStartTarget ? WithinColdStartTarget : OverTarget;
    }
}
