using System.Text.Json;
using System.Text.Json.Nodes;

using Json.Schema;

namespace SignalLog.Contracts.Tests;

// The answer of the live demo API (ADR 0024): what the API writes validates against
// contracts/schemas/demo/status/v1.json, the samples validate, broken answers fail, and the OpenAPI document names the
// routes that the API serves.
public sealed class DemoContractTests
{
    private const string SchemaPath = "schemas/demo/status/v1.json";
    private const string OpenApiPath = "openapi/demo-v1.json";
    private const string PriceTickSchemaPath = "schemas/price-tick/v1.json";
    private const string SchemaIdBase = "https://raw.githubusercontent.com/AlexeyGane/signallog/main/contracts/";
    private const string RunningSample = "samples/demo/status/v1/valid-running.json";

    // API Management calls the backend at its base URL, which ends in /v1/demo, so the paths of the document leave it
    // out
    private const string RoutePrefix = "v1/demo/";

    private static readonly JsonSchema Schema = LoadSchema(SchemaPath);

    [Fact]
    public void Schema_id_is_the_raw_url_of_the_file()
    {
        Assert.Equal(SchemaIdBase + SchemaPath, ReadJson(SchemaPath)["$id"]!.GetValue<string>());
    }

    [Fact]
    public void A_written_running_status_validates_and_keeps_utc_z()
    {
        DemoStatusResponse status = new()
        {
            Enabled = true,
            Running = true,
            EndsUtc = new DateTimeOffset(2026, 12, 19, 12, 3, 0, TimeSpan.Zero),
            SecondsLeftToday = 1620,
            AvailableAgainUtc = null,
            IdleAfterSeconds = 300,
        };

        string json = JsonSerializer.Serialize(status, ContractJson.Options);
        JsonNode node = JsonNode.Parse(json)!;

        Assert.True(IsValid(json), json);
        Assert.Equal("2026-12-19T12:03:00.000Z", node["endsUtc"]!.GetValue<string>());
        Assert.Null(node["availableAgainUtc"]);
        Assert.True(node.AsObject().ContainsKey("availableAgainUtc"));
    }

    [Theory]
    [InlineData(RunningSample)]
    [InlineData("samples/demo/status/v1/valid-spent.json")]
    public void Samples_validate_and_read_into_the_contract_type(string sample)
    {
        string json = ReadJson(sample).ToJsonString();

        Assert.True(IsValid(json), sample);
        Assert.NotNull(JsonSerializer.Deserialize<DemoStatusResponse>(json, ContractJson.Options));
    }

    [Theory]
    [InlineData("secondsLeftToday", "-1")]
    [InlineData("secondsLeftToday", "1.5")]
    [InlineData("endsUtc", "\"2026-12-19T15:03:00+03:00\"")]
    [InlineData("running", "\"yes\"")]
    [InlineData("enabled", null)]
    [InlineData("availableAgainUtc", null)]
    public void Broken_answers_fail_schema_validation(string name, string? value)
    {
        JsonObject root = ReadJson(RunningSample).AsObject();
        if (value is null)
        {
            Assert.True(root.Remove(name), name);
        }
        else
        {
            root[name] = JsonNode.Parse(value);
        }

        Assert.False(IsValid(root.ToJsonString()), name);
    }

    [Fact]
    public void The_timestamp_format_matches_the_tick_schema()
    {
        Assert.Equal(
            ReadJson(PriceTickSchemaPath)["$defs"]!["utcTimestamp"]!["pattern"]!.GetValue<string>(),
            ReadJson(SchemaPath)["$defs"]!["utcTimestamp"]!["pattern"]!.GetValue<string>());
    }

    [Fact]
    public void The_openapi_document_names_the_routes_of_the_api_with_their_methods_and_no_parameters()
    {
        JsonNode document = ReadJson(OpenApiPath);
        (string Path, string Method)[] operations =
        [
            .. document["paths"]!.AsObject().SelectMany(static path => path.Value!.AsObject()
                .Select(method => (path.Key, method.Key))),
        ];

        Assert.Equal("3.0.3", document["openapi"]!.GetValue<string>());
        Assert.Equal(
            [
                (PathOf(DemoRoutes.StatusV1), "get"),
                (PathOf(DemoRoutes.StartV1), "post"),
                (PathOf(DemoRoutes.HeartbeatV1), "post"),
            ],
            operations);
        Assert.All(
            document["paths"]!.AsObject(),
            static path => Assert.All(
                path.Value!.AsObject(),
                static method => Assert.Null(method.Value!["parameters"])));
    }

    private static string PathOf(string route)
    {
        Assert.StartsWith(RoutePrefix, route, StringComparison.Ordinal);
        return "/" + route[RoutePrefix.Length..];
    }

    private static bool IsValid(string json)
    {
        using JsonDocument document = JsonDocument.Parse(json);
        return Schema.Evaluate(document.RootElement).IsValid;
    }

    private static JsonSchema LoadSchema(string path)
    {
        using JsonDocument document = JsonDocument.Parse(File.ReadAllText(PathTo(path)));
        return JsonSchema.Build(document.RootElement.Clone(), new BuildOptions { SchemaRegistry = new() });
    }

    private static JsonNode ReadJson(string path)
    {
        return JsonNode.Parse(File.ReadAllText(PathTo(path)))!;
    }

    private static string PathTo(string path)
    {
        return Path.Combine(AppContext.BaseDirectory, "contracts", path);
    }
}
