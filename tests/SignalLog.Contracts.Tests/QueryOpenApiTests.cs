using System.Text.Json.Nodes;

namespace SignalLog.Contracts.Tests;

// The OpenAPI document of the Query API (contracts/openapi/query-v1.json), which API Management imports and checks the
// parameters of every request against (AB#83): its routes and parameters must be those that the API serves, so the
// gateway never refuses a request that the API would answer, nor lets through one that the API refuses.
public sealed class QueryOpenApiTests
{
    private const string DocumentPath = "openapi/query-v1.json";
    private const string BarsSchemaPath = "schemas/query/bars/v1.json";

    // API Management calls the backend at its base URL, which ends in /v1, so the paths of the document leave it out
    private const string VersionPrefix = "v1/";

    private static readonly JsonNode Document = ReadJson(DocumentPath);

    [Fact]
    public void Document_is_openapi_3_0_3_which_api_management_supports_in_full()
    {
        Assert.Equal("3.0.3", Document["openapi"]!.GetValue<string>());
    }

    [Fact]
    public void Paths_are_the_routes_of_the_api_and_only_read()
    {
        string[] paths = [.. Document["paths"]!.AsObject().Select(static path => path.Key)];

        Assert.Equal([PathOf(QueryRoutes.LatestPricesV1), PathOf(QueryRoutes.BarsV1)], paths);
        Assert.All(
            Document["paths"]!.AsObject(),
            static path => Assert.Equal(["get"], path.Value!.AsObject().Select(static method => method.Key)));
    }

    [Fact]
    public void Instrument_id_is_the_route_parameter_with_the_pattern_of_the_contract()
    {
        JsonNode parameter = BarsParameter(QueryRoutes.InstrumentIdParameter);
        string schemaPattern = ReadJson(BarsSchemaPath)["properties"]!["instrumentId"]!["pattern"]!.GetValue<string>();

        Assert.Equal("path", parameter["in"]!.GetValue<string>());
        Assert.True(parameter["required"]!.GetValue<bool>());
        Assert.Equal(schemaPattern, parameter["schema"]!["pattern"]!.GetValue<string>());
        Assert.Matches(parameter["schema"]!["pattern"]!.GetValue<string>(), "NDEX.TFM.2027-02");
    }

    [Fact]
    public void Interval_lists_the_intervals_of_the_api_with_its_default()
    {
        JsonNode parameter = BarsParameter(BarParameters.Interval);
        string[] intervals =
            [.. parameter["schema"]!["enum"]!.AsArray().Select(static name => name!.GetValue<string>())];

        Assert.Equal("query", parameter["in"]!.GetValue<string>());
        Assert.False(parameter["required"]!.GetValue<bool>());
        Assert.Equal([BarParameters.OneMinute, BarParameters.FiveMinutes, BarParameters.FifteenMinutes], intervals);
        Assert.Equal(BarParameters.DefaultInterval, parameter["schema"]!["default"]!.GetValue<string>());
    }

    [Fact]
    public void Limit_has_the_bounds_and_the_default_of_the_api()
    {
        JsonNode schema = BarsParameter(BarParameters.Limit)["schema"]!;

        Assert.Equal("integer", schema["type"]!.GetValue<string>());
        Assert.Equal(1, schema["minimum"]!.GetValue<int>());
        Assert.Equal(BarParameters.MaxLimit, schema["maximum"]!.GetValue<int>());
        Assert.Equal(BarParameters.DefaultLimit, schema["default"]!.GetValue<int>());
    }

    [Fact]
    public void Bars_name_no_parameter_that_the_api_does_not_read()
    {
        string[] names =
            [.. BarsOperation()["parameters"]!.AsArray().Select(static p => p!["name"]!.GetValue<string>())];

        Assert.Equal([QueryRoutes.InstrumentIdParameter, BarParameters.Interval, BarParameters.Limit], names);
        Assert.Null(Document["paths"]![PathOf(QueryRoutes.LatestPricesV1)]!["get"]!["parameters"]);
    }

    private static string PathOf(string route)
    {
        Assert.StartsWith(VersionPrefix, route, StringComparison.Ordinal);

        return "/" + route[VersionPrefix.Length..];
    }

    private static JsonNode BarsOperation()
    {
        return Document["paths"]![PathOf(QueryRoutes.BarsV1)]!["get"]!;
    }

    private static JsonNode BarsParameter(string name)
    {
        return BarsOperation()["parameters"]!
            .AsArray()
            .Single(parameter => parameter!["name"]!.GetValue<string>() == name)!;
    }

    // contracts/ is copied next to the test assembly (see the project file)
    private static JsonNode ReadJson(string relativePath)
    {
        return JsonNode.Parse(File.ReadAllText(Path.Combine(AppContext.BaseDirectory, "contracts", relativePath)))!;
    }
}
