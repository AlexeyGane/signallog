using SignalLog.Ingestion.Core;

namespace SignalLog.Ingestion.Tests;

// ADR 0007: the targets and the buckets of the age of a tick are app settings
public sealed class TickAgeOptionsTests
{
    [Fact]
    public void The_defaults_are_valid()
    {
        TickAgeOptions options = new();

        Assert.True(options.HasValidTargets());
        Assert.True(options.HasValidBucketBounds());
        Assert.Equal([0.05, 0.1, 0.25, 0.5, 1, 2, 5, 10, 30, 60], options.GetHistogramBounds());
    }

    [Theory]
    [InlineData(0, 10)]
    [InlineData(-1, 10)]
    [InlineData(10, 10)]
    [InlineData(10, 2)]
    public void Targets_that_are_not_positive_or_not_increasing_are_refused(int warmSeconds, int coldStartSeconds)
    {
        TickAgeOptions options = new()
        {
            WarmTarget = TimeSpan.FromSeconds(warmSeconds),
            ColdStartTarget = TimeSpan.FromSeconds(coldStartSeconds),
        };

        Assert.False(options.HasValidTargets());
    }

    [Theory]
    [InlineData("")]
    [InlineData("1, two")]
    [InlineData("1,, 2")]
    [InlineData("0, 1")]
    [InlineData("-1, 1")]
    [InlineData("1, 1")]
    [InlineData("2, 1")]
    [InlineData("0.5; 1")]
    public void Bounds_that_are_not_positive_increasing_numbers_are_refused(string bounds)
    {
        TickAgeOptions options = new() { BucketBounds = bounds };

        Assert.False(options.HasValidBucketBounds());
        Assert.Throws<InvalidOperationException>(options.GetHistogramBounds);
    }

    [Fact]
    public void A_target_that_is_already_a_bound_is_not_repeated()
    {
        TickAgeOptions options = new() { BucketBounds = "1, 2, 10" };

        Assert.Equal([1, 2, 10], options.GetHistogramBounds());
    }
}
