using System.Diagnostics;

using SignalLog.Contracts;

namespace SignalLog.Ingestion.Core;

/// <summary>
/// The span of each message in the ingestion (ADR 0007). A run takes messages of several traces, so the span of the run
/// belongs to none of them; this one continues the trace of its message and links to the other traces of its ticks.
/// Nothing is created without a listener, which is the case in Azure.
/// </summary>
public static class IngestionActivities
{
    /// <summary>Name of the source; the OpenTelemetry setup listens to <c>SignalLog.*</c>.</summary>
    public const string SourceName = "SignalLog.Ingestion";

    /// <summary>Name of the span.</summary>
    public const string StoreMessageName = "store ticks";

    /// <summary>
    /// Attribute with the number of ticks, from the semantic conventions of OpenTelemetry for messaging.
    /// </summary>
    public const string TickCountTag = "messaging.batch.message_count";

    private static readonly ActivitySource Source = new(SourceName);

    /// <summary>
    /// Starts the span of a message that was sent in the trace <paramref name="traceParent"/> and holds
    /// <paramref name="ticks"/>; null when nobody listens.
    /// </summary>
    public static Activity? StartMessage(string? traceParent, IReadOnlyList<CloudEvent<PriceTickData>> ticks)
    {
        ArgumentNullException.ThrowIfNull(ticks);

        if (!Source.HasListeners())
        {
            return null;
        }

        ActivityContext parent = Parse(traceParent) ?? default;
        IEnumerable<ActivityLink> links = ticks
            .Select(static tick => tick.TraceParent)
            .Distinct(StringComparer.Ordinal)
            .Select(Parse)
            .OfType<ActivityContext>()
            .Where(context => context.TraceId != parent.TraceId)
            .DistinctBy(static context => context.TraceId)
            .Select(static context => new ActivityLink(context));

        Activity? activity = Source.StartActivity(
            StoreMessageName,
            ActivityKind.Consumer,
            parent,
            tags: null,
            links);

        return activity?.SetTag(TickCountTag, ticks.Count);
    }

    private static ActivityContext? Parse(string? traceParent)
    {
        return ActivityContext.TryParse(traceParent, null, isRemote: true, out ActivityContext context)
            ? context
            : null;
    }
}
