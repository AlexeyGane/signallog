using System.Net;

using Microsoft.Extensions.Time.Testing;

using SignalLog.Adapters.Core;

namespace SignalLog.Adapters.Tests;

// The handler adds the token of the managed identity and keeps it until shortly before it expires (ADR 0005).
public sealed class BearerTokenHandlerTests
{
    private static readonly Uri Endpoint = new("https://gateway.example/v1/ticks");
    private static readonly DateTimeOffset Start = new(2026, 12, 11, 9, 0, 0, TimeSpan.Zero);
    private static readonly TimeSpan Refresh = TimeSpan.FromMinutes(5);

    [Fact]
    public async Task Adds_the_token_as_a_bearer_header()
    {
        FakeTimeProvider time = new(Start);
        TokenSource tokens = new(time, TimeSpan.FromHours(1));
        using RecordingHandler inner = new();
        using HttpClient client = NewClient(tokens, Refresh, time, inner);

        await SendAsync(client);

        Assert.Equal("Bearer token-1", Assert.Single(inner.Authorizations));
    }

    [Fact]
    public async Task Keeps_the_token_until_shortly_before_it_expires()
    {
        FakeTimeProvider time = new(Start);
        TokenSource tokens = new(time, TimeSpan.FromHours(1));
        using RecordingHandler inner = new();
        using HttpClient client = NewClient(tokens, Refresh, time, inner);

        await SendAsync(client);
        time.Advance(TimeSpan.FromHours(1) - Refresh - TimeSpan.FromSeconds(1));
        await SendAsync(client);
        time.Advance(TimeSpan.FromSeconds(1));
        await SendAsync(client);

        Assert.Equal(["Bearer token-1", "Bearer token-1", "Bearer token-2"], inner.Authorizations);
        Assert.Equal(2, tokens.Calls);
    }

    [Fact]
    public async Task A_failed_token_request_sends_nothing()
    {
        FakeTimeProvider time = new(Start);
        using RecordingHandler inner = new();
        using HttpClient client = new(new BearerTokenHandler(
            static _ => throw new InvalidOperationException("No managed identity."), Refresh, time)
        {
            InnerHandler = inner,
        });

        await Assert.ThrowsAsync<InvalidOperationException>(() => SendAsync(client));
        Assert.Empty(inner.Authorizations);
    }

    [Fact]
    public async Task A_longer_margin_replaces_the_token_earlier()
    {
        FakeTimeProvider time = new(Start);
        TokenSource tokens = new(time, TimeSpan.FromHours(1));
        TimeSpan margin = TimeSpan.FromMinutes(30);
        using RecordingHandler inner = new();
        using HttpClient client = NewClient(tokens, margin, time, inner);

        await SendAsync(client);
        time.Advance(TimeSpan.FromMinutes(30));
        await SendAsync(client);

        Assert.Equal(["Bearer token-1", "Bearer token-2"], inner.Authorizations);
    }

    [Theory]
    [InlineData(0)]
    [InlineData(-1)]
    public void Refuses_a_margin_that_is_not_positive(int seconds)
    {
        FakeTimeProvider time = new(Start);
        TokenSource tokens = new(time, TimeSpan.FromHours(1));

        _ = Assert.Throws<ArgumentOutOfRangeException>(
            () => new BearerTokenHandler(tokens.GetAsync, TimeSpan.FromSeconds(seconds), time));
    }

    private static HttpClient NewClient(TokenSource tokens, TimeSpan margin, TimeProvider time, RecordingHandler inner)
    {
        return new HttpClient(new BearerTokenHandler(tokens.GetAsync, margin, time) { InnerHandler = inner });
    }

    private static async Task SendAsync(HttpClient client)
    {
        CancellationToken cancellationToken = TestContext.Current.CancellationToken;
        using HttpResponseMessage response = await client.PostAsync(Endpoint, null, cancellationToken);
    }

    private sealed class TokenSource(TimeProvider time, TimeSpan lifetime)
    {
        public int Calls { get; private set; }

        public ValueTask<BearerToken> GetAsync(CancellationToken cancellationToken)
        {
            Calls++;
            return ValueTask.FromResult(new BearerToken($"token-{Calls}", time.GetUtcNow() + lifetime));
        }
    }

    private sealed class RecordingHandler : HttpMessageHandler
    {
        public List<string?> Authorizations { get; } = [];

        protected override Task<HttpResponseMessage> SendAsync(
            HttpRequestMessage request,
            CancellationToken cancellationToken)
        {
            Authorizations.Add(request.Headers.Authorization?.ToString());
            return Task.FromResult(new HttpResponseMessage(HttpStatusCode.Accepted));
        }
    }
}
