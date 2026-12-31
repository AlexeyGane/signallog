using System.Diagnostics;

using Microsoft.Azure.Cosmos;
using Microsoft.Extensions.Options;

using SignalLog.Contracts;
using SignalLog.Contracts.Validation;
using SignalLog.Store;

namespace SignalLog.Ingestion.Core;

/// <summary>
/// Stores the messages of one run of the ingestion (ADR 0008): every tick once in the history, then the newest price of
/// each instrument with one write for all messages together. Every step is idempotent, so a message that is delivered
/// again does the same work without a second document (ADR 0009).
/// </summary>
/// <remarks>
/// One message never fails because of another one. The result says for each message how to settle it.
/// </remarks>
public sealed class TickMessageHandler
{
    private readonly ITickStore _store;
    private readonly TimeProvider _timeProvider;
    private readonly PersistOptions _options;

    /// <summary>Creates the handler over <paramref name="store"/>.</summary>
    public TickMessageHandler(ITickStore store, TimeProvider timeProvider, IOptions<PersistOptions> options)
    {
        ArgumentNullException.ThrowIfNull(store);
        ArgumentNullException.ThrowIfNull(timeProvider);
        ArgumentNullException.ThrowIfNull(options);

        _store = store;
        _timeProvider = timeProvider;
        _options = options.Value;
    }

    /// <summary>
    /// Handles the messages and returns one result for each, in the same order. Throws only when the host stops the run
    /// with <paramref name="cancellationToken"/>; then no message is settled, and all are delivered again.
    /// </summary>
    public async Task<IReadOnlyList<MessageResult>> HandleAsync(
        IReadOnlyList<TickMessage> messages,
        CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(messages);

        using CancellationTokenSource historyTimeout = new(_options.HistoryTimeLimit, _timeProvider);
        using CancellationTokenSource totalTimeout = new(_options.TotalTimeLimit, _timeProvider);
        using CancellationTokenSource history =
            CancellationTokenSource.CreateLinkedTokenSource(cancellationToken, historyTimeout.Token);
        using CancellationTokenSource total =
            CancellationTokenSource.CreateLinkedTokenSource(cancellationToken, totalTimeout.Token);

        MessageResult[] results = new MessageResult[messages.Count];
        for (int i = 0; i < messages.Count; i++)
        {
            results[i] = await StoreAsync(messages[i], history.Token).ConfigureAwait(false);
            cancellationToken.ThrowIfCancellationRequested();
        }

        await UpdateLatestAsync(results, total.Token).ConfigureAwait(false);
        cancellationToken.ThrowIfCancellationRequested();

        return results;
    }

    private async Task<MessageResult> StoreAsync(TickMessage message, CancellationToken cancellationToken)
    {
        ReadOnlyMemory<byte> content;
        try
        {
            content = TickMessageBody.Decompress(message.Body, message.ContentEncoding, _options.MaxBodyBytes);
        }
        catch (InvalidDataException exception)
        {
            return new MessageResult(null, [], 1, [exception.Message], null);
        }

        string envelopeId = TickMessageBody.ComputeId(content.Span);
        TickBody body = TickBodyReader.Read(content, message.ContentType);
        using Activity? activity = IngestionActivities.StartMessage(message.TraceParent, body.Ticks);

        // By id, so the result can follow the order of the body whatever the order of the writes
        Dictionary<string, PersistOutcome> outcomes = new(body.Ticks.Count, StringComparer.Ordinal);
        Exception? failure = null;
        try
        {
            foreach (PriceTickDocument[] group in GroupByPartition(body.Ticks, envelopeId))
            {
                await StoreGroupAsync(group, envelopeId, outcomes, cancellationToken).ConfigureAwait(false);
            }
        }
        catch (Exception exception) when (IsStoreFailure(exception))
        {
            failure = exception;
            _ = activity?.SetStatus(ActivityStatusCode.Error, exception.Message);
        }

        // A second tick with the same id in one body gets the outcome of the first, and is a duplicate if that is
        // stored
        HashSet<string> seen = new(StringComparer.Ordinal);
        List<TickOutcome> ticks = new(body.Ticks.Count);
        foreach (CloudEvent<PriceTickData> tick in body.Ticks)
        {
            PersistOutcome outcome = outcomes.GetValueOrDefault(tick.Id, PersistOutcome.NotStored);
            bool isRepeated = !seen.Add(tick.Id);
            ticks.Add(new TickOutcome(
                tick,
                isRepeated && outcome == PersistOutcome.Stored ? PersistOutcome.Duplicate : outcome));
        }

        return new MessageResult(envelopeId, ticks, body.InvalidTicks, body.Errors, failure);
    }

