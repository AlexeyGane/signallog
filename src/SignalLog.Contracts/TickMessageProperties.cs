namespace SignalLog.Contracts;

/// <summary>
/// Names of the application properties of a message on <see cref="ServiceBusEntities.PriceTicksTopic"/> (ADR 0009), in
/// one place for the producer and the consumers.
/// </summary>
public static class TickMessageProperties
{
    /// <summary>
    /// How the body is compressed, one of <see cref="ContentEncodings"/>; without it the body is not compressed.
    /// </summary>
    public const string ContentEncoding = "contentencoding";

    /// <summary>The W3C trace context of the send, named like the CloudEvents attribute.</summary>
    public const string TraceParent = CloudEventAttributes.TraceParent;
}
