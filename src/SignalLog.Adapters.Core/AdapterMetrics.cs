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

    /// <summary>Ticks that an adapter published and the gateway accepted.</summary>
    public const string TicksName = "signallog.adapter.ticks";

    private readonly Counter<long> _ticks;

    /// <summary>Creates the instruments with the meter factory of the host.</summary>
    public AdapterMetrics(IMeterFactory meterFactory)
    {
        ArgumentNullException.ThrowIfNull(meterFactory);

        Meter meter = meterFactory.Create(MeterName);
        _ticks = meter.CreateCounter<long>(TicksName, "{tick}", "Ticks that an adapter published.");
    }

    /// <summary>Counts the ticks of one run.</summary>
    public void RecordPublished(int count)
    {
        _ticks.Add(count);
    }
}
