namespace SignalLog.Api.Core;

/// <summary>
/// The numbers of the live demo (ADR 0024), bound to a section of the app settings with the options pattern
/// [ms-options-pattern], so the owner changes them without a deployment. The defaults are the first values of the ADR:
/// https://alexeygane.github.io/signallog/adr/0024-public-demo-and-cost-guard/.
/// </summary>
public sealed class DemoOptions
{
    /// <summary>The default of <see cref="HeartbeatWindow"/>: 3 minutes.</summary>
    public static readonly TimeSpan DefaultHeartbeatWindow = TimeSpan.FromMinutes(3);

    /// <summary>The default of <see cref="LeaseLength"/>: 60 minutes.</summary>
    public static readonly TimeSpan DefaultLeaseLength = TimeSpan.FromMinutes(60);

    /// <summary>The default of <see cref="LinkMinutesPerDay"/>: 30 minutes, until the invite codes come.</summary>
    public const int DefaultLinkMinutesPerDay = 30;

    /// <summary>
    /// The default of <see cref="GlobalMinutesPerDay"/>: 60 minutes, which the budget of USD 20 bounds.
    /// </summary>
    public const int DefaultGlobalMinutesPerDay = 60;

    /// <summary>
    /// False turns the live demo off at once (the kill switch): nobody can start it or extend it, and the replay
    /// adapter stops at its next run. eng/azure/Set-LiveDemo.ps1 sets it.
    /// </summary>
    public bool Enabled { get; set; } = true;

    /// <summary>
    /// A lease ends this long after its last heartbeat, so a closed tab stops the demo within minutes.
    /// </summary>
    public TimeSpan HeartbeatWindow { get; set; } = DefaultHeartbeatWindow;

    /// <summary>
    /// A lease never runs longer than this, whatever the heartbeats; then the visitor starts a new one.
    /// </summary>
    public TimeSpan LeaseLength { get; set; } = DefaultLeaseLength;

    /// <summary>Minutes per UTC day that the bare link may run the demo, shared by everyone who has the link.</summary>
    public int LinkMinutesPerDay { get; set; } = DefaultLinkMinutesPerDay;

    /// <summary>Minutes per UTC day that the demo may run at all, over every source of access.</summary>
    public int GlobalMinutesPerDay { get; set; } = DefaultGlobalMinutesPerDay;

    /// <summary>True when every number is in range: positive times and quotas of zero minutes or more.</summary>
    public bool IsValid()
    {
        return HeartbeatWindow > TimeSpan.Zero
            && LeaseLength > TimeSpan.Zero
            && LinkMinutesPerDay >= 0
            && GlobalMinutesPerDay >= 0;
    }
}
