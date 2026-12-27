using System.Text;

using Azure.Messaging.ServiceBus;

using Microsoft.Extensions.Options;

using SignalLog.Contracts;
using SignalLog.Ingress.Core;

namespace SignalLog.Ingress.Tests;

// The ingress checks the media type and the PriceTick v1 schema, then sends the body unchanged (ADR 0010)
public sealed class TickIngressTests
{
    private const string MediaType = CloudEventMediaTypes.StructuredJson;

    [Fact]
    public async Task A_valid_tick_is_sent_unchanged_and_accepted()
    {
        FakeTickSender sender = new();
        CloudEvent<PriceTickData> tick = Ticks.NewEvent();
        byte[] body = Ticks.Serialize(tick);

        IngressResult result = await HandleAsync(sender, MediaType, body);

        Assert.Equal(IngressOutcome.Accepted, result.Outcome);
        Assert.False(result.IsEnvelope);
        Assert.Equal(tick, Assert.Single(result.Ticks).Tick);
        ServiceBusMessage sent = Assert.Single(sender.Sent);
        Assert.Equal(tick.Id, sent.MessageId);
        Assert.Equal(body, sent.Body.ToArray());
    }

    [Theory]
    [InlineData("valid-ttf-last.json")]
    [InlineData("valid-unknown-fields.json")]
    public async Task The_contract_samples_are_accepted_with_their_unknown_fields(string sample)
    {
        FakeTickSender sender = new();
        byte[] body = Ticks.Sample("price-tick", sample);

        IngressResult result = await HandleAsync(sender, MediaType, body);

        Assert.Equal(IngressOutcome.Accepted, result.Outcome);
        Assert.Equal(body, Assert.Single(sender.Sent).Body.ToArray());
    }

    [Theory]
    [InlineData("application/cloudevents+json; charset=utf-8")]
    [InlineData("Application/CloudEvents+JSON")]
    [InlineData("application/cloudevents+json; charset=\"UTF-8\"")]
    public async Task The_media_type_is_matched_as_http_defines_it(string contentType)
    {
        FakeTickSender sender = new();

        IngressResult result = await HandleAsync(sender, contentType, Ticks.Serialize(Ticks.NewEvent()));

        Assert.Equal(IngressOutcome.Accepted, result.Outcome);
    }

    [Theory]
    [InlineData(null)]
    [InlineData("")]
    [InlineData("application/json")]
    [InlineData("text/plain")]
    [InlineData("application/cloudevents+json; charset=utf-16")]
    [InlineData("application/cloudevents-batch+json; charset=utf-16")]
    public async Task Another_media_type_is_refused_and_nothing_is_sent(string? contentType)
    {
        FakeTickSender sender = new();

        IngressResult result = await HandleAsync(sender, contentType, Ticks.Serialize(Ticks.NewEvent()));

        Assert.Equal(IngressOutcome.UnsupportedMediaType, result.Outcome);
        Assert.Empty(result.Ticks);
        Assert.Empty(sender.Sent);
    }

    [Theory]
    [InlineData("type", "\"signallog.market.status.v1\"")]
    [InlineData("id", "\"not-a-uuid\"")]
    [InlineData("id", "\"01a1b54a-366b-4c2e-9a41-5f0e8c2a7b19\"")]
    [InlineData("traceparent", "\"00-0000\"")]
    [InlineData("traceparent", null)]
    [InlineData("data.instrumentId", "\"TTF\"")]
    [InlineData("data.price", "\"38.415\"")]
    [InlineData("data.eventTimeUtc", "\"2026-11-07T09:15:02+01:00\"")]
    [InlineData("data", null)]
    public async Task A_body_that_breaks_the_schema_is_refused_with_reasons_and_nothing_is_sent(
        string path,
        string? value)
    {
        FakeTickSender sender = new();
        byte[] body = Ticks.Mutate(Ticks.Serialize(Ticks.NewEvent()), path, value);

        IngressResult result = await HandleAsync(sender, MediaType, body);

        Assert.Equal(IngressOutcome.Invalid, result.Outcome);
        Assert.NotEmpty(result.Errors);
        Assert.Empty(result.Ticks);
        Assert.Empty(sender.Sent);
    }

