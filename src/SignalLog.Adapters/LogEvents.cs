namespace SignalLog.Adapters;

/// <summary>Ids and names of the log events of the adapter function app, in one place; each id is used once.</summary>
public static class LogEvents
{
    /// <summary>Id of <see cref="ReplayRun"/>.</summary>
    public const int ReplayRunId = 1;

    /// <summary>A replay run published its ticks (Information).</summary>
    public const string ReplayRun = nameof(ReplayRun);

    /// <summary>Id of <see cref="ReplayDemoRun"/>.</summary>
    public const int ReplayDemoRunId = 2;

    /// <summary>A step of the live demo ran the replay adapter and scheduled the next slot (Information).</summary>
    public const string ReplayDemoRun = nameof(ReplayDemoRun);

    /// <summary>Id of <see cref="ReplayDemoStopped"/>.</summary>
    public const int ReplayDemoStoppedId = 3;

    /// <summary>
    /// A step of the live demo found its lease ended or the demo turned off, and the chain of slots stopped
    /// (Information).
    /// </summary>
    public const string ReplayDemoStopped = nameof(ReplayDemoStopped);

    /// <summary>Id of <see cref="TicksRejected"/>.</summary>
    public const int TicksRejectedId = 4;

    /// <summary>The ingress took an envelope and found ticks in it that break the contract (Warning).</summary>
    public const string TicksRejected = nameof(TicksRejected);
}
