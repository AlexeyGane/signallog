using Azure.Messaging.ServiceBus;

using Microsoft.Azure.Functions.Worker;
using Microsoft.Extensions.Logging;

using SignalLog.Contracts;
using SignalLog.Ingestion.Core;
using SignalLog.Observability;

namespace SignalLog.Ingestion;

/// <summary>
/// Stores each tick of the subscription <see cref="ServiceBusEntities.PersistSubscription"/> in Cosmos DB through
/// <see cref="TickPersistenceHandler"/> and settles the message (ADR 0008, ADR 0009).
/// </summary>
/// <remarks>Created by the Functions host for each invocation.</remarks>
public sealed partial class PersistTick(
    TickPersistenceHandler persistenceHandler,
    IngestionMetrics metrics,
    TimeProvider timeProvider,
    ILogger<PersistTick> logger)
{
    private readonly TickPersistenceHandler _persistenceHandler = persistenceHandler;
    private readonly IngestionMetrics _metrics = metrics;
    private readonly TimeProvider _timeProvider = timeProvider;
    private readonly ILogger<PersistTick> _logger = logger;

    // The dead-letter reason of a message that breaks the contract; the description lists the schema errors
    private const string InvalidTickReason = $"Not a {PriceTickEvents.EventType} event";

    /// <summary>
    /// Completes a stored or duplicate tick and dead-letters a message that breaks the contract at once: delivering
    /// it again cannot help. When the store fails, the exception leaves the message unsettled; when its lock expires,
    /// Service Bus delivers it again, and after the subscription's maximum delivery count it goes to the dead-letter
    /// queue (ADR 0009).
    /// </summary>
    [Function(nameof(PersistTick))]
    public async Task RunAsync(
        [ServiceBusTrigger(
            ServiceBusEntities.PriceTicksTopic,
            ServiceBusEntities.PersistSubscription,
            Connection = AppSettings.ServiceBus,
            AutoCompleteMessages = false)]
        ServiceBusReceivedMessage message,
        ServiceBusMessageActions messageActions,
        CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(message);
        ArgumentNullException.ThrowIfNull(messageActions);

        PersistResult result = await _persistenceHandler
            .HandleAsync(message.Body.ToMemory(), cancellationToken)
            .ConfigureAwait(false);
        _metrics.Record(result.Outcome);

        if (result.Outcome == PersistOutcome.Invalid)
        {
            string errors = DeadLetterDescriptions.Of(result.Errors);
            LogDeadLettered(_logger, message.MessageId, errors);
            await messageActions
                .DeadLetterMessageAsync(
                    message,
                    deadLetterReason: InvalidTickReason,
                    deadLetterErrorDescription: errors,
                    cancellationToken: cancellationToken)
                .ConfigureAwait(false);

            return;
        }

        CloudEvent<PriceTickData> tick = result.Tick!;

        // Not for a duplicate: a message that is delivered again would add the time until its redelivery
        if (result.Outcome == PersistOutcome.Stored)
        {
            _metrics.RecordAge(_timeProvider.GetUtcNow() - tick.Data.EventTimeUtc);
        }

        if (_logger.IsEnabled(LogLevel.Information))
        {
            // Locally the trace id is coloured by its value, the same colour as in the adapter and ingress windows
            string traceId = LocalConsole.Highlight(TraceParents.ExtractTraceId(tick.TraceParent));
            if (result.Outcome == PersistOutcome.Stored)
            {
                LogStored(_logger, tick.Id, tick.Data.InstrumentId, traceId);
            }
            else
            {
                LogDuplicate(_logger, tick.Id, tick.Data.InstrumentId, traceId);
            }
        }

        await messageActions.CompleteMessageAsync(message, cancellationToken).ConfigureAwait(false);
    }

    [LoggerMessage(
        EventId = LogEvents.TickStoredId,
        EventName = LogEvents.TickStored,
        Level = LogLevel.Information,
        Message = "Stored tick {EventId} of {InstrumentId} in trace {TraceId}")]
    private static partial void LogStored(ILogger logger, string eventId, string instrumentId, string traceId);

    [LoggerMessage(
        EventId = LogEvents.TickDuplicateId,
        EventName = LogEvents.TickDuplicate,
        Level = LogLevel.Information,
        Message = "Tick {EventId} of {InstrumentId} was already stored, in trace {TraceId}")]
    private static partial void LogDuplicate(ILogger logger, string eventId, string instrumentId, string traceId);

    [LoggerMessage(
        EventId = LogEvents.TickDeadLetteredId,
        EventName = LogEvents.TickDeadLettered,
        Level = LogLevel.Warning,
        Message = "Dead-lettered message {MessageId}, which breaks the contract: {Errors}")]
    private static partial void LogDeadLettered(ILogger logger, string messageId, string errors);
}
