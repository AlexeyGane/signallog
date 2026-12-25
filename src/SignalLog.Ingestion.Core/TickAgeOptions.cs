using System.Globalization;

namespace SignalLog.Ingestion.Core;

/// <summary>
/// How the metric <see cref="IngestionMetrics.TickAgeName"/> judges and groups the age of a tick (ADR 0007). The values
/// depend on the hardware, the plan of the function app and the implementation, so they are settings.
/// </summary>
public sealed class TickAgeOptions
{
    /// <summary>The default of <see cref="WarmTarget"/>: 2 seconds, the p95 of NFR-PERF-02.</summary>
    public static readonly TimeSpan DefaultWarmTarget = TimeSpan.FromSeconds(2);

    /// <summary>The default of <see cref="ColdStartTarget"/>: 10 seconds, the p99 of NFR-PERF-02.</summary>
    public static readonly TimeSpan DefaultColdStartTarget = TimeSpan.FromSeconds(10);

    /// <summary>
    /// The default of <see cref="BucketBounds"/>, in seconds: fine steps below 1 second, where the age of a tick lies
    /// while the apps are warm, and coarse steps up to 1 minute.
    /// </summary>
    public const string DefaultBucketBounds = "0.05, 0.1, 0.25, 0.5, 1, 5, 30, 60";

    /// <summary>
    /// The age that a tick meets while the apps are warm, for example <c>00:00:02</c>. Must be positive.
    /// </summary>
    public TimeSpan WarmTarget { get; set; } = DefaultWarmTarget;

    /// <summary>
    /// The age that a tick meets when an app has to start first, for example <c>00:00:10</c>. Must be longer than
    /// <see cref="WarmTarget"/>.
    /// </summary>
    public TimeSpan ColdStartTarget { get; set; } = DefaultColdStartTarget;

    /// <summary>
    /// Upper bounds of the buckets of the histogram, in seconds, with a comma between them and a point in a fraction.
    /// Every bound must be positive and larger than the one before it. Both targets become bounds too, so they are not
    /// listed here. One text and not a list, so it is one app setting.
    /// </summary>
    public string BucketBounds { get; set; } = DefaultBucketBounds;

    /// <summary>True when the targets are positive and <see cref="ColdStartTarget"/> is the longer one.</summary>
    public bool HasValidTargets()
    {
        return WarmTarget > TimeSpan.Zero && ColdStartTarget > WarmTarget;
    }

    /// <summary>True when <see cref="BucketBounds"/> is a list of positive, increasing numbers.</summary>
    public bool HasValidBucketBounds()
    {
        return ParseBucketBounds() is not null;
    }

    /// <summary>The bounds of the histogram in seconds, in increasing order, with both targets among them.</summary>
    public IReadOnlyList<double> GetHistogramBounds()
    {
        double[] bounds = ParseBucketBounds()
            ?? throw new InvalidOperationException("The bounds of the buckets are not a list of increasing numbers.");

        return [.. new SortedSet<double>(bounds) { WarmTarget.TotalSeconds, ColdStartTarget.TotalSeconds }];
    }

    // Null when the text is not a list of positive, increasing numbers
    private double[]? ParseBucketBounds()
    {
        string[] parts = BucketBounds.Split(',', StringSplitOptions.TrimEntries);
        double[] bounds = new double[parts.Length];
        double previous = 0;

        for (int i = 0; i < parts.Length; i++)
        {
            bool isNumber = double.TryParse(
                parts[i],
                NumberStyles.AllowDecimalPoint,
                CultureInfo.InvariantCulture,
                out double bound);

            if (!isNumber || !double.IsFinite(bound) || bound <= previous)
            {
                return null;
            }

            bounds[i] = bound;
            previous = bound;
        }

        return bounds;
    }
}
