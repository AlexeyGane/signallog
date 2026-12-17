using System.Text.Json;

using SignalLog.Contracts;
using SignalLog.Contracts.Validation;
using SignalLog.Store;

namespace SignalLog.Ingestion.Core;

/// <summary>
/// Stores one message of the subscription persist (ADR 0008): checks it against the PriceTick v1 schema, adds it to the
/// history and updates the latest price of its instrument. Every step is idempotent, so a redelivered message does
/// the same work again without a second document (ADR 0009).
/// </summary>
public sealed class TickPersistenceHandler
{
    private readonly ITickStore _store;

    /// <summary>Creates the handler over <paramref name="store"/>.</summary>
    public TickPersistenceHandler(ITickStore store)
    {
        ArgumentNullException.ThrowIfNull(store);

        _store = store;
    }

    /// <summary>
    /// Handles the body of one message. A body that breaks the contract is <see cref="PersistOutcome.Invalid"/>;
    /// a failure of the store is thrown, so Service Bus delivers the message again.
    /// </summary>
    public async Task<PersistResult> HandleAsync(ReadOnlyMemory<byte> body, CancellationToken cancellationToken)
    {
        AcceptedTick? accepted = PriceTickContract.Check(body, out IReadOnlyList<string> errors);
        if (accepted is null)
        {
            return PersistResult.Invalid(errors);
        }

        CloudEvent<PriceTickData>? tick;
        try
        {
            tick = JsonSerializer.Deserialize<CloudEvent<PriceTickData>>(body.Span, ContractJson.Options);
        }
        catch (JsonException exception)
        {
            return PersistResult.Invalid([$"The body matches the schema but cannot be read: {exception.Message}"]);
        }

        if (tick is null)
        {
            return PersistResult.Invalid(["The body is the JSON value null."]);
        }

        // The latest price is updated also for a duplicate: an earlier delivery may have stopped between the two writes
        PriceTickDocument document = PriceTickDocument.From(tick);
        bool added = await _store.AddAsync(document, cancellationToken).ConfigureAwait(false);
        _ = await _store.UpdateLatestAsync(tick, cancellationToken).ConfigureAwait(false);

        return PersistResult.Persisted(tick, added);
    }
}
