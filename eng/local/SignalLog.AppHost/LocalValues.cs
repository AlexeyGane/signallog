namespace SignalLog.AppHost;

/// <summary>Values of a local run, the same as in the example settings of the function apps.</summary>
internal static class LocalValues
{
    /// <summary>The replay adapter runs every 10 seconds (six NCRONTAB fields, seconds first).</summary>
    public const string ReplayAdapterSchedule = "*/10 * * * * *";

    /// <summary>
    /// The variable in launchSettings.json with the ticks per second of the live demo: 5 as in Azure, 25 and 80 for the
    /// load checks of ADR 0026, which run only on a developer machine.
    /// </summary>
    public const string DemoTicksPerSecondVariable = "SIGNALLOG_DEMO_TICKS_PER_SECOND";

    /// <summary>The ticks per second of the live demo without that variable, as in Azure.</summary>
    public const string DefaultDemoTicksPerSecond = "5";

    /// <summary>1 minute, so that the end of an unattended live demo shows soon; 5 minutes in Azure.</summary>
    public const string DemoIdleMinutes = "1";

    /// <summary>The port of the Vite server, the one in vite.config.ts and in the CORS setting of the API.</summary>
    public const int WebPort = 5173;
}
