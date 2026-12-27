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

    /// <summary>Ticks of the requests that the ingress answered, by <see cref="OutcomeTag"/>.</summary>
    public const string TicksName = "signallog.ingress.ticks";

    /// <summary>
    /// Tag with the outcome: one of the names of <see cref="IngressOutcome"/>, or <see cref="Rejected"/>.
    /// </summary>
    public const string OutcomeTag = "outcome";

    /// <summary>
    /// Outcome of a bad tick in an accepted envelope, which goes to the dead-letter queue (ADR 0009).
    /// </summary>
    public const string Rejected = "Rejected";

    private readonly Counter<long> _ticks;

    /// <summary>Creates the instruments with the meter factory of the host.</summary>
    public IngressMetrics(IMeterFactory meterFactory)
    {
        ArgumentNullException.ThrowIfNull(meterFactory);

        Meter meter = meterFactory.Create(MeterName);
        _ticks = meter.CreateCounter<long>(TicksName, "{tick}", "Ticks that the ingress accepted or refused.");
    }

    /// <summary>
    /// Counts the ticks of one answered request. A refused request counts as one, because nobody knows how many ticks
    /// it holds.
    /// </summary>
    public void Record(IngressResult result)
    {
        ArgumentNullException.ThrowIfNull(result);

        if (result.Outcome != IngressOutcome.Accepted)
        {
            Record(result.Outcome.ToString(), 1);

            return;
        }

        Record(nameof(IngressOutcome.Accepted), result.AcceptedTicks);
        Record(Rejected, result.RejectedTicks);
    }

    private void Record(string outcome, int count)
    {
        if (count > 0)
        {
            _ticks.Add(count, new KeyValuePair<string, object?>(OutcomeTag, outcome));
        }
    }
}
