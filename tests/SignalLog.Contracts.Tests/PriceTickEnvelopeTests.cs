using System.Text.Json;

using Json.Schema;

namespace SignalLog.Contracts.Tests;

// The envelope of ADR 0026 as the gateway checks it: a list of events, whatever is in them (ADR 0010, revision 3)
public sealed class PriceTickEnvelopeTests
{
    private static readonly JsonSchema Schema = LoadSchema();

    [Fact]
    public void The_sample_matches_the_schema_and_holds_two_events()
    {
        string sample = File.ReadAllText(ContractsPath("samples/price-tick-envelope/v1/valid-two-ticks.json"));

        CloudEvent<PriceTickData>[]? ticks =
            JsonSerializer.Deserialize<CloudEvent<PriceTickData>[]>(sample, ContractJson.Options);

        Assert.True(IsValid(sample));
        Assert.Equal(2, ticks!.Select(static tick => tick.Id).Distinct().Count());
    }

    [Theory]
    [InlineData("[{}]", true)]
    [InlineData("[{}, {\"price\": \"no tick\"}]", true)]
    [InlineData("[]", false)]
    [InlineData("{}", false)]
    [InlineData("[7]", false)]
    public void Only_the_shape_is_checked(string json, bool valid)
    {
        Assert.Equal(valid, IsValid(json));
    }

    [Fact]
    public void The_answer_names_its_counts_in_camel_case()
    {
        string json = JsonSerializer.Serialize(new PublishTicksResponse(7, 1), ContractJson.Options);

        Assert.Equal("{\"accepted\":7,\"rejected\":1}", json);
    }

    private static bool IsValid(string json)
    {
        using JsonDocument document = JsonDocument.Parse(json);

        return Schema.Evaluate(document.RootElement).IsValid;
    }

    private static JsonSchema LoadSchema()
    {
        using JsonDocument document =
            JsonDocument.Parse(File.ReadAllText(ContractsPath("schemas/price-tick-envelope/v1.json")));

        return JsonSchema.Build(document.RootElement.Clone(), new BuildOptions { SchemaRegistry = new() });
    }

    private static string ContractsPath(string file)
    {
        return Path.Combine([AppContext.BaseDirectory, "contracts", .. file.Split('/')]);
    }
}
