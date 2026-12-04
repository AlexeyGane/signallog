using SignalLog.Contracts;

namespace SignalLog.Ingestion.Core;

/// <summary>
/// The outcome of one message, the tick when it matched the contract, and the reasons when it did not.
/// </summary>
public sealed record PersistResult(
    PersistOutcome Outcome,
    CloudEvent<PriceTickData>? Tick,
    IReadOnlyList<string> Errors)
{
    /// <summary>The tick was stored now (<paramref name="added"/>) or was already there.</summary>
    public static PersistResult Persisted(CloudEvent<PriceTickData> tick, bool added)
    {
        return new PersistResult(added ? PersistOutcome.Stored : PersistOutcome.Duplicate, tick, []);
    }

    /// <summary>The message does not match the contract, for the given reasons.</summary>
    public static PersistResult Invalid(IReadOnlyList<string> errors)
    {
        return new PersistResult(PersistOutcome.Invalid, null, errors);
    }
}
