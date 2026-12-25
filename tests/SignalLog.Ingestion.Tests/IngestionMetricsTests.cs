using System.Diagnostics.Metrics;

using Microsoft.Extensions.Options;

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
        IngestionMetrics metrics = new(recorder, Options.Create(new TickAgeOptions()));

        metrics.Record(outcome);

        Assert.Equal(
            new MetricRecorder.Measured("signallog.ingestion.ticks", 1, tags),
            Assert.Single(recorder.Measurements));
    }

    // With the default bounds of .NET the Aspire dashboard shows every age under 5 seconds as 5
    [Fact]
    public void The_buckets_of_the_age_come_from_the_settings()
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

        TickAgeOptions options = new()
        {
            WarmTarget = TimeSpan.FromSeconds(3),
            ColdStartTarget = TimeSpan.FromSeconds(7),
            BucketBounds = "0.2, 5, 20",
        };
        IngestionMetrics metrics = new(recorder, Options.Create(options));
        metrics.RecordAge(TimeSpan.Zero);

        Assert.Equal([0.2, 3, 5, 7, 20], bounds);
    }

    [Theory]
    [InlineData(0.4, "target=warm")]
    [InlineData(3, "target=warm")]
    [InlineData(3.001, "target=cold-start")]
    [InlineData(7, "target=cold-start")]
    [InlineData(7.001, "target=over")]
    public void The_age_names_the_target_that_it_met(double seconds, string tags)
    {
        using MetricRecorder recorder = new();
        TickAgeOptions options = new()
        {
            WarmTarget = TimeSpan.FromSeconds(3),
            ColdStartTarget = TimeSpan.FromSeconds(7),
        };
        IngestionMetrics metrics = new(recorder, Options.Create(options));

        metrics.RecordAge(TimeSpan.FromSeconds(seconds));

        MetricRecorder.Measured age = Assert.Single(recorder.Measurements);
        Assert.Equal("signallog.tick.age_seconds", age.Instrument);
        Assert.Equal(seconds, age.Value, precision: 3);
        Assert.Equal(tags, age.Tags);
    }
}
