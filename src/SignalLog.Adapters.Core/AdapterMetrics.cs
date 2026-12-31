using System.Diagnostics.Metrics;

namespace SignalLog.Adapters.Core;

/// <summary>
/// The metrics of the adapters (ADR 0007). In Azure they replace the log record of each run, whose volume grew with the
/// rate of ticks.
/// </summary>
public sealed class AdapterMetrics
{
    /// <summary>Name of the meter.</summary>
    public const string MeterName = "SignalLog.Adapters";

    /// <summary>Ticks that an adapter published and the ingress accepted.</summary>
    public const string TicksName = "signallog.adapter.ticks";

    /// <summary>Ticks that an adapter published and the ingress found to break the contract.</summary>
    public const string RejectedTicksName = "signallog.adapter.rejected_ticks";

    private readonly Counter<long> _ticks;
    private readonly Counter<long> _rejectedTicks;

    /// <summary>Creates the instruments with the meter factory of the host.</summary>
    public AdapterMetrics(IMeterFactory meterFactory)
    {
        ArgumentNullException.ThrowIfNull(meterFactory);

        Meter meter = meterFactory.Create(MeterName);
        _ticks = meter.CreateCounter<long>(TicksName, "{tick}", "Ticks that an adapter published.");
        _rejectedTicks = meter.CreateCounter<long>(
            RejectedTicksName, "{tick}", "Ticks of an adapter that break the contract.");
    }

    /// <summary>Counts the ticks of a run or of one envelope.</summary>
    public void RecordPublished(int accepted, int rejected)
    {
        _ticks.Add(accepted);
        if (rejected > 0)
        {
            _rejectedTicks.Add(rejected);
        }
    }
}
