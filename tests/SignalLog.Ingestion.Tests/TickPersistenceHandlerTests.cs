using System.Text;

using SignalLog.Contracts;
using SignalLog.Ingestion.Core;
using SignalLog.Store;

namespace SignalLog.Ingestion.Tests;

public sealed class TickPersistenceHandlerTests
{
    [Fact]
    public async Task A_valid_tick_is_stored_with_its_latest_price()
    {
        FakeTickStore store = new();
        CloudEvent<PriceTickData> tick = Ticks.NewEvent();

        PersistResult result = await HandleAsync(store, Ticks.Serialize(tick));

        Assert.Equal(PersistOutcome.Stored, result.Outcome);
        PriceTickDocument stored = Assert.Single(store.Ticks.Values);
        Assert.Equal(tick.Id, stored.Id);
        Assert.Equal("NDEX.TFM.2027-01|2026-11", stored.Pk);
        Assert.Equal(31.425m, Assert.Single(store.Latest.Values).Prices[PriceType.Last].Price);
    }

    [Fact]
    public async Task A_redelivered_tick_is_a_duplicate_and_stored_once()
    {
        FakeTickStore store = new();
        byte[] body = Ticks.Serialize(Ticks.NewEvent());

        PersistResult first = await HandleAsync(store, body);
        PersistResult second = await HandleAsync(store, body);

        Assert.Equal(PersistOutcome.Stored, first.Outcome);
        Assert.Equal(PersistOutcome.Duplicate, second.Outcome);
        Assert.Single(store.Ticks);
    }

    [Fact]
    public async Task A_duplicate_still_brings_the_latest_price_up_to_date()
    {
        // An earlier delivery stored the tick and stopped before the latest price
        FakeTickStore store = new();
        CloudEvent<PriceTickData> tick = Ticks.NewEvent();
        Assert.True(store.Ticks.TryAdd(tick.Id, PriceTickDocument.From(tick)));

        PersistResult result = await HandleAsync(store, Ticks.Serialize(tick));

        Assert.Equal(PersistOutcome.Duplicate, result.Outcome);
        Assert.Equal(tick.Id, Assert.Single(store.Latest.Values).Prices[PriceType.Last].EventId);
    }

    [Fact]
    public async Task The_contract_sample_with_unknown_fields_is_stored()
    {
        FakeTickStore store = new();

        PersistResult result = await HandleAsync(store, Ticks.Sample("valid-unknown-fields.json"));

        Assert.Equal(PersistOutcome.Stored, result.Outcome);
    }

    [Fact]
    public async Task A_body_that_is_not_json_is_invalid_and_nothing_is_stored()
    {
        FakeTickStore store = new();

        PersistResult result = await HandleAsync(store, Encoding.UTF8.GetBytes("not json"));

        Assert.Equal(PersistOutcome.Invalid, result.Outcome);
        Assert.NotEmpty(result.Errors);
        Assert.Empty(store.Ticks);
        Assert.Empty(store.Latest);
    }

    [Fact]
    public async Task A_tick_that_breaks_the_schema_is_invalid_with_the_reason()
    {
        FakeTickStore store = new();
        byte[] body = Ticks.Serialize(Ticks.NewEvent());
        string json = Encoding.UTF8
            .GetString(body)
            .Replace("\"currency\":\"EUR\"", "\"currency\":\"euro\"", StringComparison.Ordinal);

        PersistResult result = await HandleAsync(store, Encoding.UTF8.GetBytes(json));

        Assert.Equal(PersistOutcome.Invalid, result.Outcome);
        Assert.Contains(result.Errors, static error => error.StartsWith("/data/currency", StringComparison.Ordinal));
        Assert.Empty(store.Ticks);
    }

    private static Task<PersistResult> HandleAsync(FakeTickStore store, byte[] body)
    {
        TickPersistenceHandler handler = new(store);

        return handler.HandleAsync(body, TestContext.Current.CancellationToken);
    }
}
