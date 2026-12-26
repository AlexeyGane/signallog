using SignalLog.Contracts;

namespace SignalLog.Api.Core;

/// <summary>
/// The numbers of the live demo (ADR 0024), bound to a section of the app settings with the options pattern
/// [ms-options-pattern], so the owner changes them without a deployment. The defaults are the first values of the ADR:
/// https://alexeygane.github.io/signallog/adr/0024-public-demo-and-cost-guard/.
/// </summary>
/// <seealso href="https://learn.microsoft.com/dotnet/core/extensions/options">[ms-options-pattern]</seealso>
public sealed class DemoOptions
{
    /// <summary>The default of <see cref="HeartbeatWindow"/>: 3 minutes.</summary>
    /// <seealso href="https://alexeygane.github.io/signallog/adr/0024-public-demo-and-cost-guard/#lease-limits"/>
    public static readonly TimeSpan DefaultHeartbeatWindow = TimeSpan.FromMinutes(3);

    /// <summary>The default of <see cref="LeaseLength"/>: 60 minutes.</summary>
    /// <seealso href="https://alexeygane.github.io/signallog/adr/0024-public-demo-and-cost-guard/#lease-limits"/>
    public static readonly TimeSpan DefaultLeaseLength = TimeSpan.FromMinutes(60);

    /// <summary>
    /// The default of <see cref="LinkMinutesPerDay"/>: 60 minutes, the whole global cap, as the bare link is the only
    /// source of access.
    /// </summary>
    /// <seealso href="https://alexeygane.github.io/signallog/adr/0024-public-demo-and-cost-guard/#quotas"/>
    public const int DefaultLinkMinutesPerDay = DefaultGlobalMinutesPerDay;

    /// <summary>
    /// The default of <see cref="GlobalMinutesPerDay"/>: 60 minutes, which the budget of USD 20 bounds.
    /// </summary>
    /// <seealso href="https://alexeygane.github.io/signallog/adr/0024-public-demo-and-cost-guard/#quotas"/>
    public const int DefaultGlobalMinutesPerDay = 60;

    /// <summary>
    /// The default of <see cref="IdleMinutes"/>: 5 minutes, so a tab left open charges at most 5 minutes of idle time
    /// and the heartbeat window after it, and a visitor who only watches the chart still has time to look.
    /// </summary>
    /// <seealso href="https://alexeygane.github.io/signallog/adr/0024-public-demo-and-cost-guard/#lease-limits"/>
    public const int DefaultIdleMinutes = 5;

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

    /// <summary>
    /// Minutes without the visitor's activity after which the web UI stops sending heartbeats; the status tells the
    /// web UI this number, so it changes without a build of the site.
    /// </summary>
    public int IdleMinutes { get; set; } = DefaultIdleMinutes;

    /// <summary>
    /// The length of a slot of the replay adapter; the adapters have the same setting, so both name the same slots.
    /// </summary>
    /// <seealso href="https://alexeygane.github.io/signallog/adr/0024-public-demo-and-cost-guard/#demo-numbers"/>
    public TimeSpan SlotLength { get; set; } = ReplayDemoSlots.DefaultSlotLength;

    /// <summary>
    /// True when every number is in range: positive times, including the idle time, quotas of zero minutes or more, and
    /// a slot that <see cref="ReplayDemoSlots.IsValidSlotLength"/> accepts.
    /// </summary>
    public bool IsValid()
    {
        return HeartbeatWindow > TimeSpan.Zero
            && LeaseLength > TimeSpan.Zero
            && IdleMinutes > 0
            && LinkMinutesPerDay >= 0
            && GlobalMinutesPerDay >= 0
            && ReplayDemoSlots.IsValidSlotLength(SlotLength);
    }
}
