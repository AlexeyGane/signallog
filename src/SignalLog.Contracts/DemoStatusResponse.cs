namespace SignalLog.Contracts;

/// <summary>
/// The answer of every operation in <see cref="DemoRoutes"/>, with HTTP 200, HTTP 403 or HTTP 409; schema:
/// <c>contracts/schemas/demo/status/v1.json</c>.
/// </summary>
public sealed record DemoStatusResponse
{
    /// <summary>False when the owner has turned the live demo off (the kill switch of ADR 0024).</summary>
    public required bool Enabled { get; init; }

    /// <summary>True while a lease is active and the replay adapter sends ticks.</summary>
    public required bool Running { get; init; }

    /// <summary>When the running demo stops unless a heartbeat extends it; null when it does not run.</summary>
    public required DateTimeOffset? EndsUtc { get; init; }

    /// <summary>Seconds that the bare link may still run the demo today (UTC day), within the global cap.</summary>
    public required int SecondsLeftToday { get; init; }

    /// <summary>When the quota is spent: the start of the next UTC day; otherwise null.</summary>
    public required DateTimeOffset? AvailableAgainUtc { get; init; }

    /// <summary>
    /// Seconds without the visitor's activity after which the web UI stops sending heartbeats (the idle time of
    /// ADR 0024).
    /// </summary>
    public required int IdleAfterSeconds { get; init; }
}
