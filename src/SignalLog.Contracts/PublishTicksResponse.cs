namespace SignalLog.Contracts;

/// <summary>
/// The answer of the ingress to an envelope, with HTTP 202 (ADR 0010): how many of its ticks go on to the store, and
/// how many break the contract and go to the dead-letter queue.
/// </summary>
/// <param name="Accepted">Ticks that match the contract.</param>
/// <param name="Rejected">Ticks that do not; the dead-letter queue holds each with its reason (ADR 0009).</param>
public sealed record PublishTicksResponse(int Accepted, int Rejected);
