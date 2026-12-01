namespace SignalLog.Contracts;

/// <summary>
/// Names of the CloudEvents attributes that SignalLog uses (ADR 0012), in one place: the JSON property names of
/// <see cref="CloudEvent{TData}"/> and the names the ingress reads from a checked body.
/// </summary>
public static class CloudEventAttributes
{
    /// <summary>The CloudEvents specification version.</summary>
    public const string SpecVersion = "specversion";

    /// <summary>The event id.</summary>
    public const string Id = "id";

    /// <summary>The producer of the event.</summary>
    public const string Source = "source";

    /// <summary>The event type with its version.</summary>
    public const string Type = "type";

    /// <summary>When the producer created the event.</summary>
    public const string Time = "time";

    /// <summary>The media type of the event data.</summary>
    public const string DataContentType = "datacontenttype";

    /// <summary>The JSON Schema of the event data.</summary>
    public const string DataSchema = "dataschema";

    /// <summary>The W3C trace context, from the distributed tracing extension.</summary>
    public const string TraceParent = "traceparent";

    /// <summary>The event data.</summary>
    public const string Data = "data";
}
