using System.Diagnostics.Metrics;

using Microsoft.Extensions.Options;

namespace SignalLog.Ingestion.Core;

/// <summary>
/// The metrics of the ingestion (ADR 0007). In Azure they replace the log records of each tick, whose volume grew with
/// the rate of ticks.
/// </summary>
public sealed class IngestionMetrics
{
    /// <summary>Name of the meter.</summary>
    public const string MeterName = "SignalLog.Ingestion";

    /// <summary>Ticks that the ingestion handled, by <see cref="OutcomeTag"/>.</summary>
    public const string TicksName = "signallog.ingestion.ticks";

    /// <summary>
    /// Messages that the ingestion handled, by <see cref="SettlementTag"/>. Ticks divided by messages is how well ticks
    /// are packed (ADR 0026).
    /// </summary>
    public const string MessagesName = "signallog.ingestion.messages";

    /// <summary>Age of a tick when it is stored for the first time: now minus its event time (NFR-PERF-02).</summary>
    public const string TickAgeName = "signallog.tick.age_seconds";

    /// <summary>Tag with the outcome, one of the names of <see cref="PersistOutcome"/>.</summary>
    public const string OutcomeTag = "outcome";

    /// <summary>Tag with how the message was settled, one of the names of <see cref="MessageSettlement"/>.</summary>
    public const string SettlementTag = "settlement";

    /// <summary>
    /// Tag with the target that the age met: <see cref="WithinWarmTarget"/>, <see cref="WithinColdStartTarget"/> or
    /// <see cref="OverTargets"/>. Azure Monitor keeps the count, sum, minimum and maximum of a histogram but not its
    /// buckets, so a percentile cannot be read from it; the share of ticks per tag value can. The values name the
    /// target and not its seconds, because the seconds are a setting.
    /// </summary>
    public const string TargetTag = "target";

    /// <summary>The age is at most <see cref="TickAgeOptions.WarmTarget"/>.</summary>
    public const string WithinWarmTarget = "warm";

    /// <summary>
    /// The age is over <see cref="TickAgeOptions.WarmTarget"/> and at most
    /// <see cref="TickAgeOptions.ColdStartTarget"/>.
    /// </summary>
    public const string WithinColdStartTarget = "cold-start";

    /// <summary>The age is over <see cref="TickAgeOptions.ColdStartTarget"/>.</summary>
    public const string OverTargets = "over";

    private readonly Counter<long> _ticks;
    private readonly Counter<long> _messages;
    private readonly Histogram<double> _tickAge;
    private readonly TimeSpan _warmTarget;
    private readonly TimeSpan _coldStartTarget;

    /// <summary>Creates the instruments with the meter factory of the host and the settings of the age.</summary>
    public IngestionMetrics(IMeterFactory meterFactory, IOptions<TickAgeOptions> ageOptions)
    {
        ArgumentNullException.ThrowIfNull(meterFactory);
        ArgumentNullException.ThrowIfNull(ageOptions);

        TickAgeOptions age = ageOptions.Value;
        _warmTarget = age.WarmTarget;
        _coldStartTarget = age.ColdStartTarget;

        Meter meter = meterFactory.Create(MeterName);
        _ticks = meter.CreateCounter<long>(TicksName, "{tick}", "Ticks stored, already stored or dead-lettered.");
        _messages = meter.CreateCounter<long>(MessagesName, "{message}", "Messages completed, dead-lettered or left.");

        // The default bounds of .NET are made for milliseconds: the first one would be 5 seconds here
        _tickAge = meter.CreateHistogram(
            TickAgeName,
            "s",
            "Age of a tick when it is stored.",
            tags: null,
            new InstrumentAdvice<double> { HistogramBucketBoundaries = age.GetHistogramBounds() });
    }

    /// <summary>Counts a handled message and its ticks.</summary>
    public void Record(MessageResult result)
    {
        ArgumentNullException.ThrowIfNull(result);

        _messages.Add(1, new KeyValuePair<string, object?>(SettlementTag, result.Settlement.ToString()));
        foreach (IGrouping<PersistOutcome, TickOutcome> group in result.Ticks.GroupBy(static tick => tick.Outcome))
        {
            RecordTicks(group.Key, group.Count());
        }

        if (result.InvalidTicks > 0)
        {
            RecordTicks(PersistOutcome.Invalid, result.InvalidTicks);
        }
    }

    /// <summary>Records the age of a tick that was stored now.</summary>
    public void RecordAge(TimeSpan age)
    {
        _tickAge.Record(age.TotalSeconds, new KeyValuePair<string, object?>(TargetTag, SelectTarget(age)));
    }

    private void RecordTicks(PersistOutcome outcome, int count)
    {
        _ticks.Add(count, new KeyValuePair<string, object?>(OutcomeTag, outcome.ToString()));
    }

    private string SelectTarget(TimeSpan age)
    {
        if (age <= _warmTarget)
        {
            return WithinWarmTarget;
        }

        return age <= _coldStartTarget ? WithinColdStartTarget : OverTargets;
    }
}
