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
}
