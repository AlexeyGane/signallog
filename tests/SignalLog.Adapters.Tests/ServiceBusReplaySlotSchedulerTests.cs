using Azure.Messaging.ServiceBus;

using SignalLog.Store;

namespace SignalLog.Adapters.Tests;

// The one scheduler of the replay slots, shared by the API and the adapters (ADR 0024): the message names its slot and
// is scheduled for its start, so duplicate detection of the queue keeps one message per slot.
public sealed class ServiceBusReplaySlotSchedulerTests
{
    [Fact]
    public async Task Schedules_a_message_named_after_its_slot_for_the_start_of_the_slot()
    {
        RecordingSender sender = new();
        DateTimeOffset slot = new(2026, 12, 19, 12, 0, 10, TimeSpan.Zero);

        await new ServiceBusReplaySlotScheduler(sender).ScheduleAsync(slot, TestContext.Current.CancellationToken);

        ServiceBusMessage message = Assert.Single(sender.Messages);
        Assert.Equal("replay-demo-1797681610", message.MessageId);
        Assert.Equal(slot, message.ScheduledEnqueueTime);
        Assert.Empty(message.Body.ToArray());
    }

    // ServiceBusSender has a protected constructor and a virtual SendMessageAsync for tests
    private sealed class RecordingSender : ServiceBusSender
    {
        public List<ServiceBusMessage> Messages { get; } = [];

        public override Task SendMessageAsync(ServiceBusMessage message, CancellationToken cancellationToken = default)
        {
            Messages.Add(message);
            return Task.CompletedTask;
        }
    }
}
