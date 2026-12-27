using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Extensions.Logging;
using Microsoft.Extensions.Options;

using SignalLog.Api.Core;
using SignalLog.Contracts;

namespace SignalLog.Api;

/// <summary>
/// The answers of the live demo API (ADR 0024): the status with the HTTP status code of the outcome, and, while the
/// demo runs, the message of the next slot that keeps the replay adapter running.
/// </summary>
/// <remarks>Created once per process.</remarks>
public sealed partial class DemoAnswers(
    IReplaySlotScheduler scheduler,
    IOptions<DemoOptions> options,
    TimeProvider timeProvider,
    ILogger<DemoAnswers> logger)
{
    private readonly IReplaySlotScheduler _scheduler = scheduler;
    private readonly TimeSpan _slotLength = options.Value.SlotLength;
    private readonly TimeProvider _timeProvider = timeProvider;
    private readonly ILogger<DemoAnswers> _logger = logger;

    /// <summary>
    /// The answer to <paramref name="result"/>: HTTP 200 while the demo runs, HTTP 403 for a spent quota or a demo that
    /// is turned off, HTTP 409 for a heartbeat without a running demo. Every body is the status.
    /// </summary>
    public async Task<IActionResult> AnswerAsync(
        string operation,
        DemoResult result,
        CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(result);

        if (result.Outcome == DemoOutcome.Running)
        {
            DateTimeOffset slot = ReplayDemoSlots.NextSlot(_timeProvider.GetUtcNow(), _slotLength);
            try
            {
                await _scheduler.ScheduleAsync(slot, cancellationToken).ConfigureAwait(false);
            }
            catch (Exception exception) when (exception is not OperationCanceledException)
            {
                // The lease is written; the next heartbeat schedules the slot again within a minute
                LogScheduleFailed(_logger, exception, slot);
            }
        }

        int statusCode = result.Outcome switch
        {
            DemoOutcome.Running => StatusCodes.Status200OK,
            DemoOutcome.QuotaSpent or DemoOutcome.Disabled => StatusCodes.Status403Forbidden,
            DemoOutcome.NotRunning => StatusCodes.Status409Conflict,
            _ => throw new ArgumentOutOfRangeException(nameof(result), result.Outcome, "Unknown outcome."),
        };
        LogAnswered(_logger, operation, result.Outcome, result.Status.SecondsLeftToday);

        // The contract's JSON options: timestamps in UTC with Z (ADR 0012, ADR 0017)
        return new JsonResult(result.Status, ContractJson.Options) { StatusCode = statusCode };
    }

    [LoggerMessage(
        EventId = LogEvents.DemoAnsweredId,
        EventName = LogEvents.DemoAnswered,
        Level = LogLevel.Information,
        Message = "Live demo {Operation}: {Outcome}, {SecondsLeft} seconds left today")]
    private static partial void LogAnswered(ILogger logger, string operation, DemoOutcome outcome, int secondsLeft);

    [LoggerMessage(
        EventId = LogEvents.DemoScheduleFailedId,
        EventName = LogEvents.DemoScheduleFailed,
        Level = LogLevel.Warning,
        Message = "Could not schedule the replay slot {Slot} of the live demo")]
    private static partial void LogScheduleFailed(ILogger logger, Exception exception, DateTimeOffset slot);
}
