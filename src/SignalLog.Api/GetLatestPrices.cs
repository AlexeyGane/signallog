using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Azure.Functions.Worker;
using Microsoft.Extensions.Logging;

using SignalLog.Api.Core;
using SignalLog.Contracts;

namespace SignalLog.Api;

/// <summary>
/// <c>GET</c> on <see cref="QueryRoutes.LatestPricesV1"/>, the backend of the gateway operation
/// <c>get-latest-prices</c> (ADR 0024): the newest price of each type of each instrument.
/// </summary>
/// <remarks>Created by the Functions host for each invocation.</remarks>
public sealed partial class GetLatestPrices(PriceQueries queries, ILogger<GetLatestPrices> logger)
{
    private readonly PriceQueries _queries = queries;
    private readonly ILogger<GetLatestPrices> _logger = logger;

    /// <summary>
    /// HTTP 200 with <c>contracts/schemas/query/latest-prices/v1.json</c>. Anonymous at the function level: in Azure,
    /// App Service authentication admits only the gateway's token (ADR 0024); locally there is no gateway.
    /// </summary>
    [Function(nameof(GetLatestPrices))]
    public async Task<IActionResult> RunAsync(
        [HttpTrigger(AuthorizationLevel.Anonymous, "get", Route = QueryRoutes.LatestPricesV1)]
        HttpRequest request,
        CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(request);

        QueryResult<LatestPricesResponse> result = await _queries.GetLatestPricesAsync(cancellationToken)
            .ConfigureAwait(false);
        LogRead(_logger, result.Response.Prices.Count, result.DocumentCount, result.RequestCharge);

        // The contract's JSON options: enums as LAST and REPLAY, timestamps in UTC with Z (ADR 0012, ADR 0017)
        return new JsonResult(result.Response, ContractJson.Options);
    }

    [LoggerMessage(
        EventId = LogEvents.LatestPricesReadId,
        EventName = LogEvents.LatestPricesRead,
        Level = LogLevel.Information,
        Message = "Read {PriceCount} latest prices of {InstrumentCount} instruments for {RequestCharge} RU")]
    private static partial void LogRead(ILogger logger, int priceCount, int instrumentCount, double requestCharge);
}
