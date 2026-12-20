namespace SignalLog.Store;

/// <summary>
/// The document of the live demo in <see cref="CosmosResources.Demo"/> (ADR 0024); Cosmos DB in the apps, a fake in
/// tests.
/// </summary>
public interface IDemoStateStore
{
    /// <summary>The document with its ETag, or an empty read before the first start of the demo.</summary>
    Task<DemoStateRead> ReadAsync(CancellationToken cancellationToken);

    /// <summary>
    /// Writes <paramref name="state"/> if the document still has the ETag <paramref name="eTag"/> of the read, or, with
    /// a null ETag, if there is no document yet. False when another write came first: read again and retry.
    /// </summary>
    Task<bool> TryWriteAsync(DemoStateDocument state, string? eTag, CancellationToken cancellationToken);
}
