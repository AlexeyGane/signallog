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

        await _publisher.PublishAsync(events, cancellationToken).ConfigureAwait(false);
        _ = activity.SetTag("signallog.published", events.Count);
        return new AdapterRunResult(events.Count, activity.TraceId.ToHexString());
    }

    /// <summary>
    /// Runs over a stream of ticks of the source: wraps and publishes each tick as it comes, in one trace for the run.
    /// The first failure stops the run.
    /// </summary>
    /// <param name="ticks">The ticks, each given when it is due.</param>
    /// <param name="maxInFlight">
    /// How many ticks may be on their way at once, so that a slow answer does not hold up the next tick. They can then
    /// arrive out of order, which the store allows: the order key decides which price is the latest (ADR 0008).
    /// </param>
    /// <param name="onPublished">Called after each published tick, from several threads at once.</param>
    /// <param name="cancellationToken">Cancels the run.</param>
    public async Task<AdapterRunResult> RunAsync(
        IAsyncEnumerable<PriceTickData> ticks,
        int maxInFlight,
        Action onPublished,
        CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(ticks);
        ArgumentNullException.ThrowIfNull(onPublished);

        using Activity activity = StartRun();
        string traceParent = GetTraceParent(activity);
        string source = GetEventSource();

        int published = 0;
        ParallelOptions options = new() { MaxDegreeOfParallelism = maxInFlight, CancellationToken = cancellationToken };
        await Parallel.ForEachAsync(ticks, options, async (tick, cancellation) =>
        {
            CloudEvent<PriceTickData> tickEvent = PriceTickEvents.Create(tick, source, traceParent, _timeProvider);
            await _publisher.PublishAsync([tickEvent], cancellation).ConfigureAwait(false);

            // Up to maxInFlight bodies run at once, on different threads of the pool [ms-parallel-foreachasync].
            // published++ would be three steps: load, add, store. Two bodies that both load 7 would both store 8, and
            // one tick would be missing from the count; Increment is one atomic operation [ms-interlocked]
            // [ms-parallel-foreachasync]: https://learn.microsoft.com/dotnet/api/system.threading.tasks.parallel.foreachasync
            // [ms-interlocked]: https://learn.microsoft.com/dotnet/api/system.threading.interlocked
            _ = Interlocked.Increment(ref published);
            onPublished();
        }).ConfigureAwait(false);

        _ = activity.SetTag("signallog.published", published);

        return new AdapterRunResult(published, activity.TraceId.ToHexString());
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
