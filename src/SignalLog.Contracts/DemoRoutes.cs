namespace SignalLog.Contracts;

/// <summary>
/// Routes of the live demo API (ADR 0024), shared by the API that serves them and its tests. The gateway exposes them
/// under <c>demo/</c>; the version is the first segment. Relative, without a leading slash, as an Azure Functions route
/// template takes them. Every operation answers <c>contracts/schemas/demo/status/v1.json</c>.
/// </summary>
public static class DemoRoutes
{
    /// <summary>Whether the live demo runs and how much of the quota is left today, version 1; only reads.</summary>
    public const string StatusV1 = "v1/demo/status";

    /// <summary>Starts the live demo, or joins the one that runs, version 1.</summary>
    public const string StartV1 = "v1/demo/start";

    /// <summary>Extends the running live demo by the heartbeat window, version 1; never starts a new one.</summary>
    public const string HeartbeatV1 = "v1/demo/heartbeat";
}
