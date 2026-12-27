namespace SignalLog.Contracts.Validation;

/// <summary>
/// The ticks of one message body and what is wrong with it. A body can have both: the good ticks of an envelope are
/// stored although another one breaks the contract (ADR 0026).
/// </summary>
/// <param name="Ticks">The ticks that match the contract, in the order of the body.</param>
/// <param name="Errors">
/// Why the body or some of its ticks do not match, at most <see cref="PriceTickContract.MaxReportedErrors"/> reasons
/// and a count of the rest; empty when everything matches. A reason about one tick of an envelope starts with its
/// index.
/// </param>
/// <param name="InvalidTicks">
/// How many ticks do not match. A body that cannot be read as ticks at all counts as one.
/// </param>
public sealed record TickBody(
    IReadOnlyList<CloudEvent<PriceTickData>> Ticks,
    IReadOnlyList<string> Errors,
    int InvalidTicks)
{
    /// <summary>A body that holds no readable tick, for these reasons.</summary>
    public static TickBody Unreadable(IReadOnlyList<string> errors)
    {
        return new TickBody([], errors, 1);
    }
}
