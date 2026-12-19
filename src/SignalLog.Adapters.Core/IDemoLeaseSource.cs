namespace SignalLog.Adapters.Core;

/// <summary>
/// When the lease of the live demo ends (ADR 0024); the state in Cosmos DB in the app, a fake in tests.
/// </summary>
public interface IDemoLeaseSource
{
    /// <summary>The end of the current or last lease, or null when the demo has never started.</summary>
    Task<DateTimeOffset?> GetLeaseEndAsync(CancellationToken cancellationToken);
}
