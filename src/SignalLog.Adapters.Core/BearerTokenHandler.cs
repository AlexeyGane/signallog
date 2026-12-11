using System.Net.Http.Headers;

namespace SignalLog.Adapters.Core;

/// <summary>
/// Adds <c>Authorization: Bearer</c> with an access token for the gateway to every request (ADR 0005, ADR 0010).
/// The token comes from a function, in Azure the managed identity of the function app; the handler keeps it and asks
/// for a new one <see cref="RefreshBeforeExpiry"/> before it expires, so a run does not wait for Microsoft Entra ID
/// on every tick.
/// </summary>
/// <remarks>
/// The function, not a <c>TokenCredential</c>, keeps this project free of Azure packages: the function app passes a
/// lambda over its credential.
/// </remarks>
public sealed class BearerTokenHandler : DelegatingHandler
{
    /// <summary>
    /// How long before it expires a kept token is replaced: 5 minutes, so a token never expires between the check and
    /// the gateway, even with clocks that differ by a few minutes.
    /// </summary>
    public static readonly TimeSpan RefreshBeforeExpiry = TimeSpan.FromMinutes(5);

    private const string Scheme = "Bearer";

    private readonly Func<CancellationToken, ValueTask<BearerToken>> _getToken;
    private readonly TimeProvider _timeProvider;
    private BearerToken? _token;

    /// <summary>Creates the handler; <see cref="DelegatingHandler.InnerHandler"/> sends the request.</summary>
    /// <param name="getToken">Gets a new token, for example from the managed identity.</param>
    /// <param name="timeProvider">The clock that decides when a kept token is too old.</param>
    public BearerTokenHandler(Func<CancellationToken, ValueTask<BearerToken>> getToken, TimeProvider timeProvider)
    {
        ArgumentNullException.ThrowIfNull(getToken);
        ArgumentNullException.ThrowIfNull(timeProvider);

        _getToken = getToken;
        _timeProvider = timeProvider;
    }

    /// <inheritdoc />
    protected override async Task<HttpResponseMessage> SendAsync(
        HttpRequestMessage request,
        CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(request);

        BearerToken token = await GetTokenAsync(cancellationToken).ConfigureAwait(false);
        request.Headers.Authorization = new AuthenticationHeaderValue(Scheme, token.Value);

        return await base.SendAsync(request, cancellationToken).ConfigureAwait(false);
    }

    private async ValueTask<BearerToken> GetTokenAsync(CancellationToken cancellationToken)
    {
        // Two runs at once may both ask for a token; the later one wins, and both are valid
        BearerToken? kept = Volatile.Read(ref _token);
        if (kept is not null && _timeProvider.GetUtcNow() < kept.ExpiresOn - RefreshBeforeExpiry)
        {
            return kept;
        }

        BearerToken token = await _getToken(cancellationToken).ConfigureAwait(false);
        Volatile.Write(ref _token, token);

        return token;
    }
}
