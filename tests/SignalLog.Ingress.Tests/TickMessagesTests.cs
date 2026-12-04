using Azure.Messaging.ServiceBus;

using SignalLog.Contracts;
using SignalLog.Contracts.Validation;
using SignalLog.Ingress.Core;

namespace SignalLog.Ingress.Tests;

// The message the ingress sends: the body unchanged, MessageId for duplicate detection (ADR 0009), trace context
public sealed class TickMessagesTests
{
    [Fact]
    public void The_message_carries_the_body_the_id_the_type_and_the_trace_context()
    {
        byte[] body = Ticks.Serialize(Ticks.NewEvent());
        const string id = "01a1b54a-366b-7c2e-9a41-5f0e8c2a7b19";
        AcceptedTick tick = new(id, PriceTickEvents.EventType, Ticks.TraceParent, body);

        ServiceBusMessage message = TickMessages.Create(tick);

        Assert.Equal(body, message.Body.ToArray());
        Assert.Equal(tick.Id, message.MessageId);
        Assert.Equal(CloudEventMediaTypes.StructuredJson, message.ContentType);
        Assert.Equal(PriceTickEvents.EventType, message.Subject);
        Assert.Equal(Ticks.TraceParent, message.ApplicationProperties[TickMessages.TraceParentProperty]);
    }

    [Fact]
    public void Price_ticks_go_to_the_topic_of_adr_0009()
    {
        Assert.Equal("price-ticks", TickMessages.Topic);
    }
}
