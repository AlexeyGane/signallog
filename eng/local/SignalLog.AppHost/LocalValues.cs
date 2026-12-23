namespace SignalLog.AppHost;

/// <summary>Values of a local run, the same as in the example settings of the function apps.</summary>
internal static class LocalValues
{
    /// <summary>The replay adapter runs every 10 seconds (six NCRONTAB fields, seconds first).</summary>
    public const string ReplayAdapterSchedule = "*/10 * * * * *";

    /// <summary>1 minute, so that the end of an unattended live demo shows soon; 5 minutes in Azure.</summary>
    public const string DemoIdleMinutes = "1";

    /// <summary>The port of the Vite server, the one in vite.config.ts and in the CORS setting of the API.</summary>
    public const int WebPort = 5173;
}
