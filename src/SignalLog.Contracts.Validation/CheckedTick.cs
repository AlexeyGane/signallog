namespace SignalLog.Contracts.Validation;

/// <summary>One tick of a body, alone or in an envelope, and what the contract says about it.</summary>
/// <param name="Index">Its place in the envelope, from 0; 0 for one tick.</param>
/// <param name="Json">Its bytes as they stand in the body, so unknown fields are kept (ADR 0012).</param>
/// <param name="Tick">The tick; null when it breaks the contract.</param>
/// <param name="Errors">Why it breaks the contract; empty when it does not.</param>
public sealed record CheckedTick(
    int Index,
    ReadOnlyMemory<byte> Json,
    CloudEvent<PriceTickData>? Tick,
    IReadOnlyList<string> Errors);
