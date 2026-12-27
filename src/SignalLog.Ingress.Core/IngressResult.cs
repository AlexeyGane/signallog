using SignalLog.Contracts.Validation;

namespace SignalLog.Ingress.Core;

/// <summary>The outcome of one request: the ticks that were sent, or why the request was refused.</summary>
/// <param name="Outcome">What the ingress did with the request.</param>
/// <param name="IsEnvelope">True for an envelope, whose answer names the counts; false for one tick.</param>
/// <param name="Ticks">The ticks of an accepted request, the bad ones of an envelope included.</param>
/// <param name="Errors">Why the request was refused; empty unless the outcome is invalid.</param>
public sealed record IngressResult(
    IngressOutcome Outcome,
    bool IsEnvelope,
    IReadOnlyList<CheckedTick> Ticks,
    IReadOnlyList<string> Errors)
{
    /// <summary>The media type is not accepted.</summary>
    public static IngressResult UnsupportedMediaType { get; } =
        new(IngressOutcome.UnsupportedMediaType, false, [], []);

    /// <summary>How many ticks match the contract and go on to the store.</summary>
    public int AcceptedTicks => Ticks.Count(static tick => tick.Tick is not null);

    /// <summary>How many ticks of the envelope break the contract and go to the dead-letter queue.</summary>
    public int RejectedTicks => Ticks.Count - AcceptedTicks;

    /// <summary>The request was refused for these reasons.</summary>
    public static IngressResult Invalid(bool isEnvelope, IReadOnlyList<string> errors)
    {
        return new IngressResult(IngressOutcome.Invalid, isEnvelope, [], errors);
    }
}
