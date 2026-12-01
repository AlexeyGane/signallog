using System.Diagnostics;
using System.Text.Encodings.Web;
using System.Text.Json;

using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Azure.Functions.Worker;
using Microsoft.Extensions.Logging;

using SignalLog.Contracts;
using SignalLog.Ingress.Core;
using SignalLog.Observability;

namespace SignalLog.Ingress;

/// <summary>
/// <c>POST</c> on <see cref="IngressRoutes.TicksV1"/>, the backend of the gateway route of the same name (ADR 0010):
/// hands the request to <see cref="TickIngressHandler"/> and turns its outcome into the HTTP answer.
/// </summary>
/// <remarks>Created by the Functions host for each invocation.</remarks>
public sealed partial class IngestTick(TickIngressHandler ingressHandler, ILogger<IngestTick> logger)
{
    private readonly TickIngressHandler _ingressHandler = ingressHandler;
    private readonly ILogger<IngestTick> _logger = logger;

    // The key of the schema errors in the 400 answer, and its title, which names the event type of the schema
    private const string ProblemErrorsKey = "body";
    private const string InvalidTickTitle = $"The tick does not match the {PriceTickEvents.EventType} schema.";

    // For the local Debug log only: relaxed escaping keeps "+" and "/" readable instead of \u002B; never used to send
    private static readonly JsonSerializerOptions IndentedJson = new()
    {
        WriteIndented = true,
        Encoder = JavaScriptEncoder.UnsafeRelaxedJsonEscaping
    };

    /// <summary>
    /// 202 when the tick is on the topic, 415 for another media type, 400 with the schema errors for an invalid
    /// body. Anonymous at the function level: in Azure, App Service authentication admits only the gateway's token
    /// (ADR 0010); locally there is no gateway.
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
            .HandleAsync(request.ContentType, bodyContent, cancellationToken)
            .ConfigureAwait(false);

        switch (result.Outcome)
        {
            case IngressOutcome.Accepted:
                AcceptedTick tick = result.Tick!;
                if (_logger.IsEnabled(LogLevel.Information))
                {
                    string traceId = LocalConsole.Highlight(ExtractTraceId(tick.TraceParent));
                    LogSent(_logger, tick.Id, tick.Type, traceId);
                }

                if (_logger.IsEnabled(LogLevel.Debug))
                {
                    string json = ToReadableJson(tick);
                    LogBody(_logger, tick.Id, json);
                }

                // A status code, not AcceptedResult: 202 has no body, and an ObjectResult with no value logs
                // "writing value of type 'null'"
                return new StatusCodeResult(StatusCodes.Status202Accepted);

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
                    Title = InvalidTickTitle,
                };

                return new BadRequestObjectResult(validationProblems);
        }
    }

    [LoggerMessage(
        EventId = LogEvents.TickSentId,
        EventName = LogEvents.TickSent,
        Level = LogLevel.Information,
        Message = "Sent tick {EventId} of type {EventType} in trace {TraceId}")]
    private static partial void LogSent(ILogger logger, string eventId, string eventType, string traceId);

    // Debug only: the whole event, indented, for local debugging; off in Azure, where the log level is Information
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
        Message = "Refused an invalid tick: {Errors}")]
    private static partial void LogInvalid(ILogger logger, string errors);

    // The event indented on several lines, with the trace id coloured as in the adapter window (locally)
    private static string ToReadableJson(AcceptedTick tick)
    {
        using JsonDocument document = JsonDocument.Parse(tick.Body);
        string json = JsonSerializer.Serialize(document.RootElement, IndentedJson);
        string traceId = ExtractTraceId(tick.TraceParent);

        return Environment.NewLine + json.Replace(traceId, LocalConsole.Highlight(traceId), StringComparison.Ordinal);
    }

    // The trace id, the part the adapter logs, so a tick can be found in both windows (and later in a trace view)
    private static string ExtractTraceId(string traceParent)
    {
        return ActivityContext.TryParse(traceParent, null, out ActivityContext context)
            ? context.TraceId.ToHexString()
            : traceParent;
    }
}
