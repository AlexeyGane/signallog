using System.Net;
using System.Runtime.CompilerServices;
using System.Text.Json;

using Microsoft.Azure.Cosmos;

using SignalLog.Contracts;
using SignalLog.Store;

namespace SignalLog.Api.Core;

/// <summary>
/// The reads of the Query API from Cosmos DB (ADR 0008). The function app's identity holds only the data reader role
/// (ADR 0005), so nothing here can write.
/// </summary>
public sealed class CosmosPriceStore : IPriceStore
{
    // Ticks per page: two hours of one-minute bars of the replay fit in the first page, and a request that has its bars
    // stops reading before the next one
    private const int TicksPerPage = 1_000;

    // One document per instrument: a few dozen at most, read across the partitions in one query
    private const string LatestPricesQuery = "SELECT * FROM c";

    // Only the fields of a bar, newest venue time first. The time is a fixed-width UTC string (ADR 0017), so its text
    // order is its time order; the index on eventTimeUtc serves the ORDER BY (ADR 0008)
    private const string TicksQuery =
        "SELECT c.id, c.price, c.currency, c.unit, c.eventTimeUtc, c.sourceKind FROM c"
        + $" WHERE c.priceType = {PriceTypeParameter}";

    // Only the ticks from a time on: the older ones are neither read nor charged
    private const string OldestTimeFilter = $" AND c.eventTimeUtc >= {OldestTimeParameter}";

    private const string NewestFirst = " ORDER BY c.eventTimeUtc DESC";
    private const string PriceTypeParameter = "@priceType";
    private const string OldestTimeParameter = "@oldestTime";

    private readonly Container _priceTicks;
    private readonly Container _latestPrices;

    /// <summary>Creates the store over the containers of the database <paramref name="databaseName"/>.</summary>
    public CosmosPriceStore(CosmosClient client, string databaseName)
    {
        ArgumentNullException.ThrowIfNull(client);
        ArgumentException.ThrowIfNullOrWhiteSpace(databaseName);

        _priceTicks = client.GetContainer(databaseName, CosmosResources.PriceTicks);
        _latestPrices = client.GetContainer(databaseName, CosmosResources.LatestPrices);
    }

    /// <inheritdoc/>
    public async Task<StoreRead<IReadOnlyList<LatestPriceDocument>>> ReadLatestPricesAsync(
        CancellationToken cancellationToken)
    {
        using FeedIterator<LatestPriceDocument> iterator =
            _latestPrices.GetItemQueryIterator<LatestPriceDocument>(LatestPricesQuery);
        List<LatestPriceDocument> documents = [];
        double requestCharge = 0;
        while (iterator.HasMoreResults)
        {
            FeedResponse<LatestPriceDocument> page =
                await iterator.ReadNextAsync(cancellationToken).ConfigureAwait(false);
            requestCharge += page.RequestCharge;
            documents.AddRange(page);
        }

        return new StoreRead<IReadOnlyList<LatestPriceDocument>>(documents, requestCharge);
    }

    /// <inheritdoc/>
    public async Task<StoreRead<LatestPriceDocument?>> ReadLatestPricesAsync(
        string instrumentId,
        CancellationToken cancellationToken)
    {
        ArgumentException.ThrowIfNullOrWhiteSpace(instrumentId);

        try
        {
            ItemResponse<LatestPriceDocument> response = await _latestPrices.ReadItemAsync<LatestPriceDocument>(
                instrumentId,
                new PartitionKey(instrumentId),
                null,
                cancellationToken).ConfigureAwait(false);

            return new StoreRead<LatestPriceDocument?>(response.Resource, response.RequestCharge);
        }
        catch (CosmosException exception) when (exception.StatusCode == HttpStatusCode.NotFound)
        {
            // An instrument without a price yet: not an error, the answer has no bars
            return new StoreRead<LatestPriceDocument?>(null, exception.RequestCharge);
        }
    }

    /// <inheritdoc/>
    public async IAsyncEnumerable<StoreRead<IReadOnlyList<StoredTick>>> ReadTicksNewestFirstAsync(
        string partitionKey,
        PriceType priceType,
        DateTimeOffset? oldestTime,
        [EnumeratorCancellation] CancellationToken cancellationToken)
    {
        ArgumentException.ThrowIfNullOrWhiteSpace(partitionKey);

        string text = TicksQuery + (oldestTime is null ? string.Empty : OldestTimeFilter) + NewestFirst;
        QueryDefinition query = new QueryDefinition(text).WithParameter(PriceTypeParameter, ToStoredText(priceType));
        if (oldestTime is { } time)
        {
            query = query.WithParameter(OldestTimeParameter, ToStoredText(time));
        }

        QueryRequestOptions options = new()
        {
            PartitionKey = new PartitionKey(partitionKey),
            MaxItemCount = TicksPerPage,
        };

        using FeedIterator<StoredTick> iterator = _priceTicks.GetItemQueryIterator<StoredTick>(
            query,
            requestOptions: options);
        while (iterator.HasMoreResults)
        {
            FeedResponse<StoredTick> page = await iterator.ReadNextAsync(cancellationToken).ConfigureAwait(false);

            yield return new StoreRead<IReadOnlyList<StoredTick>>([.. page], page.RequestCharge);
        }
    }

    // A value as the contract writes it (LAST, 2026-12-17T09:15:00.000Z), so the parameter matches the stored text
    // whatever serializer the SDK uses for parameters
    private static string ToStoredText<T>(T value)
    {
        return JsonSerializer.SerializeToElement(value, ContractJson.Options).GetString()!;
    }
}
