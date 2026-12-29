using System.Diagnostics;
using System.Text;
using System.Text.Json;

using SignalLog.Contracts;
using SignalLog.Contracts.Validation;

namespace SignalLog.MessageReader;

/// <summary>
/// Turns messages into one <see cref="TickRow"/> per tick, with the code that the ingestion reads them with.
/// </summary>
public static class TickRows
{
    // Far above the limit of the ingestion, because a body that was too large for it has to be shown too; only a body
    // that would fill the memory is refused
    private const int MaxBodyBytes = 64 * 1024 * 1024;

    private const string Separator = "; ";

    /// <summary>
    /// The ticks of <paramref name="message"/>; one row with the reason for a body that cannot be read.
    /// </summary>
    public static IEnumerable<TickRow> Create(MessageSnapshot message)
    {
        ArgumentNullException.ThrowIfNull(message);

        ReadOnlyMemory<byte> body;
        try
        {
            body = TickMessageBody.Decompress(message.Body, message.ContentEncoding, MaxBodyBytes);
        }
        catch (InvalidDataException exception)
        {
            return [CreateRow(message, null, null, Convert.ToBase64String(message.Body), exception.Message)];
        }

        string envelopeId = TickMessageBody.ShortenId(TickMessageBody.ComputeId(body.Span));
        try
        {
            using JsonDocument document = JsonDocument.Parse(body);
            JsonElement root = document.RootElement;

            return root.ValueKind == JsonValueKind.Array
                ? [.. root.EnumerateArray().Select((tick, index) => CreateRow(message, envelopeId, index, tick))]
                : [CreateRow(message, envelopeId, null, root)];
        }
        catch (JsonException exception)
        {
            return [CreateRow(message, envelopeId, null, Encoding.UTF8.GetString(body.Span), exception.Message)];
        }
    }

    private static TickRow CreateRow(MessageSnapshot message, string? envelopeId, int? index, JsonElement tick)
    {
        string json = tick.GetRawText();
        _ = PriceTickContract.Check(Encoding.UTF8.GetBytes(json), out IReadOnlyList<string> errors);
        string? error = errors.Count == 0 ? null : string.Join(Separator, errors);
        JsonElement? data = Find(tick, "data");
        string? traceParent = Text(tick, CloudEventAttributes.TraceParent);

        return CreateRow(message, envelopeId, index, json, error) with
        {
            TickId = Text(tick, CloudEventAttributes.Id),
            InstrumentId = Text(data, "instrumentId"),
            EventTimeUtc = Text(data, "eventTimeUtc"),
            Price = Text(data, "price"),
            TraceId = ActivityContext.TryParse(traceParent, null, out ActivityContext context)
                ? context.TraceId.ToHexString()
                : traceParent,
        };
    }

    private static TickRow CreateRow(
        MessageSnapshot message,
        string? envelopeId,
        int? index,
        string body,
        string? error)
    {
        return new TickRow
        {
            Error = error,
            Reason = message.DeadLetterReason,
            ErrorDescription = message.DeadLetterErrorDescription,
            EnvelopeId = envelopeId,
            Index = index,
            EnqueuedTimeUtc = message.EnqueuedTimeUtc.UtcDateTime,
            DeliveryCount = message.DeliveryCount,
            SequenceNumber = message.SequenceNumber,
            MessageId = message.MessageId,
            Body = body,
        };
    }

    private static JsonElement? Find(JsonElement? parent, string name)
    {
        return parent is { ValueKind: JsonValueKind.Object } value && value.TryGetProperty(name, out JsonElement found)
            ? found
            : null;
    }

    // The value as the tick has it, whatever its type: a price that is a string by mistake is what one looks for
    private static string? Text(JsonElement? parent, string name)
    {
        return Find(parent, name)?.ToString();
    }
}
