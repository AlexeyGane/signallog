using SignalLog.Contracts;

namespace SignalLog.Adapters;

/// <summary>
/// Where the adapters send their ticks; bound to the section <see cref="AppSettings.Ingress"/> with the options
/// pattern [ms-options-pattern].
/// </summary>
public sealed class IngressOptions
{
    /// <summary>
    /// The absolute base address of the ingress API, ending in a slash: the gateway in Azure (ADR 0010), for example
    /// <c>https://gateway.example/</c>, or the ingress function app locally. The route comes from
    /// <see cref="IngressRoutes"/>, so the setting never repeats it.
    /// </summary>
    public Uri? BaseAddress { get; set; }

    /// <summary>
    /// The Application ID URI of the API that the gateway protects, SignalLog Ingestion API in Azure, for example
    /// <c>api://00000000-0000-0000-0000-000000000000</c>. When set, the adapter adds a token of its managed identity
    /// for this API to every request; the gateway checks it and the app role <c>Prices.Publish</c> (ADR 0005,
    /// ADR 0010). Empty locally, where no gateway runs and the ingress accepts ticks without a token.
    /// </summary>
    public Uri? Audience { get; set; }

    /// <summary>
    /// The default of <see cref="PooledConnectionLifetime"/>: 2 minutes, the interval that the .NET guidelines for
    /// <see cref="HttpClient"/> give as an example [ms-httpclient-guidelines].
    /// </summary>
    public static readonly TimeSpan DefaultPooledConnectionLifetime = TimeSpan.FromMinutes(2);

    /// <summary>
    /// How long the adapter keeps one connection to the ingress before it opens a new one, for example
    /// <c>00:02:00</c>. <see cref="HttpClient"/> looks up DNS only when it opens a connection, so this is how soon a
    /// long-lived client follows a DNS change, such as a new gateway address. Must be positive.
    /// </summary>
    public TimeSpan PooledConnectionLifetime { get; set; } = DefaultPooledConnectionLifetime;

    /// <summary>
    /// True when <see cref="BaseAddress"/> is absolute and ends in a slash, so a route can be added to it.
    /// </summary>
    public bool HasValidBaseAddress()
    {
        return BaseAddress is { IsAbsoluteUri: true } address && address.AbsolutePath.EndsWith('/');
    }

    /// <summary>True when <see cref="Audience"/> is empty or absolute.</summary>
    public bool HasValidAudience()
    {
        return Audience is null || Audience.IsAbsoluteUri;
    }

    /// <summary>
    /// The scope to ask Microsoft Entra ID for: <see cref="Audience"/> with <c>/.default</c>, the scope of the app
    /// roles of an API in the client credentials flow [ms-identity-default-scope].
    /// </summary>
    public string GetTokenScope()
    {
        const string defaultScope = "/.default";

        return Audience is null
            ? throw new InvalidOperationException("The ingress has no audience.")
            : Audience.OriginalString.TrimEnd('/') + defaultScope;
    }

    /// <summary>True when <see cref="PooledConnectionLifetime"/> is positive.</summary>
    public bool HasValidPooledConnectionLifetime()
    {
        return PooledConnectionLifetime > TimeSpan.Zero;
    }
}