    [Theory]
    [InlineData("")]
    [InlineData("{")]
    [InlineData("[]")]
    [InlineData("null")]
    public async Task A_body_that_is_not_a_json_object_is_refused(string json)
    {
        FakeTickSender sender = new();

        IngressResult result = await HandleAsync(sender, MediaType, Encoding.UTF8.GetBytes(json));

        Assert.Equal(IngressOutcome.Invalid, result.Outcome);
        Assert.NotEmpty(result.Errors);
        Assert.Empty(result.Ticks);
        Assert.Empty(sender.Sent);
    }

    [Fact]
    public async Task The_envelope_sample_is_accepted_as_one_message()
    {
        FakeTickSender sender = new();
        byte[] body = Ticks.Sample("price-tick-envelope", "valid-two-ticks.json");

        IngressResult result = await HandleAsync(sender, CloudEventMediaTypes.BatchJson, body);

        Assert.Equal(IngressOutcome.Accepted, result.Outcome);
        Assert.True(result.IsEnvelope);
        Assert.Equal(2, result.AcceptedTicks);
        Assert.Equal(0, result.RejectedTicks);
        Assert.Single(sender.Sent);
    }

    // ADR 0026: one bad tick does not refuse its neighbours; the ingestion dead-letters it with its reason
    [Fact]
    public async Task A_bad_tick_of_an_envelope_is_sent_apart_and_counted()
    {
        FakeTickSender sender = new();
        byte[] good = Ticks.Serialize(Ticks.NewEvent());
        byte[] bad = Ticks.Mutate(good, "data.price", "\"38.415\"");

        IngressResult result = await HandleAsync(sender, CloudEventMediaTypes.BatchJson, Ticks.Envelope(good, bad));

        Assert.Equal(IngressOutcome.Accepted, result.Outcome);
        Assert.Equal(1, result.AcceptedTicks);
        Assert.Equal(1, result.RejectedTicks);
        Assert.NotEmpty(result.Ticks[1].Errors);
        Assert.Equal(2, sender.Sent.Count);
    }

    [Theory]
    [InlineData("")]
    [InlineData("[{")]
    [InlineData("{}")]
    [InlineData("[]")]
    public async Task A_body_that_is_no_envelope_is_refused_and_nothing_is_sent(string json)
    {
        FakeTickSender sender = new();

        IngressResult result =
            await HandleAsync(sender, CloudEventMediaTypes.BatchJson, Encoding.UTF8.GetBytes(json));

        Assert.Equal(IngressOutcome.Invalid, result.Outcome);
        Assert.True(result.IsEnvelope);
        Assert.Single(result.Errors);
        Assert.Empty(sender.Sent);
    }

    [Theory]
    [InlineData(ContentEncodings.Gzip, true)]
    [InlineData(ContentEncodings.Identity, true)]
    [InlineData("GZIP", false)]
    [InlineData("br", false)]
    public void Only_the_encodings_that_the_ingestion_reads_are_valid(string encoding, bool valid)
    {
        Assert.Equal(valid, new EnvelopeOptions { EnvelopeEncoding = encoding }.HasValidEnvelopeEncoding());
    }

    [Fact]
    public async Task A_failed_send_throws_so_the_adapter_retries()
    {
        FakeTickSender sender = new(new InvalidOperationException("broker unavailable"));

        byte[] body = Ticks.Serialize(Ticks.NewEvent());

        await Assert.ThrowsAsync<InvalidOperationException>(() => HandleAsync(sender, MediaType, body));
    }

    // The handler under test with the cancellation token of the running test
    private static Task<IngressResult> HandleAsync(FakeTickSender sender, string? contentType, byte[] body)
    {
        return new TickIngressHandler(sender, Options.Create(new EnvelopeOptions()))
            .HandleAsync(contentType, Ticks.TraceParent, body, TestContext.Current.CancellationToken);
    }
}
