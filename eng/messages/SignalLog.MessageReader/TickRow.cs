namespace SignalLog.MessageReader;

/// <summary>
/// One tick of a message, for people: what a table shows, filters and searches. The fields of the tick are read as far
/// as the tick has them, because a tick in the dead-letter queue is often damaged.
/// </summary>
public sealed record TickRow
{
    /// <summary>The event id of the tick.</summary>
    public string? TickId { get; init; }

    /// <summary>The instrument of the tick.</summary>
    public string? InstrumentId { get; init; }

    /// <summary>When the price was made, as the tick says it.</summary>
    public string? EventTimeUtc { get; init; }

    /// <summary>The price, as the tick says it.</summary>
    public string? Price { get; init; }

    /// <summary>The trace of the tick, to find it in the logs.</summary>
    public string? TraceId { get; init; }

    /// <summary>Why the tick itself breaks the contract; null when it is good.</summary>
    public string? Error { get; init; }

    /// <summary>Why the message was dead-lettered.</summary>
    public string? Reason { get; init; }

    /// <summary>The description of <see cref="Reason"/>.</summary>
    public string? ErrorDescription { get; init; }

    /// <summary>The first characters of the id of the message body, as the logs show it.</summary>
    public string? EnvelopeId { get; init; }

    /// <summary>The place of the tick in its envelope, from 0; null for a message with one tick.</summary>
    public int? Index { get; init; }

    /// <summary>When the message reached the topic.</summary>
    public required DateTime EnqueuedTimeUtc { get; init; }

    /// <summary>How many times the message was delivered.</summary>
    public required int DeliveryCount { get; init; }

    /// <summary>The number that Service Bus gave the message.</summary>
    public required long SequenceNumber { get; init; }

    /// <summary>The id of the message.</summary>
    public required string MessageId { get; init; }

    /// <summary>The JSON of the tick, or the text of a body that is no JSON.</summary>
    public required string Body { get; init; }
}
