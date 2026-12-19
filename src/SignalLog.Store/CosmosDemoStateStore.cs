using System.Net;

using Microsoft.Azure.Cosmos;

namespace SignalLog.Store;

/// <summary>
/// The document of the live demo in Cosmos DB, read and written by point operations on one logical partition, about
/// one request unit each for reads (ADR 0024). The API writes it; the replay adapter only reads it.
/// </summary>
public sealed class CosmosDemoStateStore : IDemoStateStore
{
    private static readonly PartitionKey StatePartition = new(DemoStateDocument.StateId);

    private readonly Container _demo;

    /// <summary>Creates the store over the container of the database <paramref name="databaseName"/>.</summary>
    public CosmosDemoStateStore(CosmosClient client, string databaseName)
    {
        ArgumentNullException.ThrowIfNull(client);
        ArgumentException.ThrowIfNullOrWhiteSpace(databaseName);

        _demo = client.GetContainer(databaseName, CosmosResources.Demo);
    }

    /// <inheritdoc/>
    public async Task<DemoStateRead> ReadAsync(CancellationToken cancellationToken)
    {
        try
        {
            ItemResponse<DemoStateDocument> response = await _demo.ReadItemAsync<DemoStateDocument>(
                DemoStateDocument.StateId,
                StatePartition,
                cancellationToken: cancellationToken).ConfigureAwait(false);

            return new DemoStateRead(response.Resource, response.ETag);
        }
        catch (CosmosException exception) when (exception.StatusCode == HttpStatusCode.NotFound)
        {
            // HTTP 404: nobody has started the demo in this environment yet
            return new DemoStateRead(null, null);
        }
    }

    /// <inheritdoc/>
    public async Task<bool> TryWriteAsync(DemoStateDocument state, string? eTag, CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(state);

        try
        {
            if (eTag is null)
            {
                _ = await _demo.CreateItemAsync(state, StatePartition, cancellationToken: cancellationToken)
                    .ConfigureAwait(false);
            }
            else
            {
                ItemRequestOptions options = new() { IfMatchEtag = eTag };
                _ = await _demo.ReplaceItemAsync(
                    state,
                    DemoStateDocument.StateId,
                    StatePartition,
                    options,
                    cancellationToken).ConfigureAwait(false);
            }

            return true;
        }
        catch (CosmosException exception) when (exception.StatusCode is HttpStatusCode.PreconditionFailed
            or HttpStatusCode.Conflict)
        {
            // HTTP 412: another write changed the document since the read; HTTP 409: another write created it first
            return false;
        }
    }
}
