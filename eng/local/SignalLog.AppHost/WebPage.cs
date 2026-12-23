using System.ComponentModel;
using System.Diagnostics;

using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Logging;

namespace SignalLog.AppHost;

/// <summary>Opens the web UI in the default browser when the chain can answer it.</summary>
internal static partial class WebPage
{
    /// <summary>The environment variable in launchSettings.json that turns this on, next to launchBrowser.</summary>
    private const string OpenSetting = "SIGNALLOG_OPEN_WEB";

    private static readonly TimeSpan AnswerTimeout = TimeSpan.FromMinutes(3);

    private static readonly TimeSpan RetryDelay = TimeSpan.FromSeconds(2);

    /// <summary>
    /// Opens the page once per start, after the first answer of the Query API. Running alone is too early: the API
    /// still connects to the database, and the page would only show that it loads. When the API does not answer within
    /// 3 minutes, the page stays closed and the log of the AppHost says so.
    /// </summary>
    public static IResourceBuilder<TResource> OpenWhenApiAnswers<TResource>(
        this IResourceBuilder<TResource> web,
        EndpointReference api)
        where TResource : IResourceWithEndpoints
    {
        if (!web.ApplicationBuilder.Configuration.GetValue<bool>(OpenSetting))
        {
            return web;
        }

        int opened = 0;

        return web.OnResourceReady(async (resource, ready, cancellationToken) =>
        {
            if (Interlocked.Exchange(ref opened, 1) == 1)
            {
                return;
            }

            ILogger logger = ready.Services.GetRequiredService<ILoggerFactory>().CreateLogger(typeof(WebPage));
            string page = resource.GetEndpoint("http").Url;

            if (await AnswersAsync(new Uri($"{api.Url}/v1/prices/latest"), cancellationToken).ConfigureAwait(false))
            {
                Open(page, logger);
            }
            else
            {
                LogNoAnswer(logger, page);
            }
        });
    }

    private static async Task<bool> AnswersAsync(Uri address, CancellationToken cancellationToken)
    {
        using HttpClient client = new() { Timeout = AnswerTimeout };
        long start = Stopwatch.GetTimestamp();

        while (Stopwatch.GetElapsedTime(start) < AnswerTimeout)
        {
            try
            {
                using HttpResponseMessage response = await client
                    .GetAsync(address, cancellationToken)
                    .ConfigureAwait(false);

                if (response.IsSuccessStatusCode)
                {
                    return true;
                }
            }
            catch (HttpRequestException)
            {
                // The Functions host does not listen yet
            }
            catch (TaskCanceledException) when (!cancellationToken.IsCancellationRequested)
            {
                return false;
            }

            await Task.Delay(RetryDelay, cancellationToken).ConfigureAwait(false);
        }

        return false;
    }

    private static void Open(string page, ILogger logger)
    {
        try
        {
            using Process? browser = Process.Start(new ProcessStartInfo(page) { UseShellExecute = true });
        }
        catch (Win32Exception exception)
        {
            LogNoBrowser(logger, page, exception);
        }
    }

    [LoggerMessage(LogLevel.Warning, "The Query API did not answer, so the web UI was not opened: {Page}")]
    private static partial void LogNoAnswer(ILogger logger, string page);

    [LoggerMessage(LogLevel.Warning, "The browser did not start. Open the web UI yourself: {Page}")]
    private static partial void LogNoBrowser(ILogger logger, string page, Exception exception);
}
