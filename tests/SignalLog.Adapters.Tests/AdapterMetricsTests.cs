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

        metrics.RecordPublished(accepted: 2, rejected: 0);

        Assert.Equal(
            new MetricRecorder.Measured("signallog.adapter.ticks", 2, string.Empty),
            Assert.Single(recorder.Measurements));
    }

    [Fact]
    public void Rejected_ticks_have_a_count_of_their_own()
    {
        using MetricRecorder recorder = new();
        AdapterMetrics metrics = new(recorder);

        metrics.RecordPublished(accepted: 6, rejected: 1);

        Assert.Equal(
            [
                new MetricRecorder.Measured("signallog.adapter.ticks", 6, string.Empty),
                new MetricRecorder.Measured("signallog.adapter.rejected_ticks", 1, string.Empty),
            ],
            recorder.Measurements);
    }
}
