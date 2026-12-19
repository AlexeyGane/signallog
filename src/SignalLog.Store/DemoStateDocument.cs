namespace SignalLog.Store;

/// <summary>
/// The state of the live demo in the container <see cref="CosmosResources.Demo"/> (ADR 0024): the lease of the bare
/// link and the seconds charged today. One document, so a start or a heartbeat changes the lease and the quotas in
/// one write that is conditional on its ETag; two heartbeats at once charge once.
/// </summary>
/// <remarks>
/// The bare link is the only source of access until the invite codes come; each code will get a lease and a count of
/// its own next to these.
/// </remarks>
public sealed record DemoStateDocument
{
    /// <summary>The id of the one document, also its partition key.</summary>
    public const string StateId = "state";

    /// <summary>Always <see cref="StateId"/>.</summary>
    public string Id { get; init; } = StateId;

    /// <summary>The UTC day that <see cref="LinkSecondsUsed"/> and <see cref="GlobalSecondsUsed"/> count.</summary>
    public required DateOnly Day { get; init; }

    /// <summary>Seconds charged to the bare link on <see cref="Day"/>: its leases, paid up to their end.</summary>
    public required int LinkSecondsUsed { get; init; }

    /// <summary>
    /// Seconds on <see cref="Day"/> during which the demo runs, whoever holds the lease (the global cap).
    /// </summary>
    public required int GlobalSecondsUsed { get; init; }

    /// <summary>When the lease of the bare link started; null before the first lease.</summary>
    public DateTimeOffset? LeaseStartedUtc { get; init; }

    /// <summary>
    /// When the lease of the bare link ends unless a heartbeat extends it; the demo runs while this is in the future.
    /// </summary>
    public DateTimeOffset? LeaseEndsUtc { get; init; }

    /// <summary>True while the lease of the bare link has not ended at <paramref name="now"/>.</summary>
    public bool IsRunning(DateTimeOffset now)
    {
        return LeaseEndsUtc is { } end && end > now;
    }
}
