using SignalLog.Contracts;

namespace SignalLog.Ingress.Core;

/// <summary>How the ingress sends an envelope to Service Bus (ADR 0026), bound to the section <c>Ingress</c>.</summary>
public sealed class EnvelopeOptions
{
    /// <summary>
    /// The compression of an envelope, one of <see cref="ContentEncodings"/>: gzip by default, which makes an envelope
    /// of 20 ticks about ten times smaller; <c>identity</c> keeps it readable in the portal. The ingestion reads both,
    /// so the setting may change at any time.
    /// </summary>
    /// <seealso href="https://alexeygane.github.io/signallog/adr/0009-event-driven-ingestion/#envelopes"/>
    public string EnvelopeEncoding { get; set; } = ContentEncodings.Gzip;

    /// <summary>True when <see cref="EnvelopeEncoding"/> is a known encoding.</summary>
    public bool HasValidEnvelopeEncoding()
    {
        return EnvelopeEncoding is ContentEncodings.Gzip or ContentEncodings.Identity;
    }
}
