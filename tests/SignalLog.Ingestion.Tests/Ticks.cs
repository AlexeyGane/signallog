using System.Text.Json;

using Microsoft.Extensions.Time.Testing;

using SignalLog.Contracts;

namespace SignalLog.Ingestion.Tests;

// Ticks for the tests, produced by the contract helper with a fixed clock
internal static class Ticks
{
    public const string TraceParent = "00-4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902b7-01";
    public const string InstrumentId = "NDEX.TFM.2027-01";

    public static readonly DateTimeOffset PricedAt = new(2026, 11, 29, 9, 15, 2, 123, TimeSpan.Zero);

    // The event id is a UUIDv7 of the clock: a later createdAt gives a larger id for the same price time
    public static CloudEvent<PriceTickData> NewEvent(
        DateTimeOffset? eventTimeUtc = null,
        decimal price = 31.425m,
        PriceType priceType = PriceType.Last,
        DateTimeOffset? createdAt = null)
    {
        DateTimeOffset pricedAt = eventTimeUtc ?? PricedAt;
        FakeTimeProvider time = new(createdAt ?? pricedAt);
        PriceTickData data = new()
        {
            InstrumentId = InstrumentId,
            Price = price,
            Currency = "EUR",
            Unit = "MWh",
            PriceType = priceType,
            SourceKind = SourceKind.Replay,
            EventTimeUtc = pricedAt,
        };

        return PriceTickEvents.Create(data, "/adapters/replay", TraceParent, time);
    }

    public static byte[] Serialize(CloudEvent<PriceTickData> value)
    {
        return JsonSerializer.SerializeToUtf8Bytes(value, ContractJson.Options);
    }

    public static byte[] Sample(string name)
    {
        string path = Path.Combine(AppContext.BaseDirectory, "contracts", "samples", "price-tick", "v1", name);

        return File.ReadAllBytes(path);
    }
}
