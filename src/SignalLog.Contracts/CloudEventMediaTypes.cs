namespace SignalLog.Contracts;

/// <summary>
/// Media types of CloudEvents (ADR 0012), in one place, like <see cref="System.Net.Mime.MediaTypeNames"/> in .NET,
/// which has no CloudEvents media type.
/// </summary>
public static class CloudEventMediaTypes
{
    /// <summary>One event in JSON structured mode: the CloudEvents JSON format.</summary>
    public const string StructuredJson = "application/cloudevents+json";

    /// <summary>
    /// Several events in one JSON array, each as in <see cref="StructuredJson"/>: the CloudEvents JSON batch format
    /// [cloudevents-json-format]. A Service Bus message with this content type is an envelope of ticks (ADR 0026).
    /// </summary>
    /// <seealso href="https://github.com/cloudevents/spec/blob/v1.0.2/cloudevents/formats/json-format.md">[cloudevents-json-format]</seealso>
    public const string BatchJson = "application/cloudevents-batch+json";
}
