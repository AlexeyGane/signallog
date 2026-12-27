using System.Net.Http.Json;
using System.Text;
using System.Text.Json;

using SignalLog.Contracts;

namespace SignalLog.Adapters.Core;

/// <summary>
/// Posts the events as one envelope, a CloudEvents JSON batch, to the ingress endpoint behind API Management,
/// <c>/v1/ticks</c> (ADR 0010, ADR 0026), with the <c>traceparent</c> of the run as an HTTP header too, so the requests
/// of the gateway and the ingress join the trace of the run (ADR 0007). In Azure a <see cref="BearerTokenHandler"/> in
/// the client adds the token of the managed identity.
/// </summary>
public sealed class HttpTickPublisher : ITickPublisher
{
    private readonly HttpClient _httpClient;
    private readonly Uri _endpoint;

    /// <summary>Creates the publisher for an absolute endpoint URL.</summary>
    public HttpTickPublisher(HttpClient httpClient, Uri endpoint)
    {
        ArgumentNullException.ThrowIfNull(httpClient);
        ArgumentNullException.ThrowIfNull(endpoint);

        if (!endpoint.IsAbsoluteUri)
        {
            throw new ArgumentException($"The ingress endpoint must be an absolute URL, got '{endpoint}'.", nameof(endpoint));
        }

        _httpClient = httpClient;
        _endpoint = endpoint;
    }

    /// <inheritdoc />
    public async Task<PublishResult> PublishAsync(
        IReadOnlyList<CloudEvent<PriceTickData>> events,
        CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(events);

        if (events.Count == 0)
        {
            return new PublishResult(0, 0);
        }

        string body = JsonSerializer.Serialize(events, ContractJson.Options);
        using HttpRequestMessage request = new(HttpMethod.Post, _endpoint)
        {
            Content = new StringContent(body, Encoding.UTF8, CloudEventMediaTypes.BatchJson),
        };

        // The trace context of the run, which all its events carry [w3c-trace-context]; HttpClient keeps a header that
        // is set already [dotnet-diagnostics-handler]
        // [w3c-trace-context]: https://www.w3.org/TR/trace-context/
        // [dotnet-diagnostics-handler]: https://github.com/dotnet/runtime/blob/8b8da032ef874ebf44900a377e1845eb1b049d2c/src/libraries/System.Net.Http/src/System/Net/Http/DiagnosticsHandler.cs
        _ = request.Headers.TryAddWithoutValidation(CloudEventAttributes.TraceParent, events[0].TraceParent);

        using HttpResponseMessage response = await _httpClient
            .SendAsync(request, cancellationToken)
            .ConfigureAwait(false);
        _ = response.EnsureSuccessStatusCode();

        PublishTicksResponse answer = await response.Content
            .ReadFromJsonAsync<PublishTicksResponse>(ContractJson.Options, cancellationToken)
            .ConfigureAwait(false)
            ?? throw new HttpRequestException("The ingress accepted the envelope without saying how many ticks.");

        return new PublishResult(answer.Accepted, answer.Rejected);
    }
}
