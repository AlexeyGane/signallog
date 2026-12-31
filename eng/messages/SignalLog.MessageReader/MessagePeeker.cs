using System.Runtime.CompilerServices;

using Azure.Identity;
using Azure.Messaging.ServiceBus;

using SignalLog.Contracts;

namespace SignalLog.MessageReader;

/// <summary>
/// Reads messages without taking them: a peek locks nothing, removes nothing and does not count as a delivery
/// [ms-service-bus-browsing].
/// </summary>
/// <seealso href="https://learn.microsoft.com/azure/service-bus-messaging/message-browsing">[ms-service-bus-browsing]</seealso>
public static class MessagePeeker
{
    /// <summary>The oldest messages of the subscription persist or of its dead-letter queue.</summary>
    public static async Task<IReadOnlyList<MessageSnapshot>> PeekAsync(
        ReaderOptions options,
        CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(options);

        ServiceBusClient client = CreateClient(options);
        await using ConfiguredAsyncDisposable clientScope = client.ConfigureAwait(false);
        ServiceBusReceiver receiver = client.CreateReceiver(
            ServiceBusEntities.PriceTicksTopic,
            ServiceBusEntities.PersistSubscription,
            new ServiceBusReceiverOptions { SubQueue = options.IsDeadLetter ? SubQueue.DeadLetter : SubQueue.None });
        await using ConfiguredAsyncDisposable receiverScope = receiver.ConfigureAwait(false);

        // A call may return fewer messages than there are; only an empty answer is the end
        List<MessageSnapshot> messages = [];
        while (messages.Count < options.First)
        {
            IReadOnlyList<ServiceBusReceivedMessage> peeked = await receiver
                .PeekMessagesAsync(options.First - messages.Count, cancellationToken: cancellationToken)
                .ConfigureAwait(false);
            if (peeked.Count == 0)
            {
                break;
            }

            messages.AddRange(peeked.Select(MessageSnapshot.From));
        }

        return messages;
    }

    private static ServiceBusClient CreateClient(ReaderOptions options)
    {
        if (options.FullyQualifiedNamespace is not null)
        {
            return new ServiceBusClient(options.FullyQualifiedNamespace, new AzureCliCredential());
        }

        string connection = Environment.GetEnvironmentVariable(ReaderOptions.ConnectionVariable)
            ?? throw new InvalidOperationException($"Set {ReaderOptions.ConnectionVariable} or name a namespace.");

        return new ServiceBusClient(connection);
    }
}
