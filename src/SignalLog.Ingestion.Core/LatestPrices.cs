using SignalLog.Contracts;
using SignalLog.Store;

namespace SignalLog.Ingestion.Core;

/// <summary>
/// Decides how a tick changes the document of its instrument in <see cref="CosmosResources.LatestPrices"/>. Ticks can
/// arrive late and more than once (ADR 0009), so only a newer tick replaces a price: one with a larger
/// <see cref="TickOrder"/> key, that is a later venue time, and for the same time a larger event id, which as a UUIDv7
/// grows with the time it was created (ADR 0012). The order in which ticks arrive therefore never changes the result.
/// </summary>
public static class LatestPrices
{
    /// <summary>
    /// The document with the newest prices of <paramref name="ticks"/>, all of one instrument, or null when
    /// <paramref name="current"/> already holds these prices or newer ones. The order of the ticks does not matter.
    /// </summary>
    public static LatestPriceDocument? Apply(
        LatestPriceDocument? current,
        IReadOnlyCollection<CloudEvent<PriceTickData>> ticks)
    {
        ArgumentNullException.ThrowIfNull(ticks);

        LatestPriceDocument? updated = null;
        foreach (CloudEvent<PriceTickData> tick in ticks)
        {
            updated = Apply(updated ?? current, tick) ?? updated;
        }

        return updated;
    }

    /// <summary>
    /// The document with the price of <paramref name="tick"/>, or null when <paramref name="current"/> already holds
    /// that price or a newer one.
    /// </summary>
    public static LatestPriceDocument? Apply(LatestPriceDocument? current, CloudEvent<PriceTickData> tick)
    {
        ArgumentNullException.ThrowIfNull(tick);

        PriceTickData data = tick.Data;
        LatestPrice incoming = new()
        {
            Price = data.Price,
            Currency = data.Currency,
            Unit = data.Unit,
            EventTimeUtc = data.EventTimeUtc,
            SourceKind = data.SourceKind,
            EventId = tick.Id,
            OrderKey = TickOrder.CreateKey(data.EventTimeUtc, tick.Id),
        };

        if (current is null)
        {
            return new LatestPriceDocument
            {
                Id = data.InstrumentId,
                InstrumentId = data.InstrumentId,
                Prices = new Dictionary<PriceType, LatestPrice> { [data.PriceType] = incoming },
            };
        }

        bool isNewer = !current.Prices.TryGetValue(data.PriceType, out LatestPrice? stored)
            || string.CompareOrdinal(incoming.OrderKey, stored.OrderKey) > 0;
        if (!isNewer)
        {
            return null;
        }

        Dictionary<PriceType, LatestPrice> prices = new(current.Prices) { [data.PriceType] = incoming };

        return current with { Prices = prices };
    }
}
