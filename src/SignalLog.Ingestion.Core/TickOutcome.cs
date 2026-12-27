using SignalLog.Contracts;

namespace SignalLog.Ingestion.Core;

/// <summary>What happened to one tick of a message.</summary>
/// <param name="Tick">The tick.</param>
/// <param name="Outcome">Stored, already there, or not stored.</param>
public sealed record TickOutcome(CloudEvent<PriceTickData> Tick, PersistOutcome Outcome);
