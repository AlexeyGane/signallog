namespace SignalLog.Adapters.Core;

/// <summary>What the ingress did with the published ticks (ADR 0010).</summary>
/// <param name="Accepted">Ticks that go on to the store.</param>
/// <param name="Rejected">Ticks that break the contract; the dead-letter queue holds them with their reasons.</param>
public sealed record PublishResult(int Accepted, int Rejected);
