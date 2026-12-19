using SignalLog.Contracts;

namespace SignalLog.Api.Core;

/// <summary>The outcome of a start or a heartbeat and the status that the answer carries.</summary>
/// <param name="Outcome">What it came to.</param>
/// <param name="Status">The body of the answer.</param>
public sealed record DemoResult(DemoOutcome Outcome, DemoStatusResponse Status);
