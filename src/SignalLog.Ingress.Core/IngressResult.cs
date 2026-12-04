using SignalLog.Contracts.Validation;

namespace SignalLog.Ingress.Core;

/// <summary>The outcome of one request: the tick that was sent, or why the request was refused.</summary>
/// <param name="Outcome">What the ingress did.</param>
/// <param name="Tick">The tick that was sent; null unless the outcome is accepted.</param>
/// <param name="Errors">Schema errors as "JSON pointer: message"; empty unless the outcome is invalid.</param>
public sealed record IngressResult(IngressOutcome Outcome, AcceptedTick? Tick, IReadOnlyList<string> Errors)
{
    /// <summary>The media type is not accepted.</summary>
    public static IngressResult UnsupportedMediaType { get; } = new(IngressOutcome.UnsupportedMediaType, null, []);

    /// <summary>The tick was sent.</summary>
    public static IngressResult Accepted(AcceptedTick tick)
    {
        ArgumentNullException.ThrowIfNull(tick);

        return new IngressResult(IngressOutcome.Accepted, tick, []);
    }

    /// <summary>The body was refused for these reasons.</summary>
    public static IngressResult Invalid(IReadOnlyList<string> errors)
    {
        return new IngressResult(IngressOutcome.Invalid, null, errors);
    }
}
