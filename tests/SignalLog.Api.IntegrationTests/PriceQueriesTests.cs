using Microsoft.Extensions.Time.Testing;

using SignalLog.Api.Core;
using SignalLog.Contracts;
using SignalLog.Ingestion.Core;
using SignalLog.Store;
using SignalLog.Testing;

namespace SignalLog.Api.IntegrationTests;

// ADR 0024 against a real Cosmos DB: the Query API reads what the ingestion writes. Each test uses an instrument of its
// own in the test database, so the tests do not see each other's data or the data of the local app.
public sealed class PriceQueriesTests(CosmosFixture fixture) : IClassFixture<CosmosFixture>
{
    private const string TraceParent = "00-4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902b7-01";
    private static readonly DateTimeOffset Start = new(2026, 12, 17, 9, 0, 0, TimeSpan.Zero);
    private static readonly string[] None = [];

    private readonly CosmosFixture _fixture = fixture;

    [Fact]
    public async Task Bars_are_built_from_the_stored_last_trades_only()
    {
        string instrumentId = NewInstrument();
        CancellationToken cancellationToken = TestContext.Current.CancellationToken;
        await StoreAsync(instrumentId, PriceType.Last, Start.AddSeconds(10), 38.0m);
        await StoreAsync(instrumentId, PriceType.Last, Start.AddSeconds(20), 38.6m);
        await StoreAsync(instrumentId, PriceType.Last, Start.AddSeconds(30), 37.9m);
        await StoreAsync(instrumentId, PriceType.Last, Start.AddMinutes(1), 38.2m);
        await StoreAsync(instrumentId, PriceType.Settle, Start.AddSeconds(40), 99m);

        QueryResult<BarsResponse> result = await CreateQueries().GetBarsAsync(Request(instrumentId), cancellationToken);

        Assert.Equal(2, result.Response.Bars.Count);
        PriceBar first = result.Response.Bars[0];
        Assert.Equal(Start, first.StartUtc);
        Assert.Equal(
            (38.0m, 38.6m, 37.9m, 37.9m, 3),
            (first.Open, first.High, first.Low, first.Close, first.TickCount));
        Assert.Equal([SourceKind.Replay], first.SourceKinds);
        Assert.Equal(38.2m, result.Response.Bars[1].Close);
        Assert.True(result.RequestCharge > 0);

        // Two bars of the default 120: the request looks for older bars in every month the time to live keeps
        Assert.Equal(PriceQueries.MonthsKept, result.PartitionCount);
    }

    [Fact]
    public async Task Bars_complete_in_the_newest_month_read_only_that_month()
    {
        string instrumentId = NewInstrument();
        await StoreAsync(instrumentId, PriceType.Last, Start, 38m);
        await StoreAsync(instrumentId, PriceType.Last, Start.AddMinutes(1), 39m);
        BarRequest request = BarRequest.Create(instrumentId, None, ["2"]).Request!;

        QueryResult<BarsResponse> result =
            await CreateQueries().GetBarsAsync(request, TestContext.Current.CancellationToken);

        Assert.Equal([38m, 39m], result.Response.Bars.Select(static bar => bar.Close));
        Assert.Equal(1, result.PartitionCount);
    }

    [Fact]
    public async Task Bars_of_an_unknown_instrument_are_empty()
    {
        QueryResult<BarsResponse> result =
            await CreateQueries().GetBarsAsync(Request(NewInstrument()), TestContext.Current.CancellationToken);

        Assert.Empty(result.Response.Bars);
        Assert.Equal(0, result.PartitionCount);
    }

    [Fact]
    public async Task Bars_span_the_months_back_from_the_newest_price()
    {
        string instrumentId = NewInstrument();
        DateTimeOffset november = new(2026, 11, 30, 23, 59, 30, TimeSpan.Zero);
        await StoreAsync(instrumentId, PriceType.Last, november, 30m);
        await StoreAsync(instrumentId, PriceType.Last, Start, 38m);

        QueryResult<BarsResponse> result =
            await CreateQueries().GetBarsAsync(Request(instrumentId), TestContext.Current.CancellationToken);

        Assert.Equal([30m, 38m], result.Response.Bars.Select(static bar => bar.Close));
    }

    [Fact]
    public async Task Series_since_a_time_hold_the_whole_bar_that_contains_it_and_newer_bars()
    {
        string first = NewInstrument();
        string second = NewInstrument();
        await StoreAsync(first, PriceType.Last, Start, 37m);
        await StoreAsync(first, PriceType.Last, Start.AddMinutes(1), 38m);
        await StoreAsync(first, PriceType.Last, Start.AddSeconds(90), 39m);
        await StoreAsync(first, PriceType.Last, Start.AddMinutes(2), 40m);
        await StoreAsync(second, PriceType.Last, Start, 64m);
        BarSeriesRequest request =
            BarSeriesRequest.Create([$"{first},{second}"], None, None, ["2026-12-17T09:01:45.000Z"]).Request!;

        QueryResult<BarSeriesResponse> result =
            await CreateQueries().GetBarSeriesAsync(request, TestContext.Current.CancellationToken);

        BarSeries series = result.Response.Series[0];
        Assert.Equal(first, series.InstrumentId);
        Assert.Equal([(38m, 39m, 2), (40m, 40m, 1)], series.Bars.Select(static b => (b.Open, b.Close, b.TickCount)));
        Assert.True(series.IsComplete);
        Assert.Empty(result.Response.Series[1].Bars);

        // The documents of the two latest prices and three ticks: the filter runs in Cosmos DB
        Assert.Equal(2 + 3, result.DocumentCount);
        Assert.Equal(1, result.PartitionCount);
    }

