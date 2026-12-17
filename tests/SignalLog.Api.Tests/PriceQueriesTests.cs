using SignalLog.Api.Core;
using SignalLog.Contracts;

namespace SignalLog.Api.Tests;

public sealed class PriceQueriesTests
{
    private static readonly string[] None = [];

    [Fact]
    public async Task Latest_prices_are_ordered_by_instrument_and_then_price_type()
    {
        FakePriceStore store = new();
        store.AddLatest("NDEX.TFM.2027-02", PriceType.Settle, Ticks.Start, 37m);
        store.AddLatest("NDEX.TFM.2027-02", PriceType.Last, Ticks.Start, 38m);
        store.AddLatest("IFEU.BRN.2027-03", PriceType.Last, Ticks.Start, 64m);

        QueryResult<LatestPricesResponse> result =
            await CreateQueries(store).GetLatestPricesAsync(TestContext.Current.CancellationToken);

        Assert.Equal(
            [
                ("IFEU.BRN.2027-03", PriceType.Last),
                ("NDEX.TFM.2027-02", PriceType.Last),
                ("NDEX.TFM.2027-02", PriceType.Settle),
            ],
            result.Response.Prices.Select(static price => (price.InstrumentId, price.PriceType)));
        Assert.Equal(38m, result.Response.Prices[1].Price);
        Assert.Equal(SourceKind.Replay, result.Response.Prices[1].SourceKind);
        Assert.Equal(2, result.DocumentCount);
    }

    [Fact]
    public async Task An_unknown_instrument_has_no_bars_and_costs_one_read()
    {
        FakePriceStore store = new();

        QueryResult<BarsResponse> result = await GetBarsAsync(store, limit: "10");

        Assert.Empty(result.Response.Bars);
        Assert.Equal(Ticks.InstrumentId, result.Response.InstrumentId);
        Assert.Equal(PriceType.Last, result.Response.PriceType);
        Assert.Empty(store.PartitionsRead);
        Assert.Equal(1, result.RequestCharge);
    }

    [Fact]
    public async Task An_instrument_without_last_trades_has_no_bars()
    {
        FakePriceStore store = new();
        store.AddLatest(Ticks.InstrumentId, PriceType.Settle, Ticks.Start, 37m);

        QueryResult<BarsResponse> result = await GetBarsAsync(store, limit: "10");

        Assert.Empty(result.Response.Bars);
        Assert.Empty(store.PartitionsRead);
    }

    [Fact]
    public async Task Reading_stops_once_the_newest_bars_are_complete()
    {
        FakePriceStore store = new() { PageSize = 6 };
        for (int second = 0; second < 600; second += 10)
        {
            store.AddTick(Ticks.Create(Ticks.Start.AddSeconds(second), 38m + (second / 600m)));
        }

        QueryResult<BarsResponse> result = await GetBarsAsync(store, limit: "2");

        // Ten minutes of six ticks a minute: the two newest minutes and the first tick of the third, in three pages
        Assert.Equal(
            [Ticks.Start.AddMinutes(8), Ticks.Start.AddMinutes(9)],
            result.Response.Bars.Select(static bar => bar.StartUtc));
        Assert.All(result.Response.Bars, static bar => Assert.Equal(6, bar.TickCount));
        Assert.Equal(3, store.PagesRead);
        Assert.Equal(["NDEX.TFM.2027-02|2026-12"], store.PartitionsRead);
        Assert.Equal(1 + 3, result.RequestCharge);
        Assert.False(result.IsTruncated);
    }

    [Fact]
    public async Task Older_months_are_read_while_bars_are_missing_even_across_an_empty_month()
    {
        FakePriceStore store = new();
        store.AddTick(Ticks.Create(new DateTimeOffset(2026, 9, 30, 23, 59, 0, TimeSpan.Zero), 30m));
        store.AddTick(Ticks.Create(new DateTimeOffset(2026, 11, 1, 0, 0, 0, TimeSpan.Zero), 31m));
        store.AddTick(Ticks.Create(Ticks.Start, 38m));

        QueryResult<BarsResponse> result = await GetBarsAsync(store, limit: "10");

        Assert.Equal([30m, 31m, 38m], result.Response.Bars.Select(static bar => bar.Close));
        Assert.Equal(
            [
                "NDEX.TFM.2027-02|2026-12",
                "NDEX.TFM.2027-02|2026-11",
                "NDEX.TFM.2027-02|2026-10",
                "NDEX.TFM.2027-02|2026-09",
            ],
            store.PartitionsRead);
        Assert.Equal(4, result.PartitionCount);
    }

