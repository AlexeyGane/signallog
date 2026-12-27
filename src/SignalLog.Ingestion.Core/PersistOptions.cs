namespace SignalLog.Ingestion.Core;

/// <summary>
/// The limits of one run of the ingestion (ADR 0008, ADR 0026). They depend on the lock of the subscription, the
/// hardware and the throughput of the database, so they are settings.
/// </summary>
public sealed class PersistOptions
{
    /// <summary>
    /// The default of <see cref="HistoryTimeLimit"/>: 40 seconds. A full run, 32 envelopes of 100 ticks at 7 request
    /// units each, takes about 22 seconds of the 1,000 request units per second of the database (ADR 0026).
    /// </summary>
    public static readonly TimeSpan DefaultHistoryTimeLimit = TimeSpan.FromSeconds(40);

    /// <summary>
    /// The default of <see cref="TotalTimeLimit"/>: 50 seconds, 10 less than the lock of the subscription, which starts
    /// before the function does and which the Functions host does not renew for a batch
    /// [ms-functions-service-bus-host-json].
    /// </summary>
    /// <seealso href="https://learn.microsoft.com/azure/azure-functions/functions-bindings-service-bus">[ms-functions-service-bus-host-json]</seealso>
    public static readonly TimeSpan DefaultTotalTimeLimit = TimeSpan.FromSeconds(50);

    /// <summary>
    /// The default of <see cref="MaxBodyBytes"/>: 102,400 bytes (100 KiB). The gateway lets at most 65,536 bytes
    /// through (ticks-policy.xml), so a good message is always smaller; the rest is room to raise that limit first.
    /// </summary>
    public const int DefaultMaxBodyBytes = 102_400;

    /// <summary>
    /// How long one run writes to the history. The messages that are left then are delivered again.
    /// </summary>
    public TimeSpan HistoryTimeLimit { get; set; } = DefaultHistoryTimeLimit;

    /// <summary>
    /// How long one run may take in all, the latest prices included. Longer than <see cref="HistoryTimeLimit"/> and
    /// shorter than the lock of the subscription.
    /// </summary>
    public TimeSpan TotalTimeLimit { get; set; } = DefaultTotalTimeLimit;

    /// <summary>The largest body after decompression, in bytes. A larger one goes to the dead-letter queue.</summary>
    public int MaxBodyBytes { get; set; } = DefaultMaxBodyBytes;

    /// <summary>True when the limits are positive and <see cref="TotalTimeLimit"/> is the longer one.</summary>
    public bool HasValidTimeLimits()
    {
        return HistoryTimeLimit > TimeSpan.Zero && TotalTimeLimit > HistoryTimeLimit;
    }
}
