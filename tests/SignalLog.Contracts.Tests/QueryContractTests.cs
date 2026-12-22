using System.Text.Json;
using System.Text.Json.Nodes;

using Json.Schema;

namespace SignalLog.Contracts.Tests;

// The answers of the Query API (ADR 0024): what the API writes validates against the schemas in contracts/, the
// samples validate, broken answers fail, and the shared formats match those of signallog.price.tick.v1 exactly.
public sealed class QueryContractTests
{
    private const string LatestPricesSchemaPath = "schemas/query/latest-prices/v1.json";
    private const string BarsSchemaPath = "schemas/query/bars/v1.json";
    private const string BarSeriesSchemaPath = "schemas/query/bar-series/v1.json";
    private const string PriceTickSchemaPath = "schemas/price-tick/v1.json";
    private const string SchemaIdBase = "https://raw.githubusercontent.com/AlexeyGane/signallog/main/contracts/";

    private static readonly JsonSchema LatestPricesSchema = LoadSchema(LatestPricesSchemaPath);
    private static readonly JsonSchema BarsSchema = LoadSchema(BarsSchemaPath);
    private static readonly JsonSchema BarSeriesSchema = LoadSchema(BarSeriesSchemaPath);
    private static readonly DateTimeOffset PricedAt = new(2026, 12, 17, 9, 15, 2, 123, TimeSpan.Zero);

    private static readonly LatestPricesResponse LatestPrices = new()
    {
        Prices =
        [
            new InstrumentPrice
            {
                InstrumentId = "NDEX.TFM.2027-02",
                PriceType = PriceType.Last,
                Price = 38.415m,
                Currency = "EUR",
                Unit = "MWh",
                EventTimeUtc = PricedAt,
                SourceKind = SourceKind.Replay,
            },
        ],
    };

    private static readonly BarsResponse Bars = new()
    {
        InstrumentId = "NDEX.TFM.2027-02",
        PriceType = PriceType.Last,
        Interval = BarParameters.FiveMinutes,
        Bars =
        [
            new PriceBar
            {
                StartUtc = new DateTimeOffset(2026, 12, 17, 9, 15, 0, TimeSpan.Zero),
                Open = 38.4m,
                High = 38.415m,
                Low = 38.37m,
                Close = 38.415m,
                TickCount = 3,
                Currency = "EUR",
                Unit = "MWh",
                SourceKinds = [SourceKind.Live, SourceKind.Replay],
            },
        ],
    };

    private static readonly BarSeriesResponse SeriesOfTwo = new()
    {
        PriceType = PriceType.Last,
        Interval = BarParameters.FiveMinutes,
        Series =
        [
            new BarSeries { InstrumentId = "NDEX.TFM.2027-02", IsComplete = false, Bars = Bars.Bars },
            new BarSeries { InstrumentId = "IFEU.BRN.2027-03", IsComplete = true, Bars = [] },
        ],
    };

    [Theory]
    [InlineData(LatestPricesSchemaPath)]
    [InlineData(BarsSchemaPath)]
    [InlineData(BarSeriesSchemaPath)]
    public void Schema_id_is_the_raw_url_of_the_file(string path)
    {
        Assert.Equal(SchemaIdBase + path, ReadJson(path)["$id"]!.GetValue<string>());
    }

    [Fact]
    public void Written_latest_prices_validate_against_the_schema()
    {
        string json = JsonSerializer.Serialize(LatestPrices, ContractJson.Options);

        Assert.True(IsValid(LatestPricesSchema, json), json);
    }

    [Fact]
    public void Written_bars_validate_against_the_schema()
    {
        string json = JsonSerializer.Serialize(Bars, ContractJson.Options);

        Assert.True(IsValid(BarsSchema, json), json);
    }

    [Fact]
    public void Written_bar_series_validate_against_the_schema()
    {
        string json = JsonSerializer.Serialize(SeriesOfTwo, ContractJson.Options);

        Assert.True(IsValid(BarSeriesSchema, json), json);
    }

    [Fact]
    public void Written_bars_keep_decimal_precision_upper_case_enums_and_utc_z()
    {
        JsonNode bars = JsonNode.Parse(JsonSerializer.Serialize(Bars, ContractJson.Options))!;
        JsonNode bar = bars["bars"]![0]!;

        Assert.Equal("LAST", bars["priceType"]!.GetValue<string>());
        Assert.Equal("5m", bars["interval"]!.GetValue<string>());
        Assert.Equal("2026-12-17T09:15:00.000Z", bar["startUtc"]!.GetValue<string>());
        Assert.Equal("38.415", bar["high"]!.ToJsonString());
        Assert.Equal("""["LIVE","REPLAY"]""", bar["sourceKinds"]!.ToJsonString());
    }

