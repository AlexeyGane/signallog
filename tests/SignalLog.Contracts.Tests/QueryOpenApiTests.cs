using System.Text.Json.Nodes;
using System.Text.RegularExpressions;

namespace SignalLog.Contracts.Tests;

// The OpenAPI document of the Query API (contracts/openapi/query-v1.json), which API Management imports and checks the
// parameters of every request against (AB#83): its routes and parameters must be those that the API serves, so the
// gateway never refuses a request that the API would answer, nor lets through one that the API refuses. Two mistakes no
// pattern can name are left to the API, which also answers HTTP 400: the same instrument twice and a day that doesn't
// exist, such as 2026-02-30.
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

        Assert.Equal(
            [PathOf(QueryRoutes.LatestPricesV1), PathOf(QueryRoutes.BarsV1), PathOf(QueryRoutes.BarSeriesV1)],
            paths);
        Assert.All(
            Document["paths"]!.AsObject(),
            static path => Assert.Equal(["get"], path.Value!.AsObject().Select(static method => method.Key)));
    }

    [Fact]
    public void Instrument_id_is_the_route_parameter_with_the_pattern_of_the_contract()
    {
        JsonNode parameter = Parameter(QueryRoutes.BarsV1, QueryRoutes.InstrumentIdParameter);
        string schemaPattern = ReadJson(BarsSchemaPath)["properties"]!["instrumentId"]!["pattern"]!.GetValue<string>();

        Assert.Equal("path", parameter["in"]!.GetValue<string>());
        Assert.True(parameter["required"]!.GetValue<bool>());
        Assert.Equal(schemaPattern, parameter["schema"]!["pattern"]!.GetValue<string>());
        Assert.Matches(parameter["schema"]!["pattern"]!.GetValue<string>(), "NDEX.TFM.2027-02");
    }

    [Fact]
    public void Instrument_ids_are_a_list_of_the_pattern_of_the_contract_as_long_as_the_api_accepts()
    {
        JsonNode parameter = Parameter(QueryRoutes.BarSeriesV1, BarParameters.InstrumentIds);
        string schemaPattern = ReadJson(BarsSchemaPath)["properties"]!["instrumentId"]!["pattern"]!.GetValue<string>();
        string one = schemaPattern.TrimStart('^').TrimEnd('$');
        string more = $"({BarParameters.InstrumentIdSeparator}{one}){{0,{BarParameters.MaxInstruments - 1}}}";

        Assert.Equal("query", parameter["in"]!.GetValue<string>());
        Assert.True(parameter["required"]!.GetValue<bool>());
        Assert.Equal($"^{one}{more}$", parameter["schema"]!["pattern"]!.GetValue<string>());
    }

    [Theory]
    [InlineData("NDEX.TFM.2027-02", true)]
    [InlineData("NDEX.TFM.2027-02,IFEU.BRN.2027-03", true)]
    [InlineData("AAAA.A.2027,AAAA.B.2027,AAAA.C.2027,AAAA.D.2027", true)]
    [InlineData("AAAA.A.2027,AAAA.B.2027,AAAA.C.2027,AAAA.D.2027,AAAA.E.2027", false)]
    [InlineData("NDEX.TFM.2027-02,", false)]
    [InlineData("NDEX.TFM.2027-02, IFEU.BRN.2027-03", false)]
    [InlineData("", false)]
    public void Instrument_ids_match_from_one_to_the_most_instruments(string value, bool isValid)
    {
        JsonNode parameter = Parameter(QueryRoutes.BarSeriesV1, BarParameters.InstrumentIds);

        Assert.Equal(isValid, Regex.IsMatch(value, parameter["schema"]!["pattern"]!.GetValue<string>()));
    }

    [Fact]
    public void Since_is_an_optional_timestamp_of_the_contract()
    {
        JsonNode parameter = Parameter(QueryRoutes.BarSeriesV1, BarParameters.Since);
        string schemaPattern = ReadJson(BarsSchemaPath)["$defs"]!["utcTimestamp"]!["pattern"]!.GetValue<string>();

        Assert.Equal("query", parameter["in"]!.GetValue<string>());
        Assert.False(parameter["required"]!.GetValue<bool>());
        Assert.Equal(schemaPattern, parameter["schema"]!["pattern"]!.GetValue<string>());
    }

    [Theory]
    [InlineData(QueryRoutes.BarsV1)]
    [InlineData(QueryRoutes.BarSeriesV1)]
    public void Interval_lists_the_intervals_of_the_api_with_its_default(string route)
    {
        JsonNode parameter = Parameter(route, BarParameters.Interval);
        string[] intervals =
            [.. parameter["schema"]!["enum"]!.AsArray().Select(static name => name!.GetValue<string>())];

        Assert.Equal("query", parameter["in"]!.GetValue<string>());
        Assert.False(parameter["required"]!.GetValue<bool>());
        Assert.Equal([BarParameters.OneMinute, BarParameters.FiveMinutes, BarParameters.FifteenMinutes], intervals);
        Assert.Equal(BarParameters.DefaultInterval, parameter["schema"]!["default"]!.GetValue<string>());
    }

    [Theory]
    [InlineData(QueryRoutes.BarsV1)]
    [InlineData(QueryRoutes.BarSeriesV1)]
    public void Limit_has_the_bounds_and_the_default_of_the_api(string route)
    {
        JsonNode schema = Parameter(route, BarParameters.Limit)["schema"]!;

        Assert.Equal("integer", schema["type"]!.GetValue<string>());
        Assert.Equal(1, schema["minimum"]!.GetValue<int>());
        Assert.Equal(BarParameters.MaxLimit, schema["maximum"]!.GetValue<int>());
        Assert.Equal(BarParameters.DefaultLimit, schema["default"]!.GetValue<int>());
    }

    [Fact]
    public void Operations_name_no_parameter_that_the_api_does_not_read()
    {
        Assert.Equal(
            [QueryRoutes.InstrumentIdParameter, BarParameters.Interval, BarParameters.Limit],
            ParameterNames(QueryRoutes.BarsV1));
        Assert.Equal(
            [BarParameters.InstrumentIds, BarParameters.Interval, BarParameters.Limit, BarParameters.Since],
            ParameterNames(QueryRoutes.BarSeriesV1));
        Assert.Null(Document["paths"]![PathOf(QueryRoutes.LatestPricesV1)]!["get"]!["parameters"]);
    }

    private static string PathOf(string route)
    {
        Assert.StartsWith(VersionPrefix, route, StringComparison.Ordinal);

        return "/" + route[VersionPrefix.Length..];
    }

    private static JsonArray Parameters(string route)
    {
        return Document["paths"]![PathOf(route)]!["get"]!["parameters"]!.AsArray();
    }

    private static string[] ParameterNames(string route)
    {
        return [.. Parameters(route).Select(static parameter => parameter!["name"]!.GetValue<string>())];
    }

    private static JsonNode Parameter(string route, string name)
    {
        return Parameters(route)
            .Single(parameter => parameter!["name"]!.GetValue<string>() == name)!;
    }

    // contracts/ is copied next to the test assembly (see the project file)
    private static JsonNode ReadJson(string relativePath)
    {
        return JsonNode.Parse(File.ReadAllText(Path.Combine(AppContext.BaseDirectory, "contracts", relativePath)))!;
    }
}
