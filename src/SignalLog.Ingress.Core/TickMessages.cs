using System.Globalization;

using Azure.Messaging.ServiceBus;

using SignalLog.Contracts;
using SignalLog.Contracts.Validation;

namespace SignalLog.Ingress.Core;

/// <summary>Builds the Service Bus messages of a request (ADR 0009, ADR 0010).</summary>
public static class TickMessages
{
    /// <summary>The topic every price tick goes to (ADR 0009).</summary>
    public const string Topic = ServiceBusEntities.PriceTicksTopic;

    // The format of the times in the contract (ADR 0017)
    private const string UtcMilliseconds = "yyyy-MM-dd'T'HH:mm:ss.fff'Z'";

    /// <summary>
    /// One tick: the body unchanged; <c>MessageId</c> is the event id, so duplicate detection removes a retried send;
    /// <c>Subject</c> is the event type, for subscription filters later.
    /// </summary>
    /// <param name="body">The body of the request.</param>
    /// <param name="tick">The tick in it.</param>
    public static ServiceBusMessage Create(ReadOnlyMemory<byte> body, CloudEvent<PriceTickData> tick)
    {
        ArgumentNullException.ThrowIfNull(tick);

        return Create(body, CloudEventMediaTypes.StructuredJson, tick.Id, tick.TraceParent);
    }

    /// <summary>
    /// The good ticks of an envelope in one message, and each bad one in a message of its own. A bad tick stays
    /// uncompressed, so people can read it in the dead-letter queue, where the ingestion puts it with its reason; its
    /// <c>MessageId</c> is the id of the request body and its index. The <c>MessageId</c> of the envelope is the id of
    /// its body before compression. A retried request therefore gives the same ids, and duplicate detection drops them
    /// all.
    /// </summary>
    /// <param name="body">The body of the request.</param>
    /// <param name="ticks">Its ticks, from <see cref="TickBodyReader.ReadElements"/>.</param>
    /// <param name="traceParent">The trace of the send; null for the trace of the first good tick.</param>
    /// <param name="encoding">The compression of the envelope, one of <see cref="ContentEncodings"/>.</param>
    public static IReadOnlyList<ServiceBusMessage> CreateEnvelope(
        ReadOnlyMemory<byte> body,
        IReadOnlyList<CheckedTick> ticks,
        string? traceParent,
        string encoding)
    {
        ArgumentNullException.ThrowIfNull(ticks);

        List<CheckedTick> good = [.. ticks.Where(static tick => tick.Tick is not null)];
        string? trace = traceParent ?? good.FirstOrDefault()?.Tick?.TraceParent;
        List<ServiceBusMessage> messages = new(ticks.Count - good.Count + 1);
        if (good.Count > 0)
        {
            // The body as it came when every tick is good, so its bytes and its id are those of the request
            ReadOnlyMemory<byte> envelope = good.Count == ticks.Count ? body : Join(good);
            messages.Add(CreateEnvelope(envelope, good, trace, encoding));
        }

        string requestId = TickMessageBody.ComputeId(body.Span);
        foreach (CheckedTick bad in ticks.Where(static tick => tick.Tick is null))
        {
            string id = string.Create(CultureInfo.InvariantCulture, $"{requestId}/{bad.Index}");
            messages.Add(Create(bad.Json, CloudEventMediaTypes.StructuredJson, id, trace));
        }

        return messages;
    }

    private static ServiceBusMessage CreateEnvelope(
        ReadOnlyMemory<byte> envelope,
        List<CheckedTick> ticks,
        string? traceParent,
        string encoding)
    {
        ServiceBusMessage message = Create(
            TickMessageBody.Compress(envelope, encoding),
            CloudEventMediaTypes.BatchJson,
            TickMessageBody.ComputeId(envelope.Span),
            traceParent);
        message.ApplicationProperties[TickMessageProperties.ContentEncoding] = encoding;
        message.ApplicationProperties[TickMessageProperties.TickCount] = ticks.Count;
        message.ApplicationProperties[TickMessageProperties.FirstEventTime] =
            FormatTime(ticks.Min(static tick => tick.Tick!.Data.EventTimeUtc));
        message.ApplicationProperties[TickMessageProperties.LastEventTime] =
            FormatTime(ticks.Max(static tick => tick.Tick!.Data.EventTimeUtc));

        return message;
    }

    private static ServiceBusMessage Create(
        ReadOnlyMemory<byte> body,
        string contentType,
        string messageId,
        string? traceParent)
    {
        ServiceBusMessage message = new(BinaryData.FromBytes(body))
        {
            MessageId = messageId,
            ContentType = contentType,
            Subject = PriceTickEvents.EventType,
        };
        if (traceParent is not null)
        {
            message.ApplicationProperties[TickMessageProperties.TraceParent] = traceParent;
        }

        return message;
    }

    // The JSON array of the ticks, each byte for byte as it came
    private static ReadOnlyMemory<byte> Join(List<CheckedTick> ticks)
    {
        using MemoryStream joined = new();
        byte separator = (byte)'[';
        foreach (CheckedTick tick in ticks)
        {
            joined.WriteByte(separator);
            joined.Write(tick.Json.Span);
            separator = (byte)',';
        }

        joined.WriteByte((byte)']');

        return joined.ToArray();
    }

    private static string FormatTime(DateTimeOffset time)
    {
        return time.UtcDateTime.ToString(UtcMilliseconds, CultureInfo.InvariantCulture);
    }
}
