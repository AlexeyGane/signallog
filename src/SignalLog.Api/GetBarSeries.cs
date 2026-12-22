using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Azure.Functions.Worker;
using Microsoft.Extensions.Logging;

using SignalLog.Api.Core;
using SignalLog.Contracts;

namespace SignalLog.Api;

/// <summary>
/// <c>GET</c> on <see cref="QueryRoutes.BarSeriesV1"/>, the backend of the gateway operation <c>get-bar-series</c>
/// (ADR 0024): the OHLC bars of the last-trade prices of several instruments, all of them or only the new ones.
/// </summary>
/// <remarks>Created by the Functions host for each invocation.</remarks>
public sealed partial class GetBarSeries(PriceQueries queries, ILogger<GetBarSeries> logger)
{
    private readonly PriceQueries _queries = queries;
    private readonly ILogger<GetBarSeries> _logger = logger;

    /// <summary>
    /// HTTP 200 with <c>contracts/schemas/query/bar-series/v1.json</c>, with an empty series for an instrument without
    /// ticks; HTTP 400 with problem details that name each wrong parameter. Anonymous at the function level: in Azure,
    /// App Service authentication admits only the gateway's token (ADR 0024); locally there is no gateway.
    /// </summary>
    [Function(nameof(GetBarSeries))]
    public async Task<IActionResult> RunAsync(
        [HttpTrigger(AuthorizationLevel.Anonymous, "get", Route = QueryRoutes.BarSeriesV1)]
        HttpRequest request,
        CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(request);

        RequestResult<BarSeriesRequest> checkedRequest = BarSeriesRequest.Create(
            request.Query[BarParameters.InstrumentIds],
            request.Query[BarParameters.Interval],
            request.Query[BarParameters.Limit],
            request.Query[BarParameters.Since]);
        if (!checkedRequest.IsValid)
        {
            if (_logger.IsEnabled(LogLevel.Information))
            {
                string parameters = string.Join(", ", checkedRequest.Errors.Keys);
                LogRefused(_logger, parameters);
            }

            return QueryAnswers.CreateInvalidBarRequest(checkedRequest.Errors);
        }

        BarSeriesRequest seriesRequest = checkedRequest.Request;
        QueryResult<BarSeriesResponse> result = await _queries.GetBarSeriesAsync(seriesRequest, cancellationToken)
            .ConfigureAwait(false);

        string instrumentIds = string.Join(BarParameters.InstrumentIdSeparator, seriesRequest.InstrumentIds);
        int barCount = result.Response.Series.Sum(static series => series.Bars.Count);
        LogRead(
            _logger,
            barCount,
            seriesRequest.Interval,
            instrumentIds,
            seriesRequest.OldestStart,
            result.DocumentCount,
            result.PartitionCount,
            result.RequestCharge);
        if (result.IsTruncated)
        {
            LogTruncated(_logger, instrumentIds, result.DocumentCount);
        }

        // The contract's JSON options: enums as LAST and REPLAY, timestamps in UTC with Z (ADR 0012, ADR 0017)
        return new JsonResult(result.Response, ContractJson.Options);
    }

    [LoggerMessage(
        EventId = LogEvents.BarSeriesReadId,
        EventName = LogEvents.BarSeriesRead,
        Level = LogLevel.Information,
        Message = "Read {BarCount} bars of {Interval} of {InstrumentIds} since {OldestStart} from {DocumentCount}"
            + " documents in {PartitionCount} partitions for {RequestCharge} RU")]
    private static partial void LogRead(
        ILogger logger,
        int barCount,
        string interval,
        string instrumentIds,
        DateTimeOffset? oldestStart,
        int documentCount,
        int partitionCount,
        double requestCharge);

    [LoggerMessage(
        EventId = LogEvents.BarSeriesTruncatedId,
        EventName = LogEvents.BarSeriesTruncated,
        Level = LogLevel.Warning,
        Message = "The bars of {InstrumentIds} stopped after {DocumentCount} documents: at least one instrument"
            + " reached its share of the most ticks that a request may read")]
    private static partial void LogTruncated(ILogger logger, string instrumentIds, int documentCount);

    [LoggerMessage(
        EventId = LogEvents.BarSeriesRefusedId,
        EventName = LogEvents.BarSeriesRefused,
        Level = LogLevel.Information,
        Message = "Refused a request for the bars of several instruments with wrong parameters: {Parameters}")]
    private static partial void LogRefused(ILogger logger, string parameters);
}
