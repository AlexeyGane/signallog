namespace SignalLog.Adapters.Core;

/// <summary>An access token for the gateway and the time when it expires.</summary>
/// <param name="Value">The token, sent as <c>Authorization: Bearer &lt;value&gt;</c>.</param>
/// <param name="ExpiresOn">When the token expires.</param>
public sealed record BearerToken(string Value, DateTimeOffset ExpiresOn);
