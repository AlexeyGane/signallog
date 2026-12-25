using System.Diagnostics.Metrics;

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

    // With the default bounds the Aspire dashboard shows every age under 5 seconds as 5
    [Fact]
    public void The_buckets_of_the_age_separate_the_targets()
    {
        IReadOnlyList<double>? bounds = null;
        using MetricRecorder recorder = new();
        using MeterListener listener = new();
        listener.InstrumentPublished = (instrument, _) =>
        {
            if (ReferenceEquals(instrument.Meter.Scope, recorder) && instrument is Histogram<double> age)
            {
                bounds = age.Advice?.HistogramBucketBoundaries;
            }
        };
        listener.Start();

        IngestionMetrics metrics = new(recorder);
        metrics.RecordAge(TimeSpan.Zero);

        Assert.NotNull(bounds);
        Assert.Contains(IngestionMetrics.Target.TotalSeconds, bounds);
        Assert.Contains(IngestionMetrics.ColdStartTarget.TotalSeconds, bounds);
        Assert.True(bounds[0] < 1);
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
