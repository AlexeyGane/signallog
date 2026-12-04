using System.Text.Json;

namespace SignalLog.Contracts.Validation.Tests;

// What the ingress and the ingestion refuse and how they explain it (ADR 0008, ADR 0010, ADR 0012)
public sealed class PriceTickContractTests
{
    private const string IdLine = "\"id\": \"01a1b54a-366b-7c2e-9a41-5f0e8c2a7b19\",";

    [Fact]
    public void A_valid_body_is_accepted_with_its_attributes_and_no_errors()
    {
        byte[] body = Bodies.Utf8(Bodies.Valid);

        AcceptedTick? tick = PriceTickContract.Check(body, out IReadOnlyList<string> errors);

        Assert.NotNull(tick);
        Assert.Equal("01a1b54a-366b-7c2e-9a41-5f0e8c2a7b19", tick.Id);
        Assert.Equal(PriceTickEvents.EventType, tick.Type);
        Assert.Empty(errors);
    }

    // RFC 8259 leaves a repeated name to the parser: one consumer could read the first id, another the last
    [Fact]
    public void A_repeated_property_name_is_refused()
    {
        string json = Bodies.Replace(IdLine, IdLine + "\"id\": \"01a1b54a-366b-7c2e-9a41-5f0e8c2a7b20\",");

        AcceptedTick? tick = PriceTickContract.Check(Bodies.Utf8(json), out IReadOnlyList<string> errors);

        Assert.Null(tick);
        string error = Assert.Single(errors);
        Assert.StartsWith("The body is not JSON: Duplicate property 'id'", error, StringComparison.Ordinal);
    }

    // The summary lines of "properties" say only that a child failed; the failed assertions themselves remain,
    // including "required" at the same location as a summary line
    [Fact]
    public void A_refusal_lists_each_failed_assertion_and_no_summary_line()
    {
        string json = Bodies.Replace("\"currency\": \"EUR\",", string.Empty)
            .Replace("\"eventTimeUtc\": \"", "\"eventTimeUtc\": \"x", StringComparison.Ordinal);

        PriceTickContract.Check(Bodies.Utf8(json), out IReadOnlyList<string> errors);

        Assert.Collection(
            errors,
            static error => Assert.StartsWith(
                "/data: Required properties [\"currency\"]", error, StringComparison.Ordinal),
            static error => Assert.StartsWith("/data/eventTimeUtc: ", error, StringComparison.Ordinal));
    }

    [Fact]
    public void Errors_beyond_the_limit_are_counted_in_one_line()
    {
        string json = Bodies.Replace("\"currency\": \"EUR\"", "\"currency\": \"euro\"")
            .Replace("\"unit\": \"MWh\"", "\"unit\": 5", StringComparison.Ordinal);

        PriceTickContract.Check(Bodies.Utf8(json), maxReportedErrors: 1, out IReadOnlyList<string> errors);

        Assert.Collection(
            errors,
            static error => Assert.StartsWith("/data/currency: ", error, StringComparison.Ordinal),
            static error => Assert.Equal("... and 1 more.", error));
    }

    [Fact]
    public void Text_that_is_not_json_is_refused_with_one_error()
    {
        PriceTickContract.Check(Bodies.Utf8("{\"id\":"), out IReadOnlyList<string> errors);

        Assert.StartsWith("The body is not JSON: ", Assert.Single(errors), StringComparison.Ordinal);
    }

    // The schema, the options and the results are shared by every call; concurrent calls must answer as one call does
    [Fact]
    public async Task Concurrent_checks_answer_as_a_single_check()
    {
        byte[] valid = Bodies.Utf8(Bodies.Valid);
        byte[] invalid = Bodies.Utf8(Bodies.Replace("\"currency\": \"EUR\"", "\"currency\": \"euro\""));
        string expectedValid = Answer(valid);
        string expectedInvalid = Answer(invalid);
        CancellationToken cancellationToken = TestContext.Current.CancellationToken;
        ParallelOptions options = new()
        {
            MaxDegreeOfParallelism = Math.Max(4, Environment.ProcessorCount * 2),
            CancellationToken = cancellationToken,
        };
        int mismatches = 0;

        await Parallel.ForAsync(0, 20_000, options, (i, _) =>
        {
            bool isValid = i % 3 != 0;
            string answer = Answer(isValid ? valid : invalid);
            if (answer != (isValid ? expectedValid : expectedInvalid))
            {
                Interlocked.Increment(ref mismatches);
            }

            return ValueTask.CompletedTask;
        });

        Assert.Equal(0, mismatches);
    }

    // The v1 schema may use only "properties" as an applicator, the one keyword whose errors Check drops; another
    // applicator's summary could be the only useful line of a refusal, so adding one must revisit Check
    [Fact]
    public void The_schema_uses_no_applicator_other_than_properties()
    {
        string[] applicators =
        [
            "allOf", "anyOf", "oneOf", "not", "if", "then", "else", "dependentSchemas", "prefixItems", "items",
            "contains", "additionalProperties", "patternProperties", "propertyNames", "unevaluatedItems",
            "unevaluatedProperties",
        ];
        string path = Path.Combine(AppContext.BaseDirectory, "contracts", "schemas", "price-tick", "v1.json");
        using JsonDocument schema = JsonDocument.Parse(File.ReadAllText(path));

        List<string> keywords = [];
        CollectKeywords(schema.RootElement, keywords);

        Assert.DoesNotContain(keywords, applicators.Contains);
        Assert.Contains("properties", keywords);
    }

    private static string Answer(byte[] body)
    {
        AcceptedTick? tick = PriceTickContract.Check(body, out IReadOnlyList<string> errors);

        return $"{tick?.Id}|{string.Join("|", errors)}";
    }

    // The keys of every schema object, except the names under "properties" and "$defs", which are not keywords
    private static void CollectKeywords(JsonElement element, List<string> keywords)
    {
        if (element.ValueKind != JsonValueKind.Object)
        {
            return;
        }

        foreach (JsonProperty property in element.EnumerateObject())
        {
            keywords.Add(property.Name);
            if (property.Name is "properties" or "$defs")
            {
                foreach (JsonProperty named in property.Value.EnumerateObject())
                {
                    CollectKeywords(named.Value, keywords);
                }
            }
            else
            {
                CollectKeywords(property.Value, keywords);
            }
        }
    }
}
