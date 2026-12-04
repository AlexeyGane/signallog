using System.Text.Json;

namespace SignalLog.Contracts.Tests;

// ADR 0012: a consumer reads a property name only as the schema spells it, and never resolves a repeated name
public sealed class ContractJsonTests
{
    private const string IdLine = "\"id\": \"01a1b54a-366b-7c2e-9a41-5f0e8c2a7b19\",";
    private const string OtherId = "01a1b54a-366b-7c2e-9a41-5f0e8c2a7b20";

    [Fact]
    public void A_repeated_property_name_is_refused()
    {
        string json = SampleWith($"\"id\": \"{OtherId}\",");

        Assert.Throws<JsonException>(() => Read(json));
    }

    // The schema treats "Id" as an unknown field; read case-insensitively it would replace the id
    [Fact]
    public void A_name_in_another_case_is_an_unknown_field()
    {
        string json = SampleWith($"\"Id\": \"{OtherId}\",");

        CloudEvent<PriceTickData>? tick = Read(json);

        Assert.Equal("01a1b54a-366b-7c2e-9a41-5f0e8c2a7b19", tick!.Id);
    }

    private static CloudEvent<PriceTickData>? Read(string json)
    {
        return JsonSerializer.Deserialize<CloudEvent<PriceTickData>>(json, ContractJson.Options);
    }

    // The valid sample with one more line after its id
    private static string SampleWith(string line)
    {
        string path = Path.Combine(
            AppContext.BaseDirectory, "contracts", "samples", "price-tick", "v1", "valid-ttf-last.json");
        string json = File.ReadAllText(path);
        Assert.Contains(IdLine, json, StringComparison.Ordinal);

        return json.Replace(IdLine, IdLine + line, StringComparison.Ordinal);
    }
}