    [Theory]
    [InlineData("samples/query/latest-prices/v1/valid-replay.json", LatestPricesSchemaPath)]
    [InlineData("samples/query/bars/v1/valid-replay.json", BarsSchemaPath)]
    [InlineData("samples/query/bar-series/v1/valid-replay.json", BarSeriesSchemaPath)]
    public void Samples_validate_against_the_schema(string sample, string schema)
    {
        Assert.True(IsValid(LoadSchema(schema), ReadJson(sample).ToJsonString()), sample);
    }

    [Fact]
    public void A_bars_sample_reads_into_the_contract_types()
    {
        string json = ReadJson("samples/query/bars/v1/valid-replay.json").ToJsonString();

        BarsResponse? read = JsonSerializer.Deserialize<BarsResponse>(json, ContractJson.Options);

        Assert.NotNull(read);
        Assert.Equal(2, read.Bars.Count);
        Assert.Equal(38.415m, read.Bars[1].Close);
        Assert.Equal([SourceKind.Replay], read.Bars[1].SourceKinds);
    }

    [Theory]
    [InlineData("interval", "\"2m\"")]
    [InlineData("priceType", "\"SETTLE\"")]
    [InlineData("instrumentId", "\"NDEX.TFM.M+1\"")]
    [InlineData("bars.0.tickCount", "0")]
    [InlineData("bars.0.sourceKinds", "[]")]
    [InlineData("bars.0.sourceKinds", "[\"REPLAY\",\"REPLAY\"]")]
    [InlineData("bars.0.startUtc", "\"2026-12-17T10:15:00+01:00\"")]
    [InlineData("bars.0.close", "\"38.415\"")]
    [InlineData("bars.0.open", null)]
    public void Broken_bars_fail_schema_validation(string path, string? value)
    {
        string json = Mutate(ReadJson("samples/query/bars/v1/valid-replay.json"), path, value);

        Assert.False(IsValid(BarsSchema, json), json);
    }

    [Theory]
    [InlineData("interval", "\"2m\"")]
    [InlineData("priceType", "\"SETTLE\"")]
    [InlineData("series", "[]")]
    [InlineData("series.0.instrumentId", "\"NDEX.TFM.M+1\"")]
    [InlineData("series.0.isComplete", null)]
    [InlineData("series.0.bars", null)]
    [InlineData("series.1.bars.0.close", "\"64.5\"")]
    public void Broken_bar_series_fail_schema_validation(string path, string? value)
    {
        string json = Mutate(ReadJson("samples/query/bar-series/v1/valid-replay.json"), path, value);

        Assert.False(IsValid(BarSeriesSchema, json), json);
    }

    [Theory]
    [InlineData("prices.0.sourceKind", "\"SIMULATED\"")]
    [InlineData("prices.0.eventTimeUtc", null)]
    [InlineData("prices.0.price", "\"64.37\"")]
    [InlineData("prices", null)]
    public void Broken_latest_prices_fail_schema_validation(string path, string? value)
    {
        string json = Mutate(ReadJson("samples/query/latest-prices/v1/valid-replay.json"), path, value);

        Assert.False(IsValid(LatestPricesSchema, json), json);
    }

    // The query schemas repeat these formats instead of referring to the tick schema, so that every tool reads each
    // schema on its own; this test keeps the copies equal
    [Theory]
    [InlineData(LatestPricesSchemaPath, "$defs.utcTimestamp.pattern")]
    [InlineData(LatestPricesSchemaPath, "$defs.instrumentPrice.properties.instrumentId.pattern")]
    [InlineData(LatestPricesSchemaPath, "$defs.instrumentPrice.properties.currency.pattern")]
    [InlineData(LatestPricesSchemaPath, "$defs.instrumentPrice.properties.unit.pattern")]
    [InlineData(BarsSchemaPath, "$defs.utcTimestamp.pattern")]
    [InlineData(BarsSchemaPath, "properties.instrumentId.pattern")]
    [InlineData(BarsSchemaPath, "$defs.priceBar.properties.currency.pattern")]
    [InlineData(BarsSchemaPath, "$defs.priceBar.properties.unit.pattern")]
    [InlineData(BarSeriesSchemaPath, "$defs.barSeries.properties.instrumentId.pattern")]
    public void Shared_formats_match_the_tick_schema(string schema, string path)
    {
        string name = path.Split('.')[^2];
        string tickPath = name == "utcTimestamp"
            ? "$defs.utcTimestamp.pattern"
            : $"$defs.priceTick.properties.{name}.pattern";

        Assert.Equal(Select(ReadJson(PriceTickSchemaPath), tickPath), Select(ReadJson(schema), path));
    }

