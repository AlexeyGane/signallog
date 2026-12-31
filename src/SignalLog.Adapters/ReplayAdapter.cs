using Microsoft.Azure.Functions.Worker;
using Microsoft.Extensions.Logging;

using SignalLog.Adapters.Core;
using SignalLog.Observability;

namespace SignalLog.Adapters;

/// <summary>
/// The replay adapter (ADR 0011): one synthetic last price per configured instrument as a
/// <c>signallog.price.tick.v1</c> event, on the schedule from the app setting
/// <see cref="AppSettings.ReplayAdapterSchedule"/>. The function name has no hyphen, so it can be disabled through the
/// app setting <c>AzureWebJobs.ReplayAdapter.Disabled</c> on Linux (ADR 0013).
/// </summary>
/// <remarks>Created by the Functions host for each invocation.</remarks>
public sealed partial class ReplayAdapter(
    ReplaySource source,
    ITickPublisher publisher,
    TimeProvider timeProvider,
    AdapterMetrics metrics,
    ILogger<ReplayAdapter> logger)
{
    private readonly AdapterMetrics _metrics = metrics;
    private readonly ILogger<ReplayAdapter> _logger = logger;
    private readonly AdapterRunner _runner = new(source, publisher, timeProvider);

    // The Functions host replaces %name% with the value of that app setting (binding expression)
    private const string Schedule = $"%{AppSettings.ReplayAdapterSchedule}%";

    /// <summary>
    /// Runs on the schedule of <see cref="AppSettings.ReplayAdapterSchedule"/>; the demo works around the clock
    /// (ADR 0011, D2).
    /// </summary>
    [Function(nameof(ReplayAdapter))]
    public async Task RunAsync([TimerTrigger(Schedule)] TimerInfo timer, CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(timer);

        AdapterRunResult result = await _runner.RunAsync(cancellationToken).ConfigureAwait(false);
        _metrics.RecordPublished(result.Published, result.Rejected);

        // Locally the trace id is coloured by its value, the same colour as in the ingress window
        string traceId = LocalConsole.Highlight(result.TraceId);
        LogRun(_logger, result.Published, traceId);
        if (result.Rejected > 0)
        {
            LogRejected(_logger, result.Rejected, result.TraceId);
        }
    }

    [LoggerMessage(
        EventId = LogEvents.ReplayRunId,
        EventName = LogEvents.ReplayRun,
        Level = LogLevel.Information,
        Message = "Replay adapter published {Count} price ticks in trace {TraceId}")]
    private static partial void LogRun(ILogger logger, int count, string traceId);

    [LoggerMessage(
        EventId = LogEvents.TicksRejectedId,
        EventName = LogEvents.TicksRejected,
        Level = LogLevel.Warning,
        Message = "The ingress rejected {Count} ticks of the run in trace {TraceId}: they break the contract")]
    private static partial void LogRejected(ILogger logger, int count, string traceId);
}
