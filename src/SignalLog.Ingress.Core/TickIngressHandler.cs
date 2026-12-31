using System.Net.Http.Headers;
using System.Text;

using Microsoft.Extensions.Options;

using SignalLog.Contracts;
using SignalLog.Contracts.Validation;

namespace SignalLog.Ingress.Core;

/// <summary>
/// One request through the ingress (ADR 0010): the media type, the contract, then the send. No business logic and
/// no database access.
/// </summary>
public sealed class TickIngressHandler
{
    private readonly ITickSender _sender;
    private readonly EnvelopeOptions _options;

    /// <summary>Creates the ingress for a sender.</summary>
    public TickIngressHandler(ITickSender sender, IOptions<EnvelopeOptions> options)
    {
        ArgumentNullException.ThrowIfNull(sender);
        ArgumentNullException.ThrowIfNull(options);

        _sender = sender;
        _options = options.Value;
    }

    /// <summary>
    /// Checks the request and sends its ticks: one tick, or an envelope, whose bad ticks do not hold back the good ones
    /// (ADR 0026). A failed send throws, so the caller answers HTTP 500 and nothing is accepted; duplicate detection on
    /// the topic absorbs a retry (ADR 0009).
    /// </summary>
    /// <param name="contentType">
    /// The <c>Content-Type</c> header, for example <c>application/cloudevents+json; charset=utf-8</c>.
    /// </param>
    /// <param name="traceParent">The <c>traceparent</c> header, the trace of an envelope; null without one.</param>
    /// <param name="body">The request body.</param>
    /// <param name="cancellationToken">Cancels the send.</param>
    public async Task<IngressResult> HandleAsync(
        string? contentType,
        string? traceParent,
        ReadOnlyMemory<byte> body,
        CancellationToken cancellationToken)
    {
        switch (GetMediaType(contentType))
        {
            case CloudEventMediaTypes.StructuredJson:
                return await HandleTickAsync(body, cancellationToken).ConfigureAwait(false);

            case CloudEventMediaTypes.BatchJson:
                return await HandleEnvelopeAsync(body, traceParent, cancellationToken).ConfigureAwait(false);

            default:
                return IngressResult.UnsupportedMediaType;
        }
    }

    private async Task<IngressResult> HandleTickAsync(ReadOnlyMemory<byte> body, CancellationToken cancellationToken)
    {
        CheckedTick tick = TickBodyReader.ReadElement(body);
        if (tick.Tick is null)
        {
            return IngressResult.Invalid(isEnvelope: false, tick.Errors);
        }

        await _sender.SendAsync([TickMessages.Create(tick.Json, tick.Tick)], cancellationToken).ConfigureAwait(false);

        return new IngressResult(IngressOutcome.Accepted, IsEnvelope: false, [tick], []);
    }

    private async Task<IngressResult> HandleEnvelopeAsync(
        ReadOnlyMemory<byte> body,
        string? traceParent,
        CancellationToken cancellationToken)
    {
        IReadOnlyList<CheckedTick>? ticks = TickBodyReader.ReadElements(body, out string? error);
        if (ticks is null)
        {
            return IngressResult.Invalid(isEnvelope: true, [error!]);
        }

        await _sender
            .SendAsync(
                TickMessages.CreateEnvelope(body, ticks, traceParent, _options.EnvelopeEncoding),
                cancellationToken)
            .ConfigureAwait(false);

        return new IngressResult(IngressOutcome.Accepted, IsEnvelope: true, ticks, []);
    }

    // One of the two accepted media types, in the spelling of the constant, or null for any other
    private static string? GetMediaType(string? contentType)
    {
        // Media types and charsets are case-insensitive (RFC 9110), and a charset other than UTF-8 is refused, JSON is
        // UTF-8 (RFC 8259)
        if (!MediaTypeHeaderValue.TryParse(contentType, out MediaTypeHeaderValue? value))
        {
            return null;
        }

        const StringComparison ignoreCase = StringComparison.OrdinalIgnoreCase;
        string? charSet = value.CharSet?.Trim('"');
        if (charSet is not null && !string.Equals(charSet, Encoding.UTF8.WebName, ignoreCase))
        {
            return null;
        }

        string[] accepted = [CloudEventMediaTypes.StructuredJson, CloudEventMediaTypes.BatchJson];

        return accepted.FirstOrDefault(mediaType => string.Equals(value.MediaType, mediaType, ignoreCase));
    }
}