    [Fact]
    public void A_bar_of_a_series_is_the_bar_of_one_instrument()
    {
        JsonNode bars = ReadJson(BarsSchemaPath)["$defs"]!;
        JsonNode series = ReadJson(BarSeriesSchemaPath)["$defs"]!;

        Assert.True(JsonNode.DeepEquals(bars["priceBar"], series["priceBar"]));
        Assert.True(JsonNode.DeepEquals(bars["utcTimestamp"], series["utcTimestamp"]));
    }

    [Theory]
    [InlineData(BarsSchemaPath)]
    [InlineData(BarSeriesSchemaPath)]
    public void The_intervals_of_the_schema_are_the_intervals_of_the_api(string schema)
    {
        string[] schemaIntervals = [.. ReadJson(schema)["properties"]!["interval"]!["enum"]!
            .AsArray()
            .Select(static name => name!.GetValue<string>())];

        Assert.Equal(
            [BarParameters.OneMinute, BarParameters.FiveMinutes, BarParameters.FifteenMinutes],
            schemaIntervals);
        Assert.All(schemaIntervals, static name => Assert.True(BarParameters.TryGetLength(name, out _)));
        Assert.Contains(BarParameters.DefaultInterval, schemaIntervals);
    }

    [Theory]
    [InlineData("1m", 1)]
    [InlineData("5m", 5)]
    [InlineData("15m", 15)]
    public void Interval_names_give_their_length(string name, int minutes)
    {
        Assert.True(BarParameters.TryGetLength(name, out TimeSpan length));
        Assert.Equal(TimeSpan.FromMinutes(minutes), length);
    }

    [Theory]
    [InlineData("1M")]
    [InlineData("1h")]
    [InlineData("")]
    [InlineData(null)]
    public void Other_interval_names_give_no_length(string? name)
    {
        Assert.False(BarParameters.TryGetLength(name, out _));
    }

    [Fact]
    public void Routes_are_relative_and_versioned()
    {
        Assert.Equal("v1/prices/latest", QueryRoutes.LatestPricesV1);
        Assert.Equal("v1/instruments/{instrumentId}/bars", QueryRoutes.BarsV1);
        Assert.Equal("v1/bars", QueryRoutes.BarSeriesV1);
    }

    private static bool IsValid(JsonSchema schema, string json)
    {
        using JsonDocument document = JsonDocument.Parse(json);
        return schema.Evaluate(document.RootElement).IsValid;
    }

    // Follows "a.b.0.c" through objects and arrays
    private static string Select(JsonNode root, string path)
    {
        JsonNode node = root;
        foreach (string part in path.Split('.'))
        {
            node = int.TryParse(part, out int index) ? node[index]! : node[part]!;
        }

        return node.GetValue<string>();
    }

    // Replaces (or with a null value removes) the property at the end of a path like "bars.0.close"
    private static string Mutate(JsonNode root, string path, string? value)
    {
        string[] parts = path.Split('.');
        JsonNode parent = root;
        foreach (string part in parts[..^1])
        {
            parent = int.TryParse(part, out int index) ? parent[index]! : parent[part]!;
        }

        JsonObject owner = parent.AsObject();
        string name = parts[^1];
        if (value is null)
        {
            Assert.True(owner.Remove(name), path);
        }
        else
        {
            owner[name] = JsonNode.Parse(value);
        }

        return root.ToJsonString();
    }

    // contracts/ is copied next to the test assembly (see the project file)
    private static JsonNode ReadJson(string relativePath)
    {
        return JsonNode.Parse(File.ReadAllText(Path.Combine(AppContext.BaseDirectory, "contracts", relativePath)))!;
    }

    private static JsonSchema LoadSchema(string relativePath)
    {
        using JsonDocument document = JsonDocument.Parse(ReadJson(relativePath).ToJsonString());
        return JsonSchema.Build(document.RootElement.Clone(), new BuildOptions { SchemaRegistry = new() });
    }
}
