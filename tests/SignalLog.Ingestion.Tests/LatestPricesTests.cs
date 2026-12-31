using SignalLog.Contracts;
using SignalLog.Ingestion.Core;
using SignalLog.Store;

namespace SignalLog.Ingestion.Tests;

public sealed class LatestPricesTests
{
    [Fact]
    public void The_first_tick_of_an_instrument_creates_its_document()
    {
        CloudEvent<PriceTickData> tick = Ticks.NewEvent();

        LatestPriceDocument document = LatestPrices.Apply(null, tick)!;

        Assert.Equal(Ticks.InstrumentId, document.Id);
        Assert.Equal(Ticks.InstrumentId, document.InstrumentId);
        Assert.Equal(tick.Id, Assert.Single(document.Prices).Value.EventId);
    }

    [Fact]
    public void A_newer_tick_replaces_the_price()
    {
        LatestPriceDocument current = LatestPrices.Apply(null, Ticks.NewEvent())!;
        CloudEvent<PriceTickData> newer = Ticks.NewEvent(Ticks.PricedAt.AddSeconds(10), 32m);

        LatestPriceDocument updated = LatestPrices.Apply(current, newer)!;

        Assert.Equal(32m, updated.Prices[PriceType.Last].Price);
    }

    [Fact]
    public void An_older_tick_that_arrives_late_changes_nothing()
    {
        LatestPriceDocument current = LatestPrices.Apply(null, Ticks.NewEvent())!;
        CloudEvent<PriceTickData> older = Ticks.NewEvent(Ticks.PricedAt.AddSeconds(-10), 30m);

        Assert.Null(LatestPrices.Apply(current, older));
    }

    // All ticks of one run of the ingestion, in any order (ADR 0026)
    [Fact]
    public void Of_several_ticks_the_newest_of_each_price_type_counts()
    {
        LatestPriceDocument current = LatestPrices.Apply(null, Ticks.NewEvent())!;
        CloudEvent<PriceTickData>[] ticks =
        [
            Ticks.NewEvent(Ticks.PricedAt.AddSeconds(2), 33m),
            Ticks.NewEvent(Ticks.PricedAt.AddSeconds(1), 32m),
            Ticks.NewEvent(Ticks.PricedAt.AddSeconds(-1), 30m, PriceType.Settle),
        ];

        LatestPriceDocument updated = LatestPrices.Apply(current, ticks)!;

        Assert.Equal(33m, updated.Prices[PriceType.Last].Price);
        Assert.Equal(30m, updated.Prices[PriceType.Settle].Price);
        Assert.Null(LatestPrices.Apply(updated, ticks));
    }

    [Fact]
    public void The_same_tick_again_changes_nothing()
    {
        CloudEvent<PriceTickData> tick = Ticks.NewEvent();
        LatestPriceDocument current = LatestPrices.Apply(null, tick)!;

        Assert.Null(LatestPrices.Apply(current, tick));
    }

    [Fact]
    public void For_the_same_time_the_larger_event_id_wins_in_any_order()
    {
        CloudEvent<PriceTickData> first = Ticks.NewEvent(price: 31m);
        CloudEvent<PriceTickData> second = Ticks.NewEvent(price: 32m, createdAt: Ticks.PricedAt.AddMilliseconds(1));

        LatestPriceDocument inOrder = LatestPrices.Apply(LatestPrices.Apply(null, first), second)!;
        LatestPriceDocument startWithSecond = LatestPrices.Apply(null, second)!;

        Assert.True(string.CompareOrdinal(second.Id, first.Id) > 0);
        Assert.Equal(32m, inOrder.Prices[PriceType.Last].Price);
        Assert.Null(LatestPrices.Apply(startWithSecond, first));
    }

    [Fact]
    public void Each_kind_of_price_is_kept_separately()
    {
        LatestPriceDocument current = LatestPrices.Apply(null, Ticks.NewEvent(price: 31m))!;
        CloudEvent<PriceTickData> settle = Ticks.NewEvent(Ticks.PricedAt.AddSeconds(-60), 30m, PriceType.Settle);

        LatestPriceDocument updated = LatestPrices.Apply(current, settle)!;

        Assert.Equal(31m, updated.Prices[PriceType.Last].Price);
        Assert.Equal(30m, updated.Prices[PriceType.Settle].Price);
    }
}
