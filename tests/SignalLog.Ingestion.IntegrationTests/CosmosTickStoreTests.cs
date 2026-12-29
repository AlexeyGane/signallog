using Microsoft.Azure.Cosmos;
using Microsoft.Extensions.Time.Testing;

using SignalLog.Contracts;
using SignalLog.Ingestion.Core;
using SignalLog.Store;
using SignalLog.Testing;

namespace SignalLog.Ingestion.IntegrationTests;

// ADR 0008 against a real Cosmos DB: an event id is stored once, and only a newer tick replaces the latest price, also
// when several deliveries race. Each test uses an instrument of its own, so the tests do not see each other's data.
public sealed class CosmosTickStoreTests(CosmosFixture fixture) : IClassFixture<CosmosFixture>
{
    private static readonly DateTimeOffset PricedAt = new(2026, 12, 3, 9, 15, 2, 0, TimeSpan.Zero);

    private const string EnvelopeId = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad";

    private readonly CosmosFixture _fixture = fixture;

    [Fact]
    public async Task A_tick_is_stored_once_and_a_second_add_is_a_duplicate()
    {
        CosmosTickStore store = CreateStore();
        CloudEvent<PriceTickData> tick = NewEvent(NewInstrument(), PricedAt, 31m);
        PriceTickDocument document = PriceTickDocument.From(tick, EnvelopeId);
        CancellationToken cancellationToken = TestContext.Current.CancellationToken;

        bool first = await store.AddAsync(document, cancellationToken);
        bool second = await store.AddAsync(document, cancellationToken);

        Assert.True(first);
        Assert.False(second);
        PriceTickDocument read = await ReadAsync<PriceTickDocument>(CosmosResources.PriceTicks, tick.Id, document.Pk);
        Assert.Equal(31m, read.Price);
        Assert.Equal(PriceType.Last, read.PriceType);
    }

    [Fact]
    public async Task A_group_is_stored_whole_or_not_at_all()
    {
        CosmosTickStore store = CreateStore();
        string instrumentId = NewInstrument();
        CancellationToken cancellationToken = TestContext.Current.CancellationToken;
        PriceTickDocument[] ticks =
        [
            .. Enumerable
                .Range(1, ITickStore.MaxGroupSize)
                .Select(i => NewEvent(instrumentId, PricedAt.AddSeconds(i), i))
                .Select(static tick => PriceTickDocument.From(tick, EnvelopeId)),
        ];

        bool first = await store.TryAddAllAsync(ticks[..^1], cancellationToken);
        bool overlapping = await store.TryAddAllAsync(ticks[^2..], cancellationToken);

        Assert.True(first);
        Assert.False(overlapping);
        Assert.Equal(EnvelopeId, (await store.FindAsync(ticks[0], cancellationToken))?.EnvelopeId);
        Assert.Null(await store.FindAsync(ticks[^1], cancellationToken));
    }

    [Fact]
    public async Task Only_a_newer_tick_replaces_the_latest_price()
    {
        CosmosTickStore store = CreateStore();
        string instrumentId = NewInstrument();
        CancellationToken cancellationToken = TestContext.Current.CancellationToken;

        CloudEvent<PriceTickData> newer = NewEvent(instrumentId, PricedAt.AddSeconds(10), 32m);
        CloudEvent<PriceTickData> older = NewEvent(instrumentId, PricedAt.AddSeconds(5), 30m);

        bool firstApplied = await store.UpdateLatestAsync(
            instrumentId, [NewEvent(instrumentId, PricedAt, 31m)], cancellationToken);
        bool newerApplied = await store.UpdateLatestAsync(instrumentId, [newer], cancellationToken);
        bool olderApplied = await store.UpdateLatestAsync(instrumentId, [older], cancellationToken);

        Assert.True(firstApplied);
        Assert.True(newerApplied);
        Assert.False(olderApplied);
        LatestPriceDocument latest = await ReadLatestAsync(instrumentId);
        Assert.Equal(32m, latest.Prices[PriceType.Last].Price);
    }

    [Fact]
    public async Task Racing_deliveries_leave_the_newest_price()
    {
        CosmosTickStore store = CreateStore();
        string instrumentId = NewInstrument();
        CancellationToken cancellationToken = TestContext.Current.CancellationToken;
        CloudEvent<PriceTickData>[] ticks =
            [.. Enumerable.Range(1, 8).Select(i => NewEvent(instrumentId, PricedAt.AddSeconds(i), i))];

        _ = await Task.WhenAll(
            ticks.Select(tick => store.UpdateLatestAsync(instrumentId, [tick], cancellationToken)));

        LatestPriceDocument latest = await ReadLatestAsync(instrumentId);
        Assert.Equal(8m, latest.Prices[PriceType.Last].Price);
    }

    private CosmosTickStore CreateStore()
    {
        return new CosmosTickStore(_fixture.RequireClient(), CosmosFixture.Database);
    }

    private Task<LatestPriceDocument> ReadLatestAsync(string instrumentId)
    {
        return ReadAsync<LatestPriceDocument>(CosmosResources.LatestPrices, instrumentId, instrumentId);
    }

    private async Task<T> ReadAsync<T>(string container, string id, string partitionKey)
    {
        Container items = _fixture.RequireClient().GetContainer(CosmosFixture.Database, container);
        ItemResponse<T> response = await items.ReadItemAsync<T>(
            id, new PartitionKey(partitionKey), cancellationToken: TestContext.Current.CancellationToken);

        return response.Resource;
    }

    // A product code of its own for each test, from a UUIDv7, so reruns and parallel tests never share an instrument
    private static string NewInstrument()
    {
        string unique = Guid.CreateVersion7(TimeProvider.System.GetUtcNow()).ToString("N")[^12..].ToUpperInvariant();

        return $"TEST.{unique}.2027-01";
    }

    private static CloudEvent<PriceTickData> NewEvent(string instrumentId, DateTimeOffset pricedAt, decimal price)
    {
        PriceTickData data = new()
        {
            InstrumentId = instrumentId,
            Price = price,
            Currency = "EUR",
            Unit = "MWh",
            PriceType = PriceType.Last,
            SourceKind = SourceKind.Replay,
            EventTimeUtc = pricedAt,
        };

        return PriceTickEvents.Create(data, "/adapters/replay", Traces.TraceParent, new FakeTimeProvider(pricedAt));
    }
}
