using System.Text.Encodings.Web;
using System.Text.Json;

using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Azure.Functions.Worker;
using Microsoft.Extensions.Logging;

using SignalLog.Contracts;
using SignalLog.Contracts.Validation;
using SignalLog.Ingress.Core;
using SignalLog.Observability;

namespace SignalLog.Ingress;

/// <summary>
/// <c>POST</c> on <see cref="IngressRoutes.TicksV1"/>, the backend of the gateway route of the same name (ADR 0010):
/// hands the request to <see cref="TickIngressHandler"/> and turns its outcome into the HTTP answer.
/// </summary>
/// <remarks>Created by the Functions host for each invocation.</remarks>
public sealed partial class IngestTick(
    TickIngressHandler ingressHandler,
    IngressMetrics metrics,
    ILogger<IngestTick> logger)
{
    private readonly TickIngressHandler _ingressHandler = ingressHandler;
    private readonly IngressMetrics _metrics = metrics;
    private readonly ILogger<IngestTick> _logger = logger;

    // The key of the schema errors in the HTTP 400 answer, and its title, which names the event type of the schema
    private const string ProblemErrorsKey = "body";
    private const string InvalidTickTitle = $"The tick does not match the {PriceTickEvents.EventType} schema.";
    private const string InvalidEnvelopeTitle = $"The envelope is not a list of {PriceTickEvents.EventType} events.";

    // For the local Debug log only: relaxed escaping keeps "+" and "/" readable instead of \u002B; never used to send
    private static readonly JsonSerializerOptions IndentedJson = new()
    {
        WriteIndented = true,
        Encoder = JavaScriptEncoder.UnsafeRelaxedJsonEscaping
    };

    /// <summary>
    /// HTTP 202 when the ticks are on the topic, for an envelope with the numbers of good and bad ticks
    /// (<see cref="PublishTicksResponse"/>); HTTP 415 for another media type; HTTP 400 with the errors for one invalid
    /// tick or a body that is no envelope. Anonymous at the function level: in Azure, App Service authentication admits
    /// only the gateway's token (ADR 0010); locally there is no gateway.
    /// </summary>
    [Function(nameof(IngestTick))]
    public async Task<IActionResult> RunAsync(
        [HttpTrigger(AuthorizationLevel.Anonymous, "post", Route = IngressRoutes.TicksV1)]
        HttpRequest request,
        CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(request);

        using MemoryStream body = new();
        await request.Body.CopyToAsync(body, cancellationToken).ConfigureAwait(false);

        Memory<byte> bodyContent = body.GetBuffer().AsMemory(0, (int)body.Length);
        IngressResult result = await _ingressHandler
            .HandleAsync(
                request.ContentType,
                request.Headers[CloudEventAttributes.TraceParent].FirstOrDefault(),
                bodyContent,
                cancellationToken)
            .ConfigureAwait(false);
        _metrics.Record(result);

        switch (result.Outcome)
        {
            case IngressOutcome.Accepted:
                LogTicks(result);

                // A status code, not AcceptedResult: HTTP 202 has no body for one tick, and an ObjectResult with no
                // value logs "writing value of type 'null'"
                return result.IsEnvelope
                    ? CreateCounts(result)
                    : new StatusCodeResult(StatusCodes.Status202Accepted);

            case IngressOutcome.UnsupportedMediaType:
                LogUnsupportedMediaType(_logger, request.ContentType);

                return new UnsupportedMediaTypeResult();

            default:
                if (_logger.IsEnabled(LogLevel.Warning))
                {
                    string errors = string.Join("; ", result.Errors);
                    LogInvalid(_logger, errors);
                }

                Dictionary<string, string[]> allErrors = new() { [ProblemErrorsKey] = [.. result.Errors] };
                ValidationProblemDetails validationProblems = new(allErrors)
                {
                    Title = result.IsEnvelope ? InvalidEnvelopeTitle : InvalidTickTitle,
                };

                return new BadRequestObjectResult(validationProblems);
        }
    }

    // The JSON of the contract, whatever the options of the host are
    private static JsonResult CreateCounts(IngressResult result)
    {
        PublishTicksResponse counts = new(result.AcceptedTicks, result.RejectedTicks);

        return new JsonResult(counts, ContractJson.Options) { StatusCode = StatusCodes.Status202Accepted };
    }

    private void LogTicks(IngressResult result)
    {
        bool logsSent = _logger.IsEnabled(LogLevel.Information);
        bool logsBody = _logger.IsEnabled(LogLevel.Debug);
        bool logsRejected = result.RejectedTicks > 0 && _logger.IsEnabled(LogLevel.Warning);
        if (!logsSent && !logsBody && !logsRejected)
        {
            return;
        }

        foreach (CheckedTick element in result.Ticks)
        {
            if (element.Tick is not { } tick)
            {
                string errors = string.Join("; ", element.Errors);
                LogRejected(_logger, element.Index, errors);

                continue;
            }

            if (logsSent)
            {
                string traceId = LocalConsole.Highlight(TraceParents.ExtractTraceId(tick.TraceParent));
                LogSent(_logger, tick.Id, tick.Type, traceId);
            }

            if (logsBody)
            {
                string json = ToReadableJson(element.Json, tick.TraceParent);
                LogBody(_logger, tick.Id, json);
            }
        }
    }

    [LoggerMessage(
        EventId = LogEvents.TickSentId,
        EventName = LogEvents.TickSent,
        Level = LogLevel.Information,
        Message = "Sent tick {EventId} of type {EventType} in trace {TraceId}")]
    private static partial void LogSent(ILogger logger, string eventId, string eventType, string traceId);

    // Debug only: the whole event, indented, for local debugging; off in Azure, where the log level is Warning
    [LoggerMessage(
        EventId = LogEvents.TickBodyId,
        EventName = LogEvents.TickBody,
        Level = LogLevel.Debug,
        Message = "Tick {EventId}:{Body}")]
    private static partial void LogBody(ILogger logger, string eventId, string body);

    [LoggerMessage(
        EventId = LogEvents.TickUnsupportedMediaTypeId,
        EventName = LogEvents.TickUnsupportedMediaType,
        Level = LogLevel.Warning,
        Message = "Refused a request with the media type {ContentType}")]
    private static partial void LogUnsupportedMediaType(ILogger logger, string? contentType);

    [LoggerMessage(
        EventId = LogEvents.TickInvalidId,
        EventName = LogEvents.TickInvalid,
        Level = LogLevel.Warning,
        Message = "Refused an invalid tick or envelope: {Errors}")]
    private static partial void LogInvalid(ILogger logger, string errors);

    [LoggerMessage(
        EventId = LogEvents.TickRejectedId,
        EventName = LogEvents.TickRejected,
        Level = LogLevel.Warning,
        Message = "Tick {Index} of an envelope breaks the contract and goes to the dead-letter queue: {Errors}")]
    private static partial void LogRejected(ILogger logger, int index, string errors);

    // The event indented on several lines, with the trace id coloured as in the adapter window (locally)
    private static string ToReadableJson(ReadOnlyMemory<byte> body, string traceParent)
    {
        using JsonDocument document = JsonDocument.Parse(body);
        string json = JsonSerializer.Serialize(document.RootElement, IndentedJson);
        string traceId = TraceParents.ExtractTraceId(traceParent);

        return Environment.NewLine + json.Replace(traceId, LocalConsole.Highlight(traceId), StringComparison.Ordinal);
    }
}
