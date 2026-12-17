using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Azure.Functions.Worker;
using Microsoft.Extensions.Logging;

using SignalLog.Api.Core;
using SignalLog.Contracts;

namespace SignalLog.Api;

/// <summary>
/// <c>GET</c> on <see cref="QueryRoutes.BarsV1"/>, the backend of the gateway operation <c>get-bars</c> (ADR 0024): the
/// OHLC bars of the last-trade prices of one instrument.
/// </summary>
/// <remarks>Created by the Functions host for each invocation.</remarks>
public sealed partial class GetBars(PriceQueries queries, ILogger<GetBars> logger)
{
    private const string InvalidRequestTitle = "The request for bars has wrong parameters.";

    private readonly PriceQueries _queries = queries;
    private readonly ILogger<GetBars> _logger = logger;

    /// <summary>
    /// HTTP 200 with <c>contracts/schemas/query/bars/v1.json</c>, with no bars for an instrument without ticks;
    /// HTTP 400 with problem details that name each wrong parameter. Anonymous at the function level: in
    /// Azure, App Service authentication admits only the gateway's token (ADR 0024); locally there is no gateway.
    /// </summary>
    [Function(nameof(GetBars))]
    public async Task<IActionResult> RunAsync(
        [HttpTrigger(AuthorizationLevel.Anonymous, "get", Route = QueryRoutes.BarsV1)]
        HttpRequest request,
        string instrumentId,
        CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(request);

        BarRequestResult checkedRequest = BarRequest.Create(
            instrumentId,
            request.Query[BarParameters.Interval],
            request.Query[BarParameters.Limit]);
        if (!checkedRequest.IsValid)
        {
            if (_logger.IsEnabled(LogLevel.Information))
            {
                string parameters = string.Join(", ", checkedRequest.Errors.Keys);
                LogRefused(_logger, parameters);
            }

            ValidationProblemDetails problems = new(checkedRequest.Errors.ToDictionary())
            {
                Title = InvalidRequestTitle,
            };

            return new BadRequestObjectResult(problems);
        }

        BarRequest barRequest = checkedRequest.Request;

        QueryResult<BarsResponse> result = await _queries.GetBarsAsync(barRequest, cancellationToken)
            .ConfigureAwait(false);
        LogRead(
            _logger,
            result.Response.Bars.Count,
            barRequest.Interval,
            barRequest.InstrumentId,
            result.DocumentCount,
            result.PartitionCount,
            result.RequestCharge);
        if (result.IsTruncated)
        {
            LogTruncated(_logger, barRequest.InstrumentId, result.DocumentCount);
        }

        // The contract's JSON options: enums as LAST and REPLAY, timestamps in UTC with Z (ADR 0012, ADR 0017)
        return new JsonResult(result.Response, ContractJson.Options);
    }

    [LoggerMessage(
        EventId = LogEvents.BarsReadId,
        EventName = LogEvents.BarsRead,
        Level = LogLevel.Information,
        Message = "Read {BarCount} bars of {Interval} of {InstrumentId} from {DocumentCount} documents"
            + " in {PartitionCount} partitions for {RequestCharge} RU")]
    private static partial void LogRead(
        ILogger logger,
        int barCount,
        string interval,
        string instrumentId,
        int documentCount,
        int partitionCount,
        double requestCharge);

    [LoggerMessage(
        EventId = LogEvents.BarsTruncatedId,
        EventName = LogEvents.BarsTruncated,
        Level = LogLevel.Warning,
        Message = "The bars of {InstrumentId} stopped after {DocumentCount} documents, the most a request may read")]
    private static partial void LogTruncated(ILogger logger, string instrumentId, int documentCount);

    [LoggerMessage(
        EventId = LogEvents.BarsRefusedId,
        EventName = LogEvents.BarsRefused,
        Level = LogLevel.Information,
        Message = "Refused a request for bars with wrong parameters: {Parameters}")]
    private static partial void LogRefused(ILogger logger, string parameters);
}