    [Fact]
    public async Task Older_months_are_not_read_when_the_bars_are_complete_at_the_end_of_a_month()
    {
        FakePriceStore store = new();
        store.AddTick(Ticks.Create(new DateTimeOffset(2026, 11, 30, 23, 59, 0, TimeSpan.Zero), 30m));
        store.AddTick(Ticks.Create(new DateTimeOffset(2026, 12, 1, 0, 0, 0, TimeSpan.Zero), 31m));
        store.AddTick(Ticks.Create(Ticks.Start, 38m));

        QueryResult<BarsResponse> result = await GetBarsAsync(store, limit: "2");

        // Both December bars come from the first partition: November cannot add to them
        Assert.Equal([31m, 38m], result.Response.Bars.Select(static bar => bar.Close));
        Assert.Equal(["NDEX.TFM.2027-02|2026-12"], store.PartitionsRead);
    }

    [Fact]
    public async Task No_more_months_are_read_than_the_time_to_live_keeps()
    {
        FakePriceStore store = new();
        store.AddTick(Ticks.Create(new DateTimeOffset(2026, 8, 31, 12, 0, 0, TimeSpan.Zero), 30m));
        store.AddTick(Ticks.Create(Ticks.Start, 38m));

        QueryResult<BarsResponse> result = await GetBarsAsync(store, limit: "10");

        Assert.Equal(PriceQueries.MonthsKept, store.PartitionsRead.Count);
        Assert.Equal(38m, Assert.Single(result.Response.Bars).Close);
    }

    [Fact]
    public async Task A_request_that_reaches_the_most_ticks_drops_its_incomplete_oldest_bar()
    {
        FakePriceStore store = new();
        for (int second = 0; second < 180; second += 10)
        {
            store.AddTick(Ticks.Create(Ticks.Start.AddSeconds(second), 38m));
        }

        QueryResult<BarsResponse> result = await GetBarsAsync(store, limit: "10", maxTicks: 8);

        // Eight ticks newest first: six of minute 2 and two of minute 1, which is incomplete and left out
        Assert.True(result.IsTruncated);
        Assert.Equal(Ticks.Start.AddMinutes(2), Assert.Single(result.Response.Bars).StartUtc);
    }

    [Fact]
    public async Task The_answer_names_the_interval_and_the_bars_follow_it()
    {
        FakePriceStore store = new();
        store.AddTick(Ticks.Create(Ticks.Start.AddMinutes(1), 38m));
        store.AddTick(Ticks.Create(Ticks.Start.AddMinutes(14), 39m));

        QueryResult<BarsResponse> result = await GetBarsAsync(store, interval: "15m");

        Assert.Equal("15m", result.Response.Interval);
        PriceBar bar = Assert.Single(result.Response.Bars);
        Assert.Equal((38m, 39m, 2), (bar.Open, bar.Close, bar.TickCount));
    }

    private static PriceQueries CreateQueries(
        FakePriceStore store,
        int maxTicks = QueryOptions.DefaultMaxTicksPerRequest)
    {
        return new PriceQueries(store, new QueryOptions { MaxTicksPerRequest = maxTicks });
    }

    private static Task<QueryResult<BarsResponse>> GetBarsAsync(
        FakePriceStore store,
        string? interval = null,
        string? limit = null,
        int maxTicks = QueryOptions.DefaultMaxTicksPerRequest)
    {
        BarRequest request = BarRequest.Create(
            Ticks.InstrumentId,
            interval is null ? None : [interval],
            limit is null ? None : [limit]).Request!;

        return CreateQueries(store, maxTicks).GetBarsAsync(request, TestContext.Current.CancellationToken);
    }
}
