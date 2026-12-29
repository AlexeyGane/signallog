using System.Diagnostics;
using System.Text.Json;

using Azure.Messaging.ServiceBus;

using Microsoft.Extensions.Options;

using SignalLog.Contracts;
using SignalLog.Ingress.Core;

namespace SignalLog.Ingress.IntegrationTests;

// The ingress against a real broker: the topology of ADR 0009 and duplicate detection on MessageId. Other messages
// on the subscriptions (a running adapter, earlier runs) are only peeked, never received, and stay for their consumer.
public sealed class IngressServiceBusTests : IClassFixture<ServiceBusFixture>
{
    private const string TraceParent = "00-4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902b7-01";
    // Messages per peek; the emulator holds a few hundred at most, so a few round trips read a subscription
    private const int PeekBatchSize = 100;

    private static readonly TimeSpan Wait = TimeSpan.FromSeconds(20);

    private readonly ServiceBusFixture _fixture;

    public IngressServiceBusTests(ServiceBusFixture fixture)
    {
        _fixture = fixture;
    }

    [Fact]
    public async Task An_accepted_tick_reaches_the_subscription_unchanged()
    {
        ServiceBusClient client = _fixture.RequireClient();
        CancellationToken cancellationToken = TestContext.Current.CancellationToken;
        await using ServiceBusSender sender = client.CreateSender(TickMessages.Topic);
        await using ServiceBusReceiver receiver =
            client.CreateReceiver(TickMessages.Topic, ServiceBusEntities.PersistSubscription);
        CloudEvent<PriceTickData> tick = NewEvent();
        byte[] body = JsonSerializer.SerializeToUtf8Bytes(tick, ContractJson.Options);

        TickIngressHandler ingress = NewIngress(sender);

        IngressResult result = await ingress.HandleAsync(
            CloudEventMediaTypes.StructuredJson, TraceParent, body, cancellationToken);

        Assert.Equal(IngressOutcome.Accepted, result.Outcome);
        ServiceBusReceivedMessage message = Assert.Single(await PeekAsync(receiver, tick.Id, Wait, cancellationToken));
        Assert.Equal(body, message.Body.ToArray());
        Assert.Equal(CloudEventMediaTypes.StructuredJson, message.ContentType);
        Assert.Equal(PriceTickEvents.EventType, message.Subject);
        Assert.Equal(TraceParent, message.ApplicationProperties[TickMessageProperties.TraceParent]);
    }

    [Fact]
    public async Task A_tick_sent_twice_is_delivered_once()
    {
        ServiceBusClient client = _fixture.RequireClient();
        CancellationToken cancellationToken = TestContext.Current.CancellationToken;
        await using ServiceBusSender sender = client.CreateSender(TickMessages.Topic);
        await using ServiceBusReceiver receiver =
            client.CreateReceiver(TickMessages.Topic, ServiceBusEntities.PersistSubscription);
        TickIngressHandler ingress = NewIngress(sender);
        CloudEvent<PriceTickData> tick = NewEvent();
        byte[] body = JsonSerializer.SerializeToUtf8Bytes(tick, ContractJson.Options);

        // The adapter retries the same event after a failed answer; the topic keeps one copy within the window
        IngressResult first = await ingress.HandleAsync(
            CloudEventMediaTypes.StructuredJson, TraceParent, body, cancellationToken);
        IngressResult second = await ingress.HandleAsync(
            CloudEventMediaTypes.StructuredJson, TraceParent, body, cancellationToken);
        Assert.Equal(IngressOutcome.Accepted, first.Outcome);
        Assert.Equal(IngressOutcome.Accepted, second.Outcome);

        Assert.NotEmpty(await PeekAsync(receiver, tick.Id, Wait, cancellationToken));
        await Task.Delay(TimeSpan.FromSeconds(3), cancellationToken);
        Assert.Single(await PeekAsync(receiver, tick.Id, TimeSpan.Zero, cancellationToken));
    }

    [Fact]
    public async Task An_invalid_tick_never_reaches_the_topic()
    {
        ServiceBusClient client = _fixture.RequireClient();
        CancellationToken cancellationToken = TestContext.Current.CancellationToken;
        await using ServiceBusSender sender = client.CreateSender(TickMessages.Topic);
        await using ServiceBusReceiver receiver =
            client.CreateReceiver(TickMessages.Topic, ServiceBusEntities.PersistSubscription);
        CloudEvent<PriceTickData> tick = NewEvent() with { Source = "replay" };
        byte[] body = JsonSerializer.SerializeToUtf8Bytes(tick, ContractJson.Options);

        TickIngressHandler ingress = NewIngress(sender);

        IngressResult result = await ingress.HandleAsync(
            CloudEventMediaTypes.StructuredJson, TraceParent, body, cancellationToken);

        Assert.Equal(IngressOutcome.Invalid, result.Outcome);
        Assert.Empty(await PeekAsync(receiver, tick.Id, TimeSpan.FromSeconds(5), cancellationToken));
    }

