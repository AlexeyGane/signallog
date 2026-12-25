using SignalLog.Ingestion.Core;
using SignalLog.Testing;

namespace SignalLog.Ingestion.Tests;

// ADR 0007: the counts and the age that replace the log record of each tick in Azure
public sealed class IngestionMetricsTests
{
    [Theory]
    [InlineData(PersistOutcome.Stored, "outcome=Stored")]
    [InlineData(PersistOutcome.Duplicate, "outcome=Duplicate")]
    [InlineData(PersistOutcome.Invalid, "outcome=Invalid")]
    public void Each_message_is_counted_with_its_outcome(PersistOutcome outcome, string tags)
    {
        using MetricRecorder recorder = new();
        IngestionMetrics metrics = new(recorder);

        metrics.Record(outcome);

        Assert.Equal(
            new MetricRecorder.Measured("signallog.ingestion.ticks", 1, tags),
            Assert.Single(recorder.Measurements));
    }

    [Theory]
    [InlineData(0.4, "target=2s")]
    [InlineData(2, "target=2s")]
    [InlineData(2.001, "target=10s")]
    [InlineData(10, "target=10s")]
    [InlineData(10.001, "target=over")]
    public void The_age_names_the_target_that_it_met(double seconds, string tags)
    {
        using MetricRecorder recorder = new();
        IngestionMetrics metrics = new(recorder);

        metrics.RecordAge(TimeSpan.FromSeconds(seconds));

        MetricRecorder.Measured age = Assert.Single(recorder.Measurements);
        Assert.Equal("signallog.tick.age_seconds", age.Instrument);
        Assert.Equal(seconds, age.Value, precision: 3);
        Assert.Equal(tags, age.Tags);
    }
}
