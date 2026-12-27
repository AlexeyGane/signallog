using System.Net;

using Microsoft.Azure.Cosmos;

using SignalLog.Contracts;
using SignalLog.Store;

namespace SignalLog.Ingestion.Core;

/// <summary>
/// The operational store in Cosmos DB (ADR 0008): the history in <see cref="CosmosResources.PriceTicks"/> and the
/// newest prices in <see cref="CosmosResources.LatestPrices"/>.
/// </summary>
public sealed class CosmosTickStore : ITickStore
{
    // Optimistic concurrency on latest-prices: a writer that lost the race reads again; more than a few losses in a
    // row mean something else is wrong, and the exception lets Service Bus deliver the message again
    private const int MaxLatestPriceAttempts = 5;

    // The SDK repeats a request that the service refused with HTTP 429, but not a batch in which one operation got that
    // status: the response is then HTTP 207, and only its content names the 429 [cosmos-sdk-batch-response]. As many
    // attempts as the SDK makes by default; the caller's time limit usually ends them earlier
    // [cosmos-sdk-batch-response]: https://github.com/Azure/azure-cosmos-dotnet-v3/blob/master/Microsoft.Azure.Cosmos/src/Batch/TransactionalBatchResponse.cs
    private const int MaxThrottledAttempts = 9;

    // The wait when the response names none; the request units of the database are counted per second
    private static readonly TimeSpan DefaultRetryAfter = TimeSpan.FromSeconds(1);

    private readonly Container _priceTicks;
    private readonly Container _latestPrices;

    /// <summary>Creates the store over the containers of the database <paramref name="databaseName"/>.</summary>
    public CosmosTickStore(CosmosClient client, string databaseName)
    {
        ArgumentNullException.ThrowIfNull(client);
        ArgumentException.ThrowIfNullOrWhiteSpace(databaseName);

        _priceTicks = client.GetContainer(databaseName, CosmosResources.PriceTicks);
        _latestPrices = client.GetContainer(databaseName, CosmosResources.LatestPrices);
    }

    /// <inheritdoc/>
    public async Task<bool> AddAsync(PriceTickDocument tick, CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(tick);

        try
        {
            _ = await _priceTicks
                .CreateItemAsync(tick, new PartitionKey(tick.Pk), WithoutContent(), cancellationToken)
                .ConfigureAwait(false);

            return true;
        }
        catch (CosmosException exception) when (exception.StatusCode == HttpStatusCode.Conflict)
        {
            // The id is the event id: HTTP 409 means this tick is already stored, which is success (ADR 0008)
            return false;
        }
    }

    /// <inheritdoc/>
    public async Task<bool> TryAddAllAsync(
        IReadOnlyList<PriceTickDocument> ticks,
        CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(ticks);
        ArgumentOutOfRangeException.ThrowIfZero(ticks.Count);
        ArgumentOutOfRangeException.ThrowIfGreaterThan(ticks.Count, ITickStore.MaxGroupSize);

        for (int attempt = 1; ; attempt++)
        {
            using TransactionalBatchResponse response =
                await CreateBatch(ticks).ExecuteAsync(cancellationToken).ConfigureAwait(false);
            if (response.IsSuccessStatusCode)
            {
                return true;
            }

            // The batch answers with the status of the operation that failed; nothing of it is written
            if (response.StatusCode == HttpStatusCode.Conflict)
            {
                return false;
            }

            if (response.StatusCode != HttpStatusCode.TooManyRequests || attempt == MaxThrottledAttempts)
            {
                // Unlike a single write, a failed batch does not throw by itself
                throw new CosmosException(
                    $"The batch of {ticks.Count} ticks was not stored: {response.ErrorMessage}",
                    response.StatusCode,
                    subStatusCode: 0,
                    response.ActivityId,
                    response.RequestCharge);
            }

            await Task.Delay(response.RetryAfter ?? DefaultRetryAfter, cancellationToken).ConfigureAwait(false);
        }
    }

