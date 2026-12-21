namespace SignalLog.Api.Core;

/// <summary>What a start or a heartbeat of the live demo came to.</summary>
public enum DemoOutcome
{
    /// <summary>The demo runs; HTTP 200.</summary>
    Running,

    /// <summary>The quota of the bare link or the global cap is spent; HTTP 403.</summary>
    QuotaSpent,

    /// <summary>The owner has turned the demo off; HTTP 403.</summary>
    Disabled,

    /// <summary>A heartbeat found no running demo, so the visitor has to start it again; HTTP 409.</summary>
    NotRunning,
}
