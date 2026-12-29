using System.Diagnostics;

using SignalLog.Contracts;
using SignalLog.Ingestion.Core;

namespace SignalLog.Ingestion.Tests;

// ADR 0007, ADR 0026: one message can hold ticks of several traces. The listener hears every test of this process, so
// the tests look only at the span they started
public sealed class IngestionActivitiesTests
{
    private const string OtherTrace = "00-0af7651916cd43dd8448eb211c80319c-b7ad6b7169203331-01";

    [Fact]
    public void A_message_continues_its_trace_and_links_to_each_other_trace_once()
    {
        using ActivityListener listener = Listen();
        CloudEvent<PriceTickData>[] ticks =
        [
            Ticks.NewEvent(),
            Ticks.NewEvent(traceParent: OtherTrace),
            Ticks.NewEvent(traceParent: OtherTrace),
        ];

        using Activity? activity = IngestionActivities.StartMessage(Ticks.TraceParent, ticks);

        Assert.NotNull(activity);
        Assert.Equal("4bf92f3577b34da6a3ce929d0e0e4736", activity.TraceId.ToHexString());
        Assert.Equal("00f067aa0ba902b7", activity.ParentSpanId.ToHexString());
        Assert.Equal("0af7651916cd43dd8448eb211c80319c", Assert.Single(activity.Links).Context.TraceId.ToHexString());
        Assert.Equal(3, activity.GetTagItem(IngestionActivities.TickCountTag));
    }

    // A message can come without a trace of its own; then its ticks are found through the links
    [Fact]
    public void A_message_without_a_trace_links_to_its_ticks()
    {
        using ActivityListener listener = Listen();

        using Activity? activity = IngestionActivities.StartMessage(null, [Ticks.NewEvent()]);

        Assert.NotNull(activity);
        Assert.Single(activity.Links);
    }

    private static ActivityListener Listen()
    {
        ActivityListener listener = new()
        {
            ShouldListenTo = static source => source.Name == IngestionActivities.SourceName,
            Sample = static (ref ActivityCreationOptions<ActivityContext> _) => ActivitySamplingResult.AllData,
        };
        ActivitySource.AddActivityListener(listener);

        return listener;
    }
}
