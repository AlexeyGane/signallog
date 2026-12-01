namespace SignalLog.Adapters;

/// <summary>Ids and names of the log events of the adapter function app, in one place; each id is used once.</summary>
public static class LogEvents
{
    /// <summary>Id of <see cref="ReplayRun"/>.</summary>
    public const int ReplayRunId = 1;

    /// <summary>A replay run published its ticks (Information).</summary>
    public const string ReplayRun = nameof(ReplayRun);
}
