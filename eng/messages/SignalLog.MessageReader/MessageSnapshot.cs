using Azure.Messaging.ServiceBus;

using SignalLog.Contracts;

namespace SignalLog.MessageReader;

/// <summary>
/// A message as it lay in Service Bus, with its body byte for byte. A file of these can be read again later without
/// Service Bus, also when the message itself is gone.
/// </summary>
public sealed record MessageSnapshot
{
    /// <summary>The number that Service Bus gave the message in the topic.</summary>
    public required long SequenceNumber { get; init; }

    /// <summary>The id that the sender gave the message.</summary>
    public required string MessageId { get; init; }

    /// <summary>When the message reached the topic.</summary>
    public required DateTimeOffset EnqueuedTimeUtc { get; init; }

    /// <summary>How many times the message was delivered.</summary>
    public required int DeliveryCount { get; init; }

    /// <summary>One tick or an envelope, see <see cref="CloudEventMediaTypes"/>.</summary>
    public string? ContentType { get; init; }

    /// <summary>The compression of the body, see <see cref="ContentEncodings"/>; null for none.</summary>
    public string? ContentEncoding { get; init; }

    /// <summary>Why the message was dead-lettered; null for a message that waits.</summary>
    public string? DeadLetterReason { get; init; }

    /// <summary>The description of <see cref="DeadLetterReason"/>.</summary>
    public string? DeadLetterErrorDescription { get; init; }

    /// <summary>The body as sent, compressed or not; Base64 in the file.</summary>
    public required byte[] Body { get; init; }

    /// <summary>The snapshot of <paramref name="message"/>.</summary>
    public static MessageSnapshot From(ServiceBusReceivedMessage message)
    {
        ArgumentNullException.ThrowIfNull(message);

        return new MessageSnapshot
        {
            SequenceNumber = message.SequenceNumber,
            MessageId = message.MessageId,
            EnqueuedTimeUtc = message.EnqueuedTime,
            DeliveryCount = message.DeliveryCount,
            ContentType = message.ContentType,
            ContentEncoding =
                message.ApplicationProperties.GetValueOrDefault(TickMessageProperties.ContentEncoding) as string,
            DeadLetterReason = message.DeadLetterReason,
            DeadLetterErrorDescription = message.DeadLetterErrorDescription,
            Body = message.Body.ToArray(),
        };
    }
}
