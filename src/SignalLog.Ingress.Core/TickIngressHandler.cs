using System.Net.Http.Headers;
using System.Text;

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

    /// <summary>Creates the ingress for a sender.</summary>
    public TickIngressHandler(ITickSender sender)
    {
        ArgumentNullException.ThrowIfNull(sender);
        _sender = sender;
    }

    /// <summary>
    /// Checks the request and sends an accepted tick. A failed send throws, so the caller answers HTTP 500 and the
    /// adapter retries; duplicate detection on the topic absorbs the retry (ADR 0009).
    /// </summary>
    /// <param name="contentType">
    /// The <c>Content-Type</c> header, for example <c>application/cloudevents+json; charset=utf-8</c>.
    /// </param>
    /// <param name="body">The request body.</param>
    /// <param name="cancellationToken">Cancels the send.</param>
    public async Task<IngressResult> HandleAsync(
        string? contentType,
        ReadOnlyMemory<byte> body,
        CancellationToken cancellationToken)
    {
        if (!IsCloudEventsJson(contentType))
        {
            return IngressResult.UnsupportedMediaType;
        }

        AcceptedTick? tick = PriceTickContract.Check(body, out IReadOnlyList<string> errors);
        if (tick is null)
        {
            return IngressResult.Invalid(errors);
        }

        await _sender.SendAsync(tick, cancellationToken).ConfigureAwait(false);

        return IngressResult.Accepted(tick);
    }

    private static bool IsCloudEventsJson(string? contentType)
    {
        // Media types and charsets are case-insensitive (RFC 9110); the only accepted media type is one event in
        // CloudEvents JSON structured mode, and a charset other than UTF-8 is refused, JSON is UTF-8 (RFC 8259)
        if (!MediaTypeHeaderValue.TryParse(contentType, out MediaTypeHeaderValue? value))
        {
            return false;
        }

        const StringComparison ignoreCase = StringComparison.OrdinalIgnoreCase;
        string? charSet = value.CharSet?.Trim('"');
        bool isStructuredJson = string.Equals(value.MediaType, CloudEventMediaTypes.StructuredJson, ignoreCase);
        bool isUtf8 = charSet is null || string.Equals(charSet, Encoding.UTF8.WebName, ignoreCase);

        return isStructuredJson && isUtf8;
    }
}
