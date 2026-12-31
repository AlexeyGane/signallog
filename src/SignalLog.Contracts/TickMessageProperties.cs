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

    /// <summary>
    /// How many ticks an envelope holds. For people in the portal, who cannot read a compressed body; no code uses it.
    /// </summary>
    public const string TickCount = "tickcount";

    /// <summary>The earliest event time in an envelope, in UTC; for people, as <see cref="TickCount"/>.</summary>
    public const string FirstEventTime = "firsteventtime";

    /// <summary>The latest event time in an envelope, in UTC; for people, as <see cref="TickCount"/>.</summary>
    public const string LastEventTime = "lasteventtime";
}
