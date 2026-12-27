using Azure.Messaging.ServiceBus;

using Grpc.Core;

using Microsoft.Azure.Functions.Worker;
using Microsoft.Extensions.Logging;

using SignalLog.Contracts;
using SignalLog.Ingestion.Core;
using SignalLog.Observability;

namespace SignalLog.Ingestion;

/// <summary>
/// Stores the ticks of the subscription <see cref="ServiceBusEntities.PersistSubscription"/> in Cosmos DB through
/// <see cref="TickMessageHandler"/> and settles each message on its own (ADR 0008, ADR 0009). A message holds one tick
/// or an envelope of ticks (ADR 0026); <c>maxMessageBatchSize</c> in host.json limits the messages of one run.
/// </summary>
/// <remarks>Created by the Functions host for each invocation.</remarks>
public sealed partial class PersistTick(
    TickMessageHandler messageHandler,
    IngestionMetrics metrics,
    TimeProvider timeProvider,
    ILogger<PersistTick> logger)
{
    private readonly TickMessageHandler _messageHandler = messageHandler;
    private readonly IngestionMetrics _metrics = metrics;
    private readonly TimeProvider _timeProvider = timeProvider;
    private readonly ILogger<PersistTick> _logger = logger;

    // The dead-letter reason of a message that breaks the contract; the description lists the schema errors
    private const string InvalidTickReason = $"Not a {PriceTickEvents.EventType} event";

    // In the log when the body could not be read, so it has no id
    private const string NoEnvelopeId = "none";

    /// <summary>
    /// Completes a message whose ticks are all stored, and dead-letters one with a tick that breaks the contract:
    /// delivering it again cannot help. A message that the store did not take stays unsettled; when its lock expires,
    /// Service Bus delivers it again, and after the subscription's maximum delivery count it goes to the dead-letter
    /// queue (ADR 0009). The other messages of the run do not wait for it.
    /// </summary>
    [Function(nameof(PersistTick))]
    public async Task RunAsync(
        [ServiceBusTrigger(
            ServiceBusEntities.PriceTicksTopic,
            ServiceBusEntities.PersistSubscription,
            Connection = AppSettings.ServiceBus,
            IsBatched = true,
            AutoCompleteMessages = false)]
        ServiceBusReceivedMessage[] messages,
        ServiceBusMessageActions messageActions,
        CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(messages);
        ArgumentNullException.ThrowIfNull(messageActions);

        IReadOnlyList<MessageResult> results = await _messageHandler
            .HandleAsync([.. messages.Select(static message => ToTickMessage(message))], cancellationToken)
            .ConfigureAwait(false);

        for (int i = 0; i < messages.Length; i++)
        {
            Report(messages[i], results[i]);
            await SettleAsync(messages[i], results[i], messageActions, cancellationToken).ConfigureAwait(false);
        }
    }

    private static TickMessage ToTickMessage(ServiceBusReceivedMessage message)
    {
        return new TickMessage(
            message.Body.ToMemory(),
            message.ContentType,
            message.ApplicationProperties.GetValueOrDefault(TickMessageProperties.ContentEncoding) as string,
            message.ApplicationProperties.GetValueOrDefault(TickMessageProperties.TraceParent) as string);
    }

    private async Task SettleAsync(
        ServiceBusReceivedMessage message,
        MessageResult result,
        ServiceBusMessageActions messageActions,
        CancellationToken cancellationToken)
    {
        try
        {
            switch (result.Settlement)
            {
                case MessageSettlement.Complete:
                    await messageActions.CompleteMessageAsync(message, cancellationToken).ConfigureAwait(false);
                    break;

                case MessageSettlement.DeadLetter:
                    await messageActions
                        .DeadLetterMessageAsync(
                            message,
                            deadLetterReason: InvalidTickReason,
                            deadLetterErrorDescription: DeadLetterDescriptions.Of(result.Errors),
                            cancellationToken: cancellationToken)
                        .ConfigureAwait(false);
                    break;

                default:
                    break;
            }
        }
        catch (RpcException exception) when (!cancellationToken.IsCancellationRequested)
        {
            // The worker settles through the host over gRPC. A lost lock is the usual reason; the message comes again and
            // is a duplicate then, so the other messages of the run go on
            LogNotSettled(_logger, exception, message.MessageId);
        }
    }

    private void Report(ServiceBusReceivedMessage message, MessageResult result)
    {
        _metrics.Record(result);

        string envelopeId = result.EnvelopeId is null ? NoEnvelopeId : TickMessageBody.ShortenId(result.EnvelopeId);
        if (result.Failure is not null)
        {
            LogNotStored(_logger, result.Failure, message.MessageId, envelopeId, message.DeliveryCount);
        }
        else if (result.InvalidTicks > 0)
        {
            string errors = DeadLetterDescriptions.Of(result.Errors);
            LogDeadLettered(_logger, message.MessageId, envelopeId, result.InvalidTicks, errors);
        }

        DateTimeOffset now = _timeProvider.GetUtcNow();
        bool logsTicks = _logger.IsEnabled(LogLevel.Information);
        foreach ((CloudEvent<PriceTickData> tick, PersistOutcome outcome) in result.Ticks)
        {
            // Not for a duplicate: a message that is delivered again would add the time until its redelivery
            if (outcome == PersistOutcome.Stored)
            {
                _metrics.RecordAge(now - tick.Data.EventTimeUtc);
            }

            if (logsTicks)
            {
                LogTick(tick, outcome, envelopeId);
            }
        }
    }

    private void LogTick(CloudEvent<PriceTickData> tick, PersistOutcome outcome, string envelopeId)
    {
        // Locally the trace id is coloured by its value, the same colour as in the adapter and ingress windows
        string traceId = LocalConsole.Highlight(TraceParents.ExtractTraceId(tick.TraceParent));
        switch (outcome)
        {
            case PersistOutcome.Stored:
                LogStored(_logger, tick.Id, tick.Data.InstrumentId, envelopeId, traceId);
                break;

            case PersistOutcome.Duplicate or PersistOutcome.Resent:
                LogDuplicate(_logger, tick.Id, tick.Data.InstrumentId, outcome, envelopeId, traceId);
                break;

            // The message is already logged as an error
            default:
                break;
        }
    }

    [LoggerMessage(
        EventId = LogEvents.TickStoredId,
        EventName = LogEvents.TickStored,
        Level = LogLevel.Information,
        Message = "Stored tick {EventId} of {InstrumentId} from envelope {EnvelopeId} in trace {TraceId}")]
    private static partial void LogStored(
        ILogger logger,
        string eventId,
        string instrumentId,
        string envelopeId,
        string traceId);

    [LoggerMessage(
        EventId = LogEvents.TickDuplicateId,
        EventName = LogEvents.TickDuplicate,
        Level = LogLevel.Information,
        Message = "Tick {EventId} of {InstrumentId} was already stored ({Outcome}), "
            + "from envelope {EnvelopeId} in trace {TraceId}")]
    private static partial void LogDuplicate(
        ILogger logger,
        string eventId,
        string instrumentId,
        PersistOutcome outcome,
        string envelopeId,
        string traceId);

    [LoggerMessage(
        EventId = LogEvents.TickDeadLetteredId,
        EventName = LogEvents.TickDeadLettered,
        Level = LogLevel.Warning,
        Message = "Dead-lettered message {MessageId}, envelope {EnvelopeId}: "
            + "{InvalidTicks} ticks break the contract: {Errors}")]
    private static partial void LogDeadLettered(
        ILogger logger,
        string messageId,
        string envelopeId,
        int invalidTicks,
        string errors);

    [LoggerMessage(
        EventId = LogEvents.MessageNotStoredId,
        EventName = LogEvents.MessageNotStored,
        Level = LogLevel.Error,
        Message = "Message {MessageId}, envelope {EnvelopeId}, is not stored at delivery {DeliveryCount}")]
    private static partial void LogNotStored(
        ILogger logger,
        Exception exception,
        string messageId,
        string envelopeId,
        int deliveryCount);

    [LoggerMessage(
        EventId = LogEvents.MessageNotSettledId,
        EventName = LogEvents.MessageNotSettled,
        Level = LogLevel.Warning,
        Message = "Message {MessageId} could not be settled and is delivered again")]
    private static partial void LogNotSettled(ILogger logger, Exception exception, string messageId);
}
