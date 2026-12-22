namespace SignalLog.Api;

/// <summary>Ids and names of the log events of func-signallog-api, in one place; each id is used once.</summary>
public static class LogEvents
{
    /// <summary>Id of <see cref="LatestPricesRead"/>.</summary>
    public const int LatestPricesReadId = 1;

    /// <summary>The latest prices were read, with the request units (Information).</summary>
    public const string LatestPricesRead = nameof(LatestPricesRead);

    /// <summary>Id of <see cref="BarsRead"/>.</summary>
    public const int BarsReadId = 2;

    /// <summary>The bars of an instrument were read, with the request units (Information).</summary>
    public const string BarsRead = nameof(BarsRead);

    /// <summary>Id of <see cref="BarsTruncated"/>.</summary>
    public const int BarsTruncatedId = 3;

    /// <summary>A request for bars stopped at the most ticks it may read and returns fewer bars (Warning).</summary>
    public const string BarsTruncated = nameof(BarsTruncated);

    /// <summary>Id of <see cref="BarsRefused"/>.</summary>
    public const int BarsRefusedId = 4;

    /// <summary>A request for bars had wrong parameters and got HTTP 400 (Information).</summary>
    public const string BarsRefused = nameof(BarsRefused);

    /// <summary>Id of <see cref="DemoAnswered"/>.</summary>
    public const int DemoAnsweredId = 5;

    /// <summary>
    /// A start, heartbeat or status request of the live demo was answered, with its outcome (Information).
    /// </summary>
    public const string DemoAnswered = nameof(DemoAnswered);

    /// <summary>Id of <see cref="DemoScheduleFailed"/>.</summary>
    public const int DemoScheduleFailedId = 6;

    /// <summary>
    /// The message of the next replay slot could not be scheduled; the next heartbeat tries again (Warning).
    /// </summary>
    public const string DemoScheduleFailed = nameof(DemoScheduleFailed);

    /// <summary>Id of <see cref="BarSeriesRead"/>.</summary>
    public const int BarSeriesReadId = 7;

    /// <summary>The bars of several instruments were read, with the request units (Information).</summary>
    public const string BarSeriesRead = nameof(BarSeriesRead);

    /// <summary>Id of <see cref="BarSeriesTruncated"/>.</summary>
    public const int BarSeriesTruncatedId = 8;

    /// <summary>
    /// An instrument of a request for the bars of several instruments stopped at its share of the most ticks that a
    /// request may read and returns fewer bars (Warning).
    /// </summary>
    public const string BarSeriesTruncated = nameof(BarSeriesTruncated);

    /// <summary>Id of <see cref="BarSeriesRefused"/>.</summary>
    public const int BarSeriesRefusedId = 9;

    /// <summary>
    /// A request for the bars of several instruments had wrong parameters and got HTTP 400 (Information).
    /// </summary>
    public const string BarSeriesRefused = nameof(BarSeriesRefused);
}
