using Azure.Messaging.ServiceBus;

using Microsoft.Azure.Functions.Worker;
using Microsoft.Extensions.Logging;
using Microsoft.Extensions.Options;

using SignalLog.Adapters.Core;
using SignalLog.Contracts;
using SignalLog.Observability;

namespace SignalLog.Adapters;

/// <summary>
/// The replay adapter of the live demo (ADR 0024): runs once per message of the queue replay-demo while the lease of
/// the demo has not ended, and schedules the message of the next slot. The timer <see cref="ReplayAdapter"/> stays
/// disabled for the owner's test windows.
/// </summary>
/// <remarks>Created by the Functions host for each invocation.</remarks>
public sealed partial class ReplayDemo(
    ReplayDemoStep step,
    IOptions<DemoSwitch> demoSwitch,
    ILogger<ReplayDemo> logger)
{
    private readonly ReplayDemoStep _step = step;
    private readonly DemoSwitch _switch = demoSwitch.Value;
    private readonly ILogger<ReplayDemo> _logger = logger;

    /// <summary>
    /// Runs one step. An exception leaves the message to be delivered again; the next slot is already scheduled then,
    /// so the chain goes on.
    /// </summary>
    [Function(nameof(ReplayDemo))]
    public async Task RunAsync(
        [ServiceBusTrigger(ServiceBusEntities.ReplayDemoQueue, Connection = AppSettings.ServiceBus)]
        ServiceBusReceivedMessage message,
        CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(message);

        AdapterRunResult? result = await _step.RunAsync(_switch.Enabled, cancellationToken).ConfigureAwait(false);
        if (result is null)
        {
            LogStopped(_logger, message.MessageId);
            return;
        }

        // Locally the trace id is coloured by its value, the same colour as in the ingress window
        string traceId = LocalConsole.Highlight(result.TraceId);
        LogRun(_logger, result.Published, traceId, message.MessageId);
        if (result.Rejected > 0)
        {
            LogRejected(_logger, result.Rejected, result.TraceId);
        }
    }

    [LoggerMessage(
        EventId = LogEvents.ReplayDemoRunId,
        EventName = LogEvents.ReplayDemoRun,
        Level = LogLevel.Information,
        Message = "Live demo published {Count} price ticks in trace {TraceId} for {Slot}")]
    private static partial void LogRun(ILogger logger, int count, string traceId, string slot);

    [LoggerMessage(
        EventId = LogEvents.TicksRejectedId,
        EventName = LogEvents.TicksRejected,
        Level = LogLevel.Warning,
        Message = "The ingress rejected {Count} ticks of the live demo in trace {TraceId}: they break the contract")]
    private static partial void LogRejected(ILogger logger, int count, string traceId);

    [LoggerMessage(
        EventId = LogEvents.ReplayDemoStoppedId,
        EventName = LogEvents.ReplayDemoStopped,
        Level = LogLevel.Information,
        Message = "Live demo stopped at {Slot}: the lease has ended or the demo is turned off")]
    private static partial void LogStopped(ILogger logger, string slot);
}
