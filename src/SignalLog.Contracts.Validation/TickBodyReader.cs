using System.Text.Json;

namespace SignalLog.Contracts.Validation;

/// <summary>
/// Reads the ticks of a message body: one event (<see cref="CloudEventMediaTypes.StructuredJson"/>) or an envelope,
/// a JSON array of events (<see cref="CloudEventMediaTypes.BatchJson"/>). Every tick is checked on its own against the
/// contract, so a bad tick does not reject its neighbours (ADR 0026).
/// </summary>
public static class TickBodyReader
{
    private static readonly JsonDocumentOptions Strict = new() { AllowDuplicateProperties = false };

    /// <summary>
    /// The ticks of <paramref name="body"/>, which is not compressed. <paramref name="contentType"/> decides the
    /// format, not the first character of the body: any other content type than the envelope's is read as one event, as
    /// every message was before envelopes existed.
    /// </summary>
    public static TickBody Read(ReadOnlyMemory<byte> body, string? contentType)
    {
        return IsEnvelope(contentType) ? ReadEnvelope(body) : ReadEvent(body);
    }

    private static bool IsEnvelope(string? contentType)
    {
        // The producer is SignalLog itself and sends the bare media type; a parameter such as charset is ignored
        ReadOnlySpan<char> mediaType = contentType.AsSpan();
        int parameters = mediaType.IndexOf(';');
        if (parameters >= 0)
        {
            mediaType = mediaType[..parameters];
        }

        return mediaType.Trim().Equals(CloudEventMediaTypes.BatchJson, StringComparison.OrdinalIgnoreCase);
    }

    /// <summary>A body that holds one event.</summary>
    public static CheckedTick ReadElement(ReadOnlyMemory<byte> body)
    {
        return ReadElement(body, 0);
    }

    private static CheckedTick ReadElement(ReadOnlyMemory<byte> json, int index)
    {
        CloudEvent<PriceTickData>? tick = ReadTick(json, out IReadOnlyList<string> errors);

        return new CheckedTick(index, json, tick, errors);
    }

    private static TickBody ReadEvent(ReadOnlyMemory<byte> body)
    {
        CheckedTick element = ReadElement(body);

        return element.Tick is null ? TickBody.Unreadable(element.Errors) : new TickBody([element.Tick], [], 0);
    }

    /// <summary>
    /// The elements of an envelope, each checked on its own; null, and the reason in <paramref name="error"/>, when
    /// <paramref name="body"/> is no JSON array or an empty one.
    /// </summary>
    public static IReadOnlyList<CheckedTick>? ReadElements(ReadOnlyMemory<byte> body, out string? error)
    {
        List<ReadOnlyMemory<byte>> elements;
        try
        {
            elements = SplitArray(body);
        }
        catch (JsonException exception)
        {
            error = $"The envelope is not a JSON array of events: {exception.Message}";

            return null;
        }

        if (elements.Count == 0)
        {
            error = "The envelope holds no event.";

            return null;
        }

        List<CheckedTick> ticks = new(elements.Count);
        foreach (ReadOnlyMemory<byte> element in elements)
        {
            ticks.Add(ReadElement(element, ticks.Count));
        }

        error = null;

        return ticks;
    }

    private static TickBody ReadEnvelope(ReadOnlyMemory<byte> body)
    {
        IReadOnlyList<CheckedTick>? elements = ReadElements(body, out string? error);
        if (elements is null)
        {
            return TickBody.Unreadable([error!]);
        }

        List<CloudEvent<PriceTickData>> ticks = new(elements.Count);
        List<string> errors = [];
        int unreported = 0;
        foreach (CheckedTick element in elements)
        {
            if (element.Tick is not null)
            {
                ticks.Add(element.Tick);
            }

            foreach (string tickError in element.Errors)
            {
                if (errors.Count < PriceTickContract.MaxReportedErrors)
                {
                    errors.Add($"[{element.Index}] {tickError}");
                }
                else
                {
                    unreported++;
                }
            }
        }

        if (unreported > 0)
        {
            errors.Add($"... and {unreported} more.");
        }

        return new TickBody(ticks, errors, elements.Count - ticks.Count);
    }

    // The bytes of each element as they stand in the body, without a copy: the contract check parses them again and
    // needs exactly what was sent
    private static List<ReadOnlyMemory<byte>> SplitArray(ReadOnlyMemory<byte> body)
    {
        // Parsing the whole first refuses damaged JSON with one reason, instead of one reason per element
        using JsonDocument document = JsonDocument.Parse(body, Strict);
        if (document.RootElement.ValueKind != JsonValueKind.Array)
        {
            throw new JsonException($"the body is a JSON {document.RootElement.ValueKind}.");
        }

        List<ReadOnlyMemory<byte>> elements = new(document.RootElement.GetArrayLength());
        Utf8JsonReader reader = new(body.Span);
        _ = reader.Read();
        while (reader.Read() && reader.TokenType != JsonTokenType.EndArray)
        {
            int start = checked((int)reader.TokenStartIndex);
            reader.Skip();
            elements.Add(body[start..checked((int)reader.BytesConsumed)]);
        }

        return elements;
    }

    private static CloudEvent<PriceTickData>? ReadTick(ReadOnlyMemory<byte> body, out IReadOnlyList<string> errors)
    {
        if (PriceTickContract.Check(body, out errors) is null)
        {
            return null;
        }

        try
        {
            CloudEvent<PriceTickData>? tick =
                JsonSerializer.Deserialize<CloudEvent<PriceTickData>>(body.Span, ContractJson.Options);
            if (tick is null)
            {
                errors = ["The body is the JSON value null."];
            }

            return tick;
        }
        catch (JsonException exception)
        {
            errors = [$"The body matches the schema but cannot be read: {exception.Message}"];

            return null;
        }
    }
}
