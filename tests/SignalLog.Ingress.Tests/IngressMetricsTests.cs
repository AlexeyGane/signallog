using SignalLog.Ingress.Core;
using SignalLog.Testing;

namespace SignalLog.Ingress.Tests;

// ADR 0007: the counts that replace the log record of each tick in Azure
public sealed class IngressMetricsTests
{
    [Theory]
    [InlineData(IngressOutcome.Accepted, "outcome=Accepted")]
    [InlineData(IngressOutcome.Invalid, "outcome=Invalid")]
    [InlineData(IngressOutcome.UnsupportedMediaType, "outcome=UnsupportedMediaType")]
    public void Each_answer_is_counted_with_its_outcome(IngressOutcome outcome, string tags)
    {
        using MetricRecorder recorder = new();
        IngressMetrics metrics = new(recorder);

        metrics.Record(outcome);

        Assert.Equal(
            new MetricRecorder.Measured("signallog.ingress.ticks", 1, tags),
            Assert.Single(recorder.Measurements));
    }
}
