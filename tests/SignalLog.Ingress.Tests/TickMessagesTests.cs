using System.IO.Compression;

using Azure.Messaging.ServiceBus;

using SignalLog.Contracts;
using SignalLog.Contracts.Validation;
using SignalLog.Ingress.Core;

namespace SignalLog.Ingress.Tests;

// The messages of a request: MessageId for duplicate detection (ADR 0009), the trace context, and the envelope (ADR
// 0026)
public sealed class TickMessagesTests
{
    private const string RequestTrace = "00-11111111111111111111111111111111-2222222222222222-01";

    [Fact]
    public void One_tick_carries_the_body_the_id_the_type_and_the_trace_context()
    {
        CloudEvent<PriceTickData> tick = Ticks.NewEvent();
        byte[] body = Ticks.Serialize(tick);

        ServiceBusMessage message = TickMessages.Create(body, tick);

        Assert.Equal(body, message.Body.ToArray());
        Assert.Equal(tick.Id, message.MessageId);
        Assert.Equal(CloudEventMediaTypes.StructuredJson, message.ContentType);
        Assert.Equal(PriceTickEvents.EventType, message.Subject);
        Assert.Equal(Ticks.TraceParent, message.ApplicationProperties[TickMessageProperties.TraceParent]);
        Assert.False(message.ApplicationProperties.ContainsKey(TickMessageProperties.ContentEncoding));
    }

    [Fact]
    public void A_good_envelope_is_one_compressed_message_that_people_can_tell_apart()
    {
        byte[] body = Ticks.Sample("price-tick-envelope", "valid-two-ticks.json");

        ServiceBusMessage message = Assert.Single(CreateEnvelope(body, ContentEncodings.Gzip));

        Assert.Equal(body, Decompress(message));
        Assert.Equal(TickMessageBody.ComputeId(body), message.MessageId);
        Assert.Equal(CloudEventMediaTypes.BatchJson, message.ContentType);
        Assert.Equal(PriceTickEvents.EventType, message.Subject);
        Assert.Equal(RequestTrace, message.ApplicationProperties[TickMessageProperties.TraceParent]);
        Assert.Equal(ContentEncodings.Gzip, message.ApplicationProperties[TickMessageProperties.ContentEncoding]);
        Assert.Equal(2, message.ApplicationProperties[TickMessageProperties.TickCount]);
        Assert.Equal(
            "2026-11-07T09:15:02.000Z",
            message.ApplicationProperties[TickMessageProperties.FirstEventTime]);
        Assert.Equal(
            "2026-11-07T09:15:02.000Z",
            message.ApplicationProperties[TickMessageProperties.LastEventTime]);
    }

    // The id is that of the body before compression, so the setting can change between two sends of one envelope
    [Fact]
    public void An_uncompressed_envelope_is_readable_and_has_the_same_id()
    {
        byte[] body = Ticks.Sample("price-tick-envelope", "valid-two-ticks.json");

        ServiceBusMessage plain = Assert.Single(CreateEnvelope(body, ContentEncodings.Identity));
        ServiceBusMessage zipped = Assert.Single(CreateEnvelope(body, ContentEncodings.Gzip));

        Assert.Equal(body, plain.Body.ToArray());
        Assert.Equal(zipped.MessageId, plain.MessageId);
    }

    [Fact]
    public void A_bad_tick_gets_a_readable_message_of_its_own()
    {
        byte[] good = Ticks.Serialize(Ticks.NewEvent());
        byte[] bad = Ticks.Mutate(good, "data.price", "\"38.415\"");
        byte[] body = Ticks.Envelope(good, bad, good);

        IReadOnlyList<ServiceBusMessage> messages = CreateEnvelope(body, ContentEncodings.Gzip);

        Assert.Equal(2, messages.Count);
        byte[] envelope = Ticks.Envelope(good, good);
        Assert.Equal(envelope, Decompress(messages[0]));
        Assert.Equal(TickMessageBody.ComputeId(envelope), messages[0].MessageId);
        Assert.Equal(2, messages[0].ApplicationProperties[TickMessageProperties.TickCount]);

        Assert.Equal(bad, messages[1].Body.ToArray());
        Assert.Equal($"{TickMessageBody.ComputeId(body)}/1", messages[1].MessageId);
        Assert.Equal(CloudEventMediaTypes.StructuredJson, messages[1].ContentType);
        Assert.False(messages[1].ApplicationProperties.ContainsKey(TickMessageProperties.ContentEncoding));
    }

    [Fact]
    public void Only_bad_ticks_make_no_envelope()
    {
        byte[] bad = Ticks.Mutate(Ticks.Serialize(Ticks.NewEvent()), "data", null);

        IReadOnlyList<ServiceBusMessage> messages = CreateEnvelope(Ticks.Envelope(bad, bad), ContentEncodings.Gzip);

        Assert.Equal(2, messages.Count);
        Assert.Equal(2, messages.Select(static message => message.MessageId).Distinct().Count());
        Assert.All(messages, message => Assert.Equal(bad, message.Body.ToArray()));
    }

    // Duplicate detection drops a retried request only when every message of it has the id of the first time
    [Fact]
    public void A_retried_request_gives_the_same_ids()
    {
        byte[] good = Ticks.Serialize(Ticks.NewEvent());
        byte[] body = Ticks.Envelope(good, Ticks.Mutate(good, "data", null));

        IEnumerable<string> first = CreateEnvelope(body, ContentEncodings.Gzip).Select(static m => m.MessageId);
        IEnumerable<string> second = CreateEnvelope(body, ContentEncodings.Gzip).Select(static m => m.MessageId);

        Assert.Equal(first, second);
    }

    [Fact]
    public void Without_a_trace_header_the_envelope_takes_the_trace_of_its_first_tick()
    {
        byte[] body = Ticks.Envelope(Ticks.Serialize(Ticks.NewEvent()));
        IReadOnlyList<CheckedTick> ticks = TickBodyReader.ReadElements(body, out _)!;

        ServiceBusMessage message =
            Assert.Single(TickMessages.CreateEnvelope(body, ticks, null, ContentEncodings.Identity));

        Assert.Equal(Ticks.TraceParent, message.ApplicationProperties[TickMessageProperties.TraceParent]);
    }

    [Fact]
    public void Price_ticks_go_to_the_topic_of_adr_0009()
    {
        Assert.Equal("price-ticks", TickMessages.Topic);
    }

    private static IReadOnlyList<ServiceBusMessage> CreateEnvelope(byte[] body, string encoding)
    {
        IReadOnlyList<CheckedTick>? ticks = TickBodyReader.ReadElements(body, out string? error);
        Assert.Null(error);

        return TickMessages.CreateEnvelope(body, ticks!, RequestTrace, encoding);
    }

    private static byte[] Decompress(ServiceBusMessage message)
    {
        using GZipStream zipped = new(message.Body.ToStream(), CompressionMode.Decompress);
        using MemoryStream plain = new();
        zipped.CopyTo(plain);

        return plain.ToArray();
    }
}
