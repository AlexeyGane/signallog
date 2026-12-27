using System.Text.Json;
using System.Text.Json.Nodes;

using SignalLog.Contracts;
using SignalLog.Ingestion.Core;
using SignalLog.Store;

namespace SignalLog.Ingestion.Tests;

// The documents as Cosmos DB stores them: written with the contract's JSON options (CosmosClients)
public sealed class DocumentJsonTests
{
    private const string EnvelopeId = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad";

    [Fact]
    public void A_tick_document_has_the_id_and_partition_key_properties_of_its_container()
    {
        CloudEvent<PriceTickData> tick = Ticks.NewEvent();

        JsonObject json = JsonSerializer
            .SerializeToNode(PriceTickDocument.From(tick, EnvelopeId), ContractJson.Options)!
            .AsObject();

        Assert.Equal(tick.Id, json["id"]!.GetValue<string>());
        Assert.Equal("NDEX.TFM.2027-01|2026-11", json["pk"]!.GetValue<string>());
        Assert.Equal("LAST", json["priceType"]!.GetValue<string>());
        Assert.Equal("2026-11-29T09:15:02.123Z", json["eventTimeUtc"]!.GetValue<string>());
        Assert.Equal(EnvelopeId, json["envelopeId"]!.GetValue<string>());
    }

    [Fact]
    public void The_partition_key_uses_the_utc_month_of_the_price()
    {
        // 23:30 at -02:00 on 31 December is already January in UTC
        DateTimeOffset lateEvening = new(2026, 12, 31, 23, 30, 0, TimeSpan.FromHours(-2));

        Assert.Equal("NDEX.TFM.2027-01|2027-01", PriceTickDocument.CreatePartitionKey(Ticks.InstrumentId, lateEvening));
    }

    [Fact]
    public void A_latest_price_document_reads_back_with_its_prices_by_kind()
    {
        LatestPriceDocument document = LatestPrices.Apply(null, Ticks.NewEvent())!;

        string json = JsonSerializer.Serialize(document, ContractJson.Options);
        LatestPriceDocument read = JsonSerializer.Deserialize<LatestPriceDocument>(json, ContractJson.Options)!;

        Assert.Contains("\"prices\":{\"LAST\":", json, StringComparison.Ordinal);
        Assert.Contains("\"orderKey\":\"2026-11-29T09:15:02.1230000Z|", json, StringComparison.Ordinal);
        Assert.Equal(document.Prices[PriceType.Last], read.Prices[PriceType.Last]);
    }
}
