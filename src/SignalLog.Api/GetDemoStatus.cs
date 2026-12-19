using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Azure.Functions.Worker;

using SignalLog.Api.Core;
using SignalLog.Contracts;

namespace SignalLog.Api;

/// <summary>
/// <c>GET</c> on <see cref="DemoRoutes.StatusV1"/>, the backend of the gateway operation <c>get-demo-status</c>
/// (ADR 0024): whether the live demo runs and how much of the quota is left today. Only reads.
/// </summary>
/// <remarks>Created by the Functions host for each invocation.</remarks>
public sealed class GetDemoStatus(DemoLeases leases)
{
    private readonly DemoLeases _leases = leases;

    /// <summary>
    /// HTTP 200 with <c>contracts/schemas/demo/status/v1.json</c>. Anonymous at the function level: in Azure, App
    /// Service authentication admits only the gateway's token (ADR 0024); locally there is no gateway.
    /// </summary>
    [Function(nameof(GetDemoStatus))]
    public async Task<IActionResult> RunAsync(
        [HttpTrigger(AuthorizationLevel.Anonymous, "get", Route = DemoRoutes.StatusV1)] HttpRequest request,
        CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(request);

        DemoStatusResponse status = await _leases.GetStatusAsync(cancellationToken).ConfigureAwait(false);

        return new JsonResult(status, ContractJson.Options);
    }
}