    /// <inheritdoc/>
    public async Task<PriceTickDocument?> FindAsync(PriceTickDocument tick, CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(tick);

        try
        {
            ItemResponse<PriceTickDocument> response = await _priceTicks
                .ReadItemAsync<PriceTickDocument>(tick.Id, new PartitionKey(tick.Pk), null, cancellationToken)
                .ConfigureAwait(false);

            return response.Resource;
        }
        catch (CosmosException exception) when (exception.StatusCode == HttpStatusCode.NotFound)
        {
            return null;
        }
    }

    /// <inheritdoc/>
    public async Task<bool> UpdateLatestAsync(
        string instrumentId,
        IReadOnlyCollection<CloudEvent<PriceTickData>> ticks,
        CancellationToken cancellationToken)
    {
        ArgumentException.ThrowIfNullOrWhiteSpace(instrumentId);
        ArgumentNullException.ThrowIfNull(ticks);

        PartitionKey partitionKey = new(instrumentId);

        for (int attempt = 1; attempt <= MaxLatestPriceAttempts; attempt++)
        {
            ItemResponse<LatestPriceDocument>? current =
                await ReadLatestAsync(instrumentId, cancellationToken).ConfigureAwait(false);
            LatestPriceDocument? updated = LatestPrices.Apply(current?.Resource, ticks);
            if (updated is null)
            {
                return false;
            }

            try
            {
                if (current is null)
                {
                    _ = await _latestPrices
                        .CreateItemAsync(updated, partitionKey, WithoutContent(), cancellationToken)
                        .ConfigureAwait(false);
                }
                else
                {
                    ItemRequestOptions onlyIfUnchanged = new()
                    {
                        IfMatchEtag = current.ETag,
                        EnableContentResponseOnWrite = false,
                    };

                    _ = await _latestPrices
                        .ReplaceItemAsync(updated, instrumentId, partitionKey, onlyIfUnchanged, cancellationToken)
                        .ConfigureAwait(false);
                }

                return true;
            }
            catch (CosmosException exception) when (IsLostRace(exception.StatusCode))
            {
                // Another delivery changed or created the document since the read: read it again and decide again
            }
        }

        string message = $"The latest prices of {instrumentId} changed in each of {MaxLatestPriceAttempts} attempts.";
        throw new LatestPriceContentionException(message);
    }

    private TransactionalBatch CreateBatch(IReadOnlyList<PriceTickDocument> ticks)
    {
        TransactionalBatch batch = _priceTicks.CreateTransactionalBatch(new PartitionKey(ticks[0].Pk));
        foreach (PriceTickDocument tick in ticks)
        {
            TransactionalBatchItemRequestOptions withoutContent = new() { EnableContentResponseOnWrite = false };
            _ = batch.CreateItem(tick, withoutContent);
        }

        return batch;
    }

    private async Task<ItemResponse<LatestPriceDocument>?> ReadLatestAsync(
        string instrumentId,
        CancellationToken cancellationToken)
    {
        try
        {
            return await _latestPrices.ReadItemAsync<LatestPriceDocument>(
                instrumentId,
                new PartitionKey(instrumentId),
                null,
                cancellationToken).ConfigureAwait(false);
        }
        catch (CosmosException exception) when (exception.StatusCode == HttpStatusCode.NotFound)
        {
            return null;
        }
    }

    // The store never reads a written document back, so the service need not send it; the ETag and the request charge
    // still come in the headers [ms-cosmos-dotnet-best-practices]. A new object per call: the SDK owns it meanwhile.
    // [ms-cosmos-dotnet-best-practices]: https://learn.microsoft.com/azure/cosmos-db/best-practice-dotnet
    private static ItemRequestOptions WithoutContent()
    {
        return new ItemRequestOptions { EnableContentResponseOnWrite = false };
    }

    // HTTP 409 when another writer created the document first, HTTP 412 when it replaced it after our read
    private static bool IsLostRace(HttpStatusCode statusCode)
    {
        return statusCode is HttpStatusCode.Conflict or HttpStatusCode.PreconditionFailed;
    }
}