    [Fact]
    public async Task Month_without_ticks_costs_the_same_whatever_other_instruments_store()
    {
        // Without /pk in the index each tick of any instrument made this read dearer by about 0.02 RU, so the 200 ticks
        // stored between the two reads would add about 4 RU (ADR 0008, revision 3). With it they add nothing
        const double tolerance = 1;
        string partitionKey = PriceTickDocument.CreatePartitionKey(NewInstrument(), Start);
        await StoreHistoryAsync(NewInstrument(), ITickStore.MaxGroupSize);
        double before = await ReadChargeAsync(partitionKey);

        await StoreHistoryAsync(NewInstrument(), ITickStore.MaxGroupSize);
        await StoreHistoryAsync(NewInstrument(), ITickStore.MaxGroupSize);

        double after = await ReadChargeAsync(partitionKey);
        Assert.InRange(after, 0, before + tolerance);
    }

    [Fact]
    public async Task Latest_prices_hold_each_price_type_of_a_stored_instrument()
    {
        string instrumentId = NewInstrument();
        await StoreAsync(instrumentId, PriceType.Last, Start, 38m);
        await StoreAsync(instrumentId, PriceType.Settle, Start.AddSeconds(1), 37m);

        QueryResult<LatestPricesResponse> result =
            await CreateQueries().GetLatestPricesAsync(TestContext.Current.CancellationToken);

        InstrumentPrice[] prices = [.. result.Response.Prices.Where(price => price.InstrumentId == instrumentId)];
        Assert.Equal([PriceType.Last, PriceType.Settle], prices.Select(static price => price.PriceType));
        Assert.Equal(38m, prices[0].Price);
        Assert.Equal(Start, prices[0].EventTimeUtc);
        Assert.True(result.RequestCharge > 0);
    }

    private PriceQueries CreateQueries()
    {
        CosmosPriceStore store = new(_fixture.RequireClient(), CosmosFixture.Database);

        return new PriceQueries(store, new QueryOptions());
    }

    // The request units of reading all last trades of one month of one instrument
    private async Task<double> ReadChargeAsync(string partitionKey)
    {
        CosmosPriceStore store = new(_fixture.RequireClient(), CosmosFixture.Database);
        double requestCharge = 0;
        await foreach (StoreRead<IReadOnlyList<StoredTick>> page in store.ReadTicksNewestFirstAsync(
            partitionKey,
            PriceType.Last,
            oldestTime: null,
            TestContext.Current.CancellationToken))
        {
            Assert.Empty(page.Value);
            requestCharge += page.RequestCharge;
        }

        return requestCharge;
    }

    // Stores last trades of one instrument in the history only, in one batch
    private async Task StoreHistoryAsync(string instrumentId, int count)
    {
        CosmosTickStore store = new(_fixture.RequireClient(), CosmosFixture.Database);
        PriceTickDocument[] ticks = [.. Enumerable.Range(0, count).Select(second => PriceTickDocument.From(
            CreateTick(instrumentId, PriceType.Last, Start.AddSeconds(second), 38m),
            "test"))];

        Assert.True(await store.TryAddAllAsync(ticks, TestContext.Current.CancellationToken));
    }

    private static CloudEvent<PriceTickData> CreateTick(
        string instrumentId,
        PriceType priceType,
        DateTimeOffset pricedAt,
        decimal price)
    {
        PriceTickData data = new()
        {
            InstrumentId = instrumentId,
            Price = price,
            Currency = "EUR",
            Unit = "MWh",
            PriceType = priceType,
            SourceKind = SourceKind.Replay,
            EventTimeUtc = pricedAt,
        };

        return PriceTickEvents.Create(data, "/adapters/replay", TraceParent, new FakeTimeProvider(pricedAt));
    }

    // Stores a tick as the ingestion does: the history and the latest price
    private async Task StoreAsync(string instrumentId, PriceType priceType, DateTimeOffset pricedAt, decimal price)
    {
        CosmosTickStore store = new(_fixture.RequireClient(), CosmosFixture.Database);
        CloudEvent<PriceTickData> tick = CreateTick(instrumentId, priceType, pricedAt, price);
        CancellationToken cancellationToken = TestContext.Current.CancellationToken;

        _ = await store.AddAsync(PriceTickDocument.From(tick, "test"), cancellationToken);
        _ = await store.UpdateLatestAsync(tick.Data.InstrumentId, [tick], cancellationToken);
    }

    private static BarRequest Request(string instrumentId)
    {
        return BarRequest.Create(instrumentId, None, None).Request!;
    }

    // A product code of its own for each test, from a UUIDv7, so reruns and parallel tests never share an instrument
    private static string NewInstrument()
    {
        string unique = Guid.CreateVersion7(TimeProvider.System.GetUtcNow()).ToString("N")[^12..].ToUpperInvariant();

        return $"TEST.{unique}.2027-02";
    }
}