    // The ticks of one message that go into one transactional batch: one instrument and month, each id once, in the
    // order of the body. The ids must differ, because a repeated one would refuse every batch; the order must stay the
    // same at every delivery, because StoreGroupAsync draws a conclusion from the last tick
    private static IEnumerable<PriceTickDocument[]> GroupByPartition(
        IReadOnlyList<CloudEvent<PriceTickData>> ticks,
        string envelopeId)
    {
        return ticks
            .DistinctBy(static tick => tick.Id, StringComparer.Ordinal)
            .Select(tick => PriceTickDocument.From(tick, envelopeId))
            .GroupBy(static document => document.Pk, StringComparer.Ordinal)
            .SelectMany(static group => group.Chunk(ITickStore.MaxGroupSize));
    }

    // A single tick needs no batch. Several go first all at once. When one is already there, the last tick of the group
    // tells why (ADR 0008):
    //  - it is there from this message: a batch writes all or nothing, and the writes one by one below go in this
    //    order, so everything before the last tick is there too, and the group is done after one read;
    //  - it is not there, or came with another message: some ticks may be new, so each is written on its own.
    private async Task StoreGroupAsync(
        PriceTickDocument[] group,
        string envelopeId,
        Dictionary<string, PersistOutcome> outcomes,
        CancellationToken cancellationToken)
    {
        if (group.Length == 1)
        {
            outcomes[group[0].Id] = await StoreOneAsync(group[0], envelopeId, cancellationToken).ConfigureAwait(false);

            return;
        }

        if (await _store.TryAddAllAsync(group, cancellationToken).ConfigureAwait(false))
        {
            Record(outcomes, group, PersistOutcome.Stored);

            return;
        }

        PriceTickDocument? last = await _store.FindAsync(group[^1], cancellationToken).ConfigureAwait(false);
        if (IsFrom(last, envelopeId))
        {
            Record(outcomes, group, PersistOutcome.Duplicate);

            return;
        }

        // One after the other on purpose: the rule above depends on the order
        foreach (PriceTickDocument tick in group)
        {
            outcomes[tick.Id] = await StoreOneAsync(tick, envelopeId, cancellationToken).ConfigureAwait(false);
        }
    }

    private async Task<PersistOutcome> StoreOneAsync(
        PriceTickDocument tick,
        string envelopeId,
        CancellationToken cancellationToken)
    {
        if (await _store.AddAsync(tick, cancellationToken).ConfigureAwait(false))
        {
            return PersistOutcome.Stored;
        }

        PriceTickDocument? stored = await _store.FindAsync(tick, cancellationToken).ConfigureAwait(false);

        // A document from before the field EnvelopeId names no message; a second delivery is the likely reason
        return stored?.EnvelopeId is null || IsFrom(stored, envelopeId)
            ? PersistOutcome.Duplicate
            : PersistOutcome.Resent;
    }

    private static bool IsFrom(PriceTickDocument? stored, string envelopeId)
    {
        return string.Equals(stored?.EnvelopeId, envelopeId, StringComparison.Ordinal);
    }

    private static void Record(
        Dictionary<string, PersistOutcome> outcomes,
        PriceTickDocument[] group,
        PersistOutcome outcome)
    {
        foreach (PriceTickDocument tick in group)
        {
            outcomes[tick.Id] = outcome;
        }
    }

    // Also for duplicates: an earlier delivery may have stopped between the history and the latest prices. A message
    // whose history failed is left out; its ticks count when they are stored
    private async Task UpdateLatestAsync(MessageResult[] results, CancellationToken cancellationToken)
    {
        IEnumerable<IGrouping<string, CloudEvent<PriceTickData>>> byInstrument = results
            .Where(static result => result.Failure is null)
            .SelectMany(static result => result.Ticks)
            .Select(static outcome => outcome.Tick)
            .GroupBy(static tick => tick.Data.InstrumentId, StringComparer.Ordinal);

        Dictionary<string, Exception> failures = new(StringComparer.Ordinal);
        foreach (IGrouping<string, CloudEvent<PriceTickData>> instrument in byInstrument.ToList())
        {
            try
            {
                _ = await _store
                    .UpdateLatestAsync(instrument.Key, [.. instrument], cancellationToken)
                    .ConfigureAwait(false);
            }
            catch (Exception exception) when (IsStoreFailure(exception))
            {
                failures[instrument.Key] = exception;
            }
        }

        if (failures.Count == 0)
        {
            return;
        }

        for (int i = 0; i < results.Length; i++)
        {
            MessageResult result = results[i];
            Exception? failure = result.Ticks
                .Select(outcome => failures.GetValueOrDefault(outcome.Tick.Data.InstrumentId))
                .FirstOrDefault(static exception => exception is not null);
            if (result.Failure is null && failure is not null)
            {
                results[i] = result with { Failure = failure };
            }
        }
    }

    // What a store throws when it is not available, too busy or out of time. Anything else is a defect of the code and
    // stops the run, so it is not hidden
    private static bool IsStoreFailure(Exception exception)
    {
        return exception is CosmosException
            or OperationCanceledException
            or HttpRequestException
            or TimeoutException
            or LatestPriceContentionException;
    }
}
