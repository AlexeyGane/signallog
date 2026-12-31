namespace SignalLog.Adapters.Core;

/// <summary>Result of one adapter run.</summary>
/// <param name="Published">Number of ticks that the ingress accepted.</param>
/// <param name="Rejected">Number of ticks that break the contract; 0 unless the adapter has a defect.</param>
/// <param name="TraceId">W3C trace id shared by every event of the run.</param>
public sealed record AdapterRunResult(int Published, int Rejected, string TraceId);
