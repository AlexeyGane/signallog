using SignalLog.Adapters.Core;
using SignalLog.Store;

namespace SignalLog.Adapters;

/// <summary>
/// Reads the end of the lease of the live demo from its state in Cosmos DB with one point read (ADR 0024). The adapter
/// app has only the data reader role on the container demo.
/// </summary>
/// <remarks>Created once per process.</remarks>
public sealed class StoreDemoLeaseSource(IDemoStateStore store) : IDemoLeaseSource
{
    private readonly IDemoStateStore _store = store;

    /// <inheritdoc/>
    public async Task<DateTimeOffset?> GetLeaseEndAsync(CancellationToken cancellationToken)
    {
        DemoStateRead read = await _store.ReadAsync(cancellationToken).ConfigureAwait(false);

        return read.State?.LeaseEndsUtc;
    }
}
