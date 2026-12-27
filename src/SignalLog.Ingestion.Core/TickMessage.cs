namespace SignalLog.Ingestion.Core;

/// <summary>One message of the subscription persist, as much of it as the ingestion needs (ADR 0009).</summary>
/// <param name="Body">The body as received, compressed or not.</param>
/// <param name="ContentType">One tick or an envelope, see <see cref="Contracts.CloudEventMediaTypes"/>.</param>
/// <param name="ContentEncoding">
/// The compression of the body, see <see cref="Contracts.ContentEncodings"/>; null for none.
/// </param>
/// <param name="TraceParent">The W3C trace context of the send; null when the message carries none.</param>
public sealed record TickMessage(
    ReadOnlyMemory<byte> Body,
    string? ContentType,
    string? ContentEncoding,
    string? TraceParent);
