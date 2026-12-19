using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Azure.Functions.Worker;

using SignalLog.Api.Core;
using SignalLog.Contracts;

namespace SignalLog.Api;

/// <summary>
/// <c>POST</c> on <see cref="DemoRoutes.StartV1"/>, the backend of the gateway operation <c>start-demo</c> (ADR 0024):
/// starts the live demo, or joins the one that runs.
/// </summary>
/// <remarks>Created by the Functions host for each invocation.</remarks>
public sealed class StartDemo(DemoLeases leases, DemoAnswers answers)
{
    private readonly DemoLeases _leases = leases;
    private readonly DemoAnswers _answers = answers;

    /// <summary>
    /// HTTP 200 while the demo runs, HTTP 403 when the quota is spent or the demo is turned off; every body is
    /// <c>contracts/schemas/demo/status/v1.json</c>. Anonymous at the function level: in Azure, App Service
    /// authentication admits only the gateway's token (ADR 0024); locally there is no gateway.
    /// </summary>
    [Function(nameof(StartDemo))]
    public async Task<IActionResult> RunAsync(
        [HttpTrigger(AuthorizationLevel.Anonymous, "post", Route = DemoRoutes.StartV1)] HttpRequest request,
        CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(request);

        DemoResult result = await _leases.StartAsync(cancellationToken).ConfigureAwait(false);

        return await _answers.AnswerAsync(nameof(StartDemo), result, cancellationToken).ConfigureAwait(false);
    }
}
