using SignalLog.Contracts.Validation;
using SignalLog.Ingress.Core;
using SignalLog.Testing;

namespace SignalLog.Ingress.Tests;

// ADR 0007: the counts that replace the log record of each tick in Azure
public sealed class IngressMetricsTests
{
    [Theory]
    [InlineData(IngressOutcome.Invalid, "outcome=Invalid")]
    [InlineData(IngressOutcome.UnsupportedMediaType, "outcome=UnsupportedMediaType")]
    public void A_refused_request_counts_as_one(IngressOutcome outcome, string tags)
    {
        using MetricRecorder recorder = new();

        new IngressMetrics(recorder).Record(new IngressResult(outcome, IsEnvelope: true, [], []));

        Assert.Equal(
            new MetricRecorder.Measured("signallog.ingress.ticks", 1, tags),
            Assert.Single(recorder.Measurements));
    }

    [Fact]
    public void An_accepted_envelope_counts_its_ticks_good_and_bad()
    {
        using MetricRecorder recorder = new();
        CheckedTick good = new(0, default, Ticks.NewEvent(), []);
        CheckedTick bad = new(2, default, null, ["/data/price Value is \"string\" but should be \"number\""]);

        new IngressMetrics(recorder).Record(
            new IngressResult(IngressOutcome.Accepted, IsEnvelope: true, [good, good with { Index = 1 }, bad], []));

        Assert.Equal(
            [
                new MetricRecorder.Measured("signallog.ingress.ticks", 2, "outcome=Accepted"),
                new MetricRecorder.Measured("signallog.ingress.ticks", 1, "outcome=Rejected"),
            ],
            recorder.Measurements);
    }
}
