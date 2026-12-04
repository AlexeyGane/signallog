using Azure.Messaging.ServiceBus;

using SignalLog.Contracts;
using SignalLog.Contracts.Validation;

namespace SignalLog.Ingress.Core;

/// <summary>Builds the Service Bus message for an accepted tick (ADR 0009, ADR 0010).</summary>
public static class TickMessages
{
    /// <summary>The topic every price tick goes to (ADR 0009).</summary>
    public const string Topic = ServiceBusEntities.PriceTicksTopic;

    /// <summary>
    /// The application property that carries the W3C trace context to the consumers, named like the CloudEvents
    /// attribute it is copied from.
    /// </summary>
    public const string TraceParentProperty = CloudEventAttributes.TraceParent;

    /// <summary>
    /// The body unchanged; <c>MessageId</c> is the event id, so duplicate detection removes a retried send;
    /// <c>Subject</c> is the event type, for subscription filters later.
    /// </summary>
    public static ServiceBusMessage Create(AcceptedTick tick)
    {
        ArgumentNullException.ThrowIfNull(tick);

        ServiceBusMessage message = new(BinaryData.FromBytes(tick.Body))
        {
            MessageId = tick.Id,
            ContentType = CloudEventMediaTypes.StructuredJson,
            Subject = tick.Type,
        };
        message.ApplicationProperties[TraceParentProperty] = tick.TraceParent;

        return message;
    }
}