    [Fact]
    public async Task An_envelope_sent_twice_is_delivered_once_with_its_properties()
    {
        ServiceBusClient client = _fixture.RequireClient();
        CancellationToken cancellationToken = TestContext.Current.CancellationToken;
        await using ServiceBusSender sender = client.CreateSender(TickMessages.Topic);
        await using ServiceBusReceiver receiver =
            client.CreateReceiver(TickMessages.Topic, ServiceBusEntities.PersistSubscription);
        TickIngressHandler ingress = NewIngress(sender);
        byte[] body = JsonSerializer.SerializeToUtf8Bytes(
            new[] { NewEvent(), NewEvent() with { Source = "replay" }, NewEvent() },
            ContractJson.Options);

        // The second event breaks the contract: it travels apart, with an id made of the request and its index
        IngressResult first = await ingress.HandleAsync(
            CloudEventMediaTypes.BatchJson, TraceParent, body, cancellationToken);
        _ = await ingress.HandleAsync(CloudEventMediaTypes.BatchJson, TraceParent, body, cancellationToken);
        Assert.Equal(2, first.AcceptedTicks);
        Assert.Equal(1, first.RejectedTicks);

        string goodId = TickMessageBody.ComputeId(
            JsonSerializer.SerializeToUtf8Bytes(
                new[] { first.Ticks[0].Tick, first.Ticks[2].Tick }, ContractJson.Options));
        string badId = $"{TickMessageBody.ComputeId(body)}/1";
        Assert.NotEmpty(await PeekAsync(receiver, badId, Wait, cancellationToken));
        await Task.Delay(TimeSpan.FromSeconds(3), cancellationToken);
        Assert.Single(await PeekAsync(receiver, badId, TimeSpan.Zero, cancellationToken));
        ServiceBusReceivedMessage envelope =
            Assert.Single(await PeekAsync(receiver, goodId, TimeSpan.Zero, cancellationToken));
        Assert.Equal(CloudEventMediaTypes.BatchJson, envelope.ContentType);
        Assert.Equal(ContentEncodings.Gzip, envelope.ApplicationProperties[TickMessageProperties.ContentEncoding]);
        Assert.Equal(2, envelope.ApplicationProperties[TickMessageProperties.TickCount]);
        Assert.Equal(TraceParent, envelope.ApplicationProperties[TickMessageProperties.TraceParent]);
    }

    private static TickIngressHandler NewIngress(ServiceBusSender sender)
    {
        return new TickIngressHandler(new ServiceBusTickSender(sender), Options.Create(new EnvelopeOptions()));
    }

    // Peeks the whole subscription until a message with this id shows up or the wait ends. Peeking neither locks nor
    // counts a delivery, so other messages (a running adapter, earlier runs) are left as they are for their consumer.
    private static async Task<IReadOnlyList<ServiceBusReceivedMessage>> PeekAsync(
        ServiceBusReceiver receiver,
        string messageId,
        TimeSpan wait,
        CancellationToken cancellationToken)
    {
        long start = Stopwatch.GetTimestamp();
        while (true)
        {
            List<ServiceBusReceivedMessage> found = [];
            long sequence = 0;
            while (true)
            {
                IReadOnlyList<ServiceBusReceivedMessage> batch =
                    await receiver.PeekMessagesAsync(PeekBatchSize, sequence, cancellationToken);
                if (batch.Count == 0)
                {
                    break;
                }

                found.AddRange(batch.Where(m => m.MessageId == messageId));
                sequence = batch[^1].SequenceNumber + 1;
            }

            if (found.Count > 0 || Stopwatch.GetElapsedTime(start) >= wait)
            {
                return found;
            }

            await Task.Delay(TimeSpan.FromMilliseconds(500), cancellationToken);
        }
    }

    // A new UUIDv7 per test, so runs never collide in the duplicate detection window
    private static CloudEvent<PriceTickData> NewEvent()
    {
        TimeProvider time = TimeProvider.System;
        PriceTickData data = new()
        {
            InstrumentId = "NDEX.TFM.2027-01",
            Price = 31.425m,
            Currency = "EUR",
            Unit = "MWh",
            PriceType = PriceType.Last,
            SourceKind = SourceKind.Replay,
            EventTimeUtc = time.GetUtcNow(),
        };

        return PriceTickEvents.Create(data, "/adapters/replay", TraceParent, time);
    }
}
