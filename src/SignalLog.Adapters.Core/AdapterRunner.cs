using System.Diagnostics;

using SignalLog.Contracts;

namespace SignalLog.Adapters.Core;

/// <summary>
/// One run of an adapter: reads the ticks of its source, wraps each in a <c>signallog.price.tick.v1</c> event and
/// publishes them. Every event of a run carries the run's <c>traceparent</c>, so one trace follows the run from the
/// adapter through ingestion (ADR 0007, ADR 0012).
/// </summary>
public sealed class AdapterRunner
{
    /// <summary>Activity source of the adapters, for OpenTelemetry (ADR 0007).</summary>
    public static readonly ActivitySource ActivitySource = new("SignalLog.Adapters");

    private readonly IMarketDataSource _source;
    private readonly ITickPublisher _publisher;
    private readonly TimeProvider _timeProvider;

    /// <summary>Creates a runner for one source.</summary>
    public AdapterRunner(IMarketDataSource source, ITickPublisher publisher, TimeProvider timeProvider)
    {
        ArgumentNullException.ThrowIfNull(source);
        ArgumentNullException.ThrowIfNull(publisher);
        ArgumentNullException.ThrowIfNull(timeProvider);

        _source = source;
        _publisher = publisher;
        _timeProvider = timeProvider;
    }

    /// <summary>Runs once: read, wrap, publish.</summary>
    public async Task<AdapterRunResult> RunAsync(CancellationToken cancellationToken)
    {
        using Activity activity = StartRun();
        string traceParent = GetTraceParent(activity);
        string source = GetEventSource();

        IReadOnlyList<PriceTickData> ticks = await _source.GetTicksAsync(cancellationToken).ConfigureAwait(false);
        List<CloudEvent<PriceTickData>> events = new(ticks.Count);
        foreach (PriceTickData tick in ticks)
        {
            events.Add(PriceTickEvents.Create(tick, source, traceParent, _timeProvider));
        }

        PublishResult result = await _publisher.PublishAsync(events, cancellationToken).ConfigureAwait(false);
        _ = activity.SetTag("signallog.published", result.Accepted);

        return new AdapterRunResult(result.Accepted, result.Rejected, activity.TraceId.ToHexString());
    }

    /// <summary>
    /// Runs over a stream of envelopes of the source: wraps the ticks of each and publishes it as it comes, in one
    /// trace for the run. The first failure stops the run.
    /// </summary>
    /// <param name="envelopes">The ticks of each envelope, given when the envelope is due.</param>
    /// <param name="maxInFlight">
    /// How many envelopes may be on their way at once, so that a slow answer does not hold up the next one. They can
    /// then arrive out of order, which the store allows: the order key decides which price is the latest (ADR 0008).
    /// </param>
    /// <param name="onPublished">Called after each published envelope, from several threads at once.</param>
    /// <param name="cancellationToken">Cancels the run.</param>
    public async Task<AdapterRunResult> RunAsync(
        IAsyncEnumerable<IReadOnlyList<PriceTickData>> envelopes,
        int maxInFlight,
        Action<PublishResult> onPublished,
        CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(envelopes);
        ArgumentNullException.ThrowIfNull(onPublished);

        using Activity activity = StartRun();
        string traceParent = GetTraceParent(activity);
        string source = GetEventSource();

        int accepted = 0;
        int rejected = 0;
        ParallelOptions options = new() { MaxDegreeOfParallelism = maxInFlight, CancellationToken = cancellationToken };
        await Parallel.ForEachAsync(envelopes, options, async (ticks, cancellation) =>
        {
            CloudEvent<PriceTickData>[] events =
                [.. ticks.Select(tick => PriceTickEvents.Create(tick, source, traceParent, _timeProvider))];
            PublishResult result = await _publisher.PublishAsync(events, cancellation).ConfigureAwait(false);

            // Up to maxInFlight bodies run at once, on different threads of the pool [ms-parallel-foreachasync].
            // accepted += 2 would be three steps: load, add, store. Two bodies that both load 7 would both store 9, and
            // two ticks would be missing from the count; Add is one atomic operation [ms-interlocked]
            // [ms-parallel-foreachasync]: https://learn.microsoft.com/dotnet/api/system.threading.tasks.parallel.foreachasync
            // [ms-interlocked]: https://learn.microsoft.com/dotnet/api/system.threading.interlocked
            _ = Interlocked.Add(ref accepted, result.Accepted);
            _ = Interlocked.Add(ref rejected, result.Rejected);
            onPublished(result);
        }).ConfigureAwait(false);

        _ = activity.SetTag("signallog.published", accepted);

        return new AdapterRunResult(accepted, rejected, activity.TraceId.ToHexString());
    }

    private Activity StartRun()
    {
        // Without a listener StartActivity returns null; a plain Activity still gives the run a W3C trace context,
        // joined to the ambient one (the function invocation) when there is one.
        Activity activity = ActivitySource.StartActivity("AdapterRun") ?? new Activity("AdapterRun").Start();

        return activity.SetTag("signallog.adapter", _source.AdapterId);
    }

    private static string GetTraceParent(Activity activity)
    {
        return activity.Id ?? throw new InvalidOperationException("The adapter run has no trace context.");
    }

    private string GetEventSource()
    {
        return "/adapters/" + _source.AdapterId;
    }
}
