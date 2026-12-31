using System.Net;
using System.Net.Http.Json;
using System.Text.Json;

using Microsoft.Extensions.Time.Testing;

using SignalLog.Adapters.Core;
using SignalLog.Contracts;

namespace SignalLog.Adapters.Tests;

// The publisher posts its events in one envelope, a CloudEvents JSON batch, to /v1/ticks (ADR 0010, ADR 0026)
public sealed class HttpTickPublisherTests
{
    private static readonly Uri Endpoint = new("https://gateway.example/v1/ticks");
    private const string TraceParent = "00-4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902b7-01";

    [Fact]
    public async Task Posts_the_events_in_one_envelope_with_the_trace_of_the_run_as_a_header()
    {
        using RecordingHandler handler = new(HttpStatusCode.Accepted, new PublishTicksResponse(2, 0));
        using HttpClient client = new(handler);
        IReadOnlyList<CloudEvent<PriceTickData>> events = await NewEventsAsync();

        PublishResult result = await new HttpTickPublisher(client, Endpoint)
            .PublishAsync(events, TestContext.Current.CancellationToken);

        RecordedRequest request = Assert.Single(handler.Requests);
        Assert.Equal(HttpMethod.Post, request.Method);
        Assert.Equal(Endpoint, request.Uri);
        Assert.Equal(CloudEventMediaTypes.BatchJson, request.MediaType);
        Assert.Equal(TraceParent, request.TraceParent);
        Assert.Equal(
            events,
            JsonSerializer.Deserialize<CloudEvent<PriceTickData>[]>(request.Body, ContractJson.Options));
        Assert.Equal(new PublishResult(2, 0), result);
    }

    // The ingress took the envelope and sent the bad tick to the dead-letter queue: a retry would not help
    [Fact]
    public async Task A_rejected_tick_is_counted_and_does_not_throw()
    {
        using RecordingHandler handler = new(HttpStatusCode.Accepted, new PublishTicksResponse(1, 1));
        using HttpClient client = new(handler);

        PublishResult result = await new HttpTickPublisher(client, Endpoint)
            .PublishAsync(await NewEventsAsync(), TestContext.Current.CancellationToken);

        Assert.Equal(new PublishResult(1, 1), result);
    }

    [Fact]
    public async Task No_events_send_nothing()
    {
        using RecordingHandler handler = new(HttpStatusCode.Accepted);
        using HttpClient client = new(handler);

        PublishResult result = await new HttpTickPublisher(client, Endpoint)
            .PublishAsync([], TestContext.Current.CancellationToken);

        Assert.Equal(new PublishResult(0, 0), result);
        Assert.Empty(handler.Requests);
    }

    [Fact]
    public async Task A_refused_envelope_throws()
    {
        using RecordingHandler handler = new(HttpStatusCode.BadRequest);
        using HttpClient client = new(handler);
        IReadOnlyList<CloudEvent<PriceTickData>> events = await NewEventsAsync();

        await Assert.ThrowsAsync<HttpRequestException>(
            () => new HttpTickPublisher(client, Endpoint).PublishAsync(events, TestContext.Current.CancellationToken));
        Assert.Single(handler.Requests);
    }

    [Fact]
    public void A_relative_endpoint_is_refused()
    {
        using HttpClient client = new();

        Assert.Throws<ArgumentException>(() => new HttpTickPublisher(client, new Uri("/v1/ticks", UriKind.Relative)));
    }

    private static async Task<IReadOnlyList<CloudEvent<PriceTickData>>> NewEventsAsync()
    {
        FakeTimeProvider time = new(new DateTimeOffset(2026, 11, 11, 9, 15, 2, 123, TimeSpan.Zero));
        ReplaySource source = new(new ReplayOptions(), FixedCalendarSource.Uk, time);
        IReadOnlyList<PriceTickData> ticks = await source.GetTicksAsync(TestContext.Current.CancellationToken);
        return [.. ticks.Select(t => PriceTickEvents.Create(t, "/adapters/replay", TraceParent, time))];
    }

    private sealed record RecordedRequest(
        HttpMethod Method,
        Uri? Uri,
        string? MediaType,
        string Body,
        string? TraceParent);

    private sealed class RecordingHandler(HttpStatusCode status, PublishTicksResponse? answer = null)
        : HttpMessageHandler
    {
        public List<RecordedRequest> Requests { get; } = [];

        protected override async Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken)
        {
            string body = request.Content is null ? string.Empty : await request.Content.ReadAsStringAsync(cancellationToken);
            const string header = CloudEventAttributes.TraceParent;
            string? traceParent = request.Headers.TryGetValues(header, out IEnumerable<string>? found)
                ? found.Single()
                : null;
            string? mediaType = request.Content?.Headers.ContentType?.MediaType;
            Requests.Add(new RecordedRequest(request.Method, request.RequestUri, mediaType, body, traceParent));

            return new HttpResponseMessage(status)
            {
                Content = answer is null ? null : JsonContent.Create(answer, options: ContractJson.Options),
            };
        }
    }
}
