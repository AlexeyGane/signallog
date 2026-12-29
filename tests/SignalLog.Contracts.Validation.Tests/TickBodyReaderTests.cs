namespace SignalLog.Contracts.Validation.Tests;

// ADR 0026: a message holds one tick or an envelope of ticks, and a bad tick does not reject its neighbours
public sealed class TickBodyReaderTests
{
    private const string Id = "01a1b54a-366b-7c2e-9a41-5f0e8c2a7b19";
    private const string OtherId = "01a1b54a-366b-7c2e-9a41-5f0e8c2a7b20";
    private const string Euro = "\"EUR\"";

    // Every message before the envelope: the ingress sends this content type, and a message without one is one tick too
    [Theory]
    [InlineData(CloudEventMediaTypes.StructuredJson)]
    [InlineData(null)]
    public void A_single_event_is_one_tick(string? contentType)
    {
        TickBody body = TickBodyReader.Read(Bodies.Utf8(Bodies.Valid), contentType);

        Assert.Equal(Id, Assert.Single(body.Ticks).Id);
        Assert.Empty(body.Errors);
        Assert.Equal(0, body.InvalidTicks);
    }

    [Theory]
    [InlineData(CloudEventMediaTypes.BatchJson)]
    [InlineData("Application/CloudEvents-Batch+JSON; charset=utf-8")]
    public void An_envelope_gives_its_ticks_in_order(string contentType)
    {
        string json = $"[{Bodies.Valid}, {Bodies.Replace(Id, OtherId)}]";

        TickBody body = TickBodyReader.Read(Bodies.Utf8(json), contentType);

        Assert.Equal([Id, OtherId], body.Ticks.Select(static tick => tick.Id));
        Assert.Empty(body.Errors);
    }

    [Fact]
    public void A_bad_tick_is_named_by_its_index_and_the_others_are_read()
    {
        string bad = Bodies.Replace(Euro, "\"euro\"");
        string json = $"[{Bodies.Valid},{bad},{Bodies.Replace(Id, OtherId)},7]";

        TickBody body = TickBodyReader.Read(Bodies.Utf8(json), CloudEventMediaTypes.BatchJson);

        Assert.Equal([Id, OtherId], body.Ticks.Select(static tick => tick.Id));
        Assert.Equal(2, body.InvalidTicks);
        Assert.Contains(body.Errors, static e => e.StartsWith("[1] /data/currency", StringComparison.Ordinal));
        Assert.Contains(body.Errors, static e => e.StartsWith("[3] /", StringComparison.Ordinal));
    }

    [Fact]
    public void An_envelope_reports_a_limited_number_of_errors_and_counts_the_rest()
    {
        const int badTicks = 60;
        string bad = Bodies.Replace(Euro, "\"euro\"");
        string json = $"[{string.Join(',', Enumerable.Repeat(bad, badTicks))}]";

        TickBody body = TickBodyReader.Read(Bodies.Utf8(json), CloudEventMediaTypes.BatchJson);

        Assert.Empty(body.Ticks);
        Assert.Equal(badTicks, body.InvalidTicks);
        Assert.Equal(PriceTickContract.MaxReportedErrors + 1, body.Errors.Count);
        Assert.Equal($"... and {badTicks - PriceTickContract.MaxReportedErrors} more.", body.Errors[^1]);
    }

    [Theory]
    [InlineData("not json", "The envelope is not a JSON array of events")]
    [InlineData("[{\"id\": 1}", "The envelope is not a JSON array of events")]
    [InlineData("{}", "The envelope is not a JSON array of events: the body is a JSON Object.")]
    [InlineData("[]", "The envelope holds no event.")]
    public void A_body_that_is_no_envelope_counts_as_one_invalid_tick(string json, string error)
    {
        TickBody body = TickBodyReader.Read(Bodies.Utf8(json), CloudEventMediaTypes.BatchJson);

        Assert.Empty(body.Ticks);
        Assert.Equal(1, body.InvalidTicks);
        Assert.StartsWith(error, Assert.Single(body.Errors), StringComparison.Ordinal);
    }

    // The content type decides, not the body: an array sent as one event breaks the contract
    [Fact]
    public void An_array_with_the_content_type_of_one_event_is_invalid()
    {
        TickBody body = TickBodyReader.Read(Bodies.Utf8($"[{Bodies.Valid}]"), CloudEventMediaTypes.StructuredJson);

        Assert.Empty(body.Ticks);
        Assert.Equal(1, body.InvalidTicks);
    }
}
