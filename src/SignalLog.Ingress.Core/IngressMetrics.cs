using System.Diagnostics.Metrics;

namespace SignalLog.Ingress.Core;

/// <summary>
/// The metrics of the ingress (ADR 0007). In Azure they replace the log records of each tick, whose volume grew with
/// the rate of ticks.
/// </summary>
public sealed class IngressMetrics
{
    /// <summary>Name of the meter.</summary>
    public const string MeterName = "SignalLog.Ingress";

    /// <summary>Requests that the ingress answered, by <see cref="OutcomeTag"/>.</summary>
    public const string TicksName = "signallog.ingress.ticks";

    /// <summary>Tag with the outcome, one of the names of <see cref="IngressOutcome"/>.</summary>
    public const string OutcomeTag = "outcome";

    private readonly Counter<long> _ticks;

    /// <summary>Creates the instruments with the meter factory of the host.</summary>
    public IngressMetrics(IMeterFactory meterFactory)
    {
        ArgumentNullException.ThrowIfNull(meterFactory);

        Meter meter = meterFactory.Create(MeterName);
        _ticks = meter.CreateCounter<long>(TicksName, "{tick}", "Ticks that the ingress accepted or refused.");
    }

    /// <summary>Counts one answered request.</summary>
    public void Record(IngressOutcome outcome)
    {
        _ticks.Add(1, new KeyValuePair<string, object?>(OutcomeTag, outcome.ToString()));
    }
}
