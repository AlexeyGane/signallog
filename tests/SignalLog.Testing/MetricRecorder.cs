using System.Diagnostics.Metrics;

namespace SignalLog.Testing;

/// <summary>
/// A meter factory that keeps every measurement of the meters it creates, for unit tests of metrics. Meters of other
/// tests that run at the same time are not heard.
/// </summary>
public sealed class MetricRecorder : IMeterFactory
{
    private readonly List<Meter> _meters = [];
    private readonly List<Measured> _measurements = [];
    private readonly MeterListener _listener = new();

    /// <summary>Starts to listen.</summary>
    public MetricRecorder()
    {
        _listener.InstrumentPublished = (instrument, listener) =>
        {
            if (ReferenceEquals(instrument.Meter.Scope, this))
            {
                listener.EnableMeasurementEvents(instrument);
            }
        };
        _listener.SetMeasurementEventCallback<long>((instrument, value, tags, _) => Keep(instrument, value, tags));
        _listener.SetMeasurementEventCallback<double>((instrument, value, tags, _) => Keep(instrument, value, tags));
        _listener.Start();
    }

    /// <summary>One measurement; <paramref name="Tags"/> as <c>key=value</c>, comma separated.</summary>
    /// <param name="Instrument">Name of the instrument.</param>
    /// <param name="Value">The measured value.</param>
    /// <param name="Tags">The tags of the measurement.</param>
    public sealed record Measured(string Instrument, double Value, string Tags);

    /// <summary>The measurements so far, in order.</summary>
    public IReadOnlyList<Measured> Measurements => _measurements;

    /// <inheritdoc />
    public Meter Create(MeterOptions options)
    {
        ArgumentNullException.ThrowIfNull(options);

        options.Scope = this;
        Meter meter = new(options);
        _meters.Add(meter);

        return meter;
    }

    /// <inheritdoc />
    public void Dispose()
    {
        _listener.Dispose();
        _meters.ForEach(static meter => meter.Dispose());
    }

    private void Keep(Instrument instrument, double value, ReadOnlySpan<KeyValuePair<string, object?>> tags)
    {
        string text = string.Join(',', tags.ToArray().Select(static tag => $"{tag.Key}={tag.Value}"));
        _measurements.Add(new Measured(instrument.Name, value, text));
    }
}
