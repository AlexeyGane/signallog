namespace SignalLog.Contracts;

/// <summary>
/// Media types of CloudEvents (ADR 0012), in one place, like <see cref="System.Net.Mime.MediaTypeNames"/> in .NET,
/// which has no CloudEvents media type.
/// </summary>
public static class CloudEventMediaTypes
{
    /// <summary>One event in JSON structured mode: the CloudEvents JSON format.</summary>
    public const string StructuredJson = "application/cloudevents+json";
}
