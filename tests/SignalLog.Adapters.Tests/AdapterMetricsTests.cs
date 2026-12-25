using SignalLog.Adapters.Core;
using SignalLog.Testing;

namespace SignalLog.Adapters.Tests;

// ADR 0007: the count that replaces the log record of each run in Azure
public sealed class AdapterMetricsTests
{
    [Fact]
    public void The_ticks_of_a_run_are_counted()
    {
        using MetricRecorder recorder = new();
        AdapterMetrics metrics = new(recorder);

        metrics.RecordPublished(2);

        Assert.Equal(
            new MetricRecorder.Measured("signallog.adapter.ticks", 2, string.Empty),
            Assert.Single(recorder.Measurements));
    }
}
