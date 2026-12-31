using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;

using Microsoft.Extensions.Time.Testing;

using SignalLog.Contracts;

namespace SignalLog.Ingress.Tests;

// Request bodies for the tests: produced by the contract helper, read from contracts/samples, or mutated
internal static class Ticks
{
    public const string TraceParent = "00-4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902b7-01";

    public static CloudEvent<PriceTickData> NewEvent()
    {
        FakeTimeProvider time = new(new DateTimeOffset(2026, 11, 29, 9, 15, 2, 123, TimeSpan.Zero));
        PriceTickData data = new()
        {
            InstrumentId = "NDEX.TFM.2027-01",
            Price = 31.425m,
            Currency = "EUR",
            Unit = "MWh",
            PriceType = PriceType.Last,
            SourceKind = SourceKind.Replay,
            EventTimeUtc = time.GetUtcNow(),
        };

        return PriceTickEvents.Create(data, "/adapters/replay", TraceParent, time);
    }

    public static byte[] Serialize(CloudEvent<PriceTickData> value)
    {
        return JsonSerializer.SerializeToUtf8Bytes(value, ContractJson.Options);
    }

    // The JSON array of the given events, each as it is
    public static byte[] Envelope(params byte[][] events)
    {
        return Encoding.UTF8.GetBytes($"[{string.Join(',', events.Select(Encoding.UTF8.GetString))}]");
    }

    public static byte[] Sample(string contract, string name)
    {
        string path = Path.Combine(AppContext.BaseDirectory, "contracts", "samples", contract, "v1", name);

        return File.ReadAllBytes(path);
    }

    // Replaces (or with a null value removes) one property, addressed as "name" or "data.name"
    public static byte[] Mutate(byte[] json, string path, string? value)
    {
        JsonObject root = JsonNode.Parse(json)!.AsObject();
        string[] parts = path.Split('.');
        JsonObject parent = parts.Length == 1 ? root : root[parts[0]]!.AsObject();
        if (value is null)
        {
            Assert.True(parent.Remove(parts[^1]), path);
        }
        else
        {
            parent[parts[^1]] = JsonNode.Parse(value);
        }

        return Encoding.UTF8.GetBytes(root.ToJsonString());
    }
}
