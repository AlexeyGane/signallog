using System.Net;
using System.Text;
using System.Text.Json;

using Microsoft.Azure.Cosmos;
using Microsoft.Extensions.Options;
using Microsoft.Extensions.Time.Testing;

using SignalLog.Contracts;
using SignalLog.Ingestion.Core;
using SignalLog.Store;

namespace SignalLog.Ingestion.Tests;

// ADR 0008, ADR 0009, ADR 0026: every tick is stored once, whatever is delivered again, and one message never fails
// because of another
public sealed class TickMessageHandlerTests
{
    private const string OtherInstrument = "NDEX.TFM.2027-02";
    private const string Euro = "\"currency\":\"EUR\"";
    private const string NotACurrency = "\"currency\":\"euro\"";

    private readonly FakeTickStore _store = new();
    private readonly FakeTimeProvider _time = new(Ticks.PricedAt);

    [Fact]
    public async Task A_single_tick_is_stored_with_its_latest_price()
    {
        CloudEvent<PriceTickData> tick = Ticks.NewEvent();

        MessageResult result = await HandleOneAsync(Ticks.Message(tick));

        Assert.Equal(MessageSettlement.Complete, result.Settlement);
        Assert.Equal([PersistOutcome.Stored], Outcomes(result));
        PriceTickDocument stored = Assert.Single(_store.Ticks.Values);
        Assert.Equal(tick.Id, stored.Id);
        Assert.Equal("NDEX.TFM.2027-01|2026-11", stored.Pk);
        Assert.Equal(31.425m, Assert.Single(_store.Latest.Values).Prices[PriceType.Last].Price);
    }

    // The envelope exists only on the way: the database holds the same documents as before, one for each tick
    [Fact]
    public async Task An_envelope_of_20_ticks_gives_the_same_documents_as_20_messages()
    {
        CloudEvent<PriceTickData>[] ticks = Ticks.NewEvents(20);
        FakeTickStore single = new();

        MessageResult result = await HandleOneAsync(Ticks.Envelope(ticks));
        await HandleAsync(single, [.. ticks.Select(Ticks.Message)]);

        Assert.Equal(MessageSettlement.Complete, result.Settlement);
        Assert.Equal(20, _store.Ticks.Count);
        Assert.All(_store.Ticks.Values, document => Assert.Equal(result.EnvelopeId, document.EnvelopeId));
        Assert.Equal(single.Ticks.Values.Select(ToJsonWithoutEnvelope), _store.Ticks.Values.Select(ToJsonWithoutEnvelope));
        Assert.Equal(20m, Assert.Single(_store.Latest.Values).Prices[PriceType.Last].Price);
        Assert.Equal(["add 20", "latest"], _store.Calls);
    }

    [Fact]
    public async Task The_ticks_of_an_envelope_are_written_in_one_group_per_instrument_and_month()
    {
        CloudEvent<PriceTickData>[] ticks =
        [
            .. Ticks.NewEvents(3),
            .. Ticks.NewEvents(2, OtherInstrument),
            Ticks.NewEvent(Ticks.PricedAt.AddMonths(1)),
        ];

        await HandleOneAsync(Ticks.Envelope(ticks));

        Assert.Equal(6, _store.Ticks.Count);
        Assert.Equal(["add 3", "add 2", "add", "latest", "latest"], _store.Calls);
    }

    [Fact]
    public async Task A_group_over_the_limit_of_a_batch_is_split()
    {
        await HandleOneAsync(Ticks.Envelope(Ticks.NewEvents(ITickStore.MaxGroupSize + 1)));

        Assert.Equal(ITickStore.MaxGroupSize + 1, _store.Ticks.Count);
        Assert.Equal(["add 100", "add", "latest"], _store.Calls);
    }

    [Fact]
    public async Task A_message_delivered_again_is_a_duplicate_after_one_read()
    {
        TickMessage envelope = Ticks.Envelope(Ticks.NewEvents(20));
        await HandleOneAsync(envelope);
        _store.Calls.Clear();

        MessageResult again = await HandleOneAsync(envelope);

        Assert.Equal(MessageSettlement.Complete, again.Settlement);
        Assert.All(Outcomes(again), static outcome => Assert.Equal(PersistOutcome.Duplicate, outcome));
        Assert.Equal(20, _store.Ticks.Count);
        Assert.Equal(["add 20", "find", "latest"], _store.Calls);
    }

    // The same ticks in another envelope, for example after the ingress did not answer the adapter in time
    [Fact]
    public async Task Ticks_sent_again_in_another_envelope_are_stored_once_and_the_new_ones_added()
    {
        CloudEvent<PriceTickData>[] ticks = Ticks.NewEvents(4);
        await HandleOneAsync(Ticks.Envelope(ticks[..3]));

        MessageResult result = await HandleOneAsync(Ticks.Envelope(ticks[1..]));

        Assert.Equal([PersistOutcome.Resent, PersistOutcome.Resent, PersistOutcome.Stored], Outcomes(result));
        Assert.Equal(4, _store.Ticks.Count);
    }

    // The last tick is there, but from another envelope: that alone must not hide the new ticks before it
    [Fact]
    public async Task A_new_tick_before_a_known_last_one_is_stored()
    {
        CloudEvent<PriceTickData>[] ticks = Ticks.NewEvents(3);
        await HandleOneAsync(Ticks.Message(ticks[2]));

        MessageResult result = await HandleOneAsync(Ticks.Envelope(ticks));

        Assert.Equal([PersistOutcome.Stored, PersistOutcome.Stored, PersistOutcome.Resent], Outcomes(result));
        Assert.Equal(3, _store.Ticks.Count);
    }

    // The writes one by one stop in the middle; the next delivery must find the rest, not trust the ones before
    [Fact]
    public async Task A_delivery_that_stopped_between_single_writes_is_finished_by_the_next_one()
    {
        CloudEvent<PriceTickData>[] ticks = Ticks.NewEvents(4);
        await HandleOneAsync(Ticks.Message(ticks[0]));
        TickMessage envelope = Ticks.Envelope(ticks);
        _store.BeforeWrite = tick => ThrowIf(tick.Id == ticks[2].Id);

        MessageResult stopped = await HandleOneAsync(envelope);
        _store.BeforeWrite = static _ => { };
        MessageResult finished = await HandleOneAsync(envelope);

        Assert.Equal(MessageSettlement.LeaveForRedelivery, stopped.Settlement);
        Assert.Equal(
            [PersistOutcome.Resent, PersistOutcome.Stored, PersistOutcome.NotStored, PersistOutcome.NotStored],
            Outcomes(stopped));
        Assert.Equal(MessageSettlement.Complete, finished.Settlement);
        Assert.Equal(
            [PersistOutcome.Resent, PersistOutcome.Duplicate, PersistOutcome.Stored, PersistOutcome.Stored],
            Outcomes(finished));
        Assert.Equal(4, _store.Ticks.Count);
    }

    // An id that repeats would make Cosmos DB refuse every batch
    [Fact]
    public async Task A_tick_twice_in_one_envelope_is_stored_once()
    {
        CloudEvent<PriceTickData>[] ticks = Ticks.NewEvents(2);

        MessageResult result = await HandleOneAsync(Ticks.Envelope(ticks[0], ticks[1], ticks[0]));

        Assert.Equal([PersistOutcome.Stored, PersistOutcome.Stored, PersistOutcome.Duplicate], Outcomes(result));
        Assert.Equal(2, _store.Ticks.Count);
        Assert.Equal(["add 2", "latest"], _store.Calls);
    }

    [Fact]
    public async Task A_duplicate_still_brings_the_latest_price_up_to_date()
    {
        // An earlier delivery stored the ticks and stopped before the latest price
        TickMessage envelope = Ticks.Envelope(Ticks.NewEvents(3));
        _store.BeforeLatest = static _ => ThrowIf(true);
        MessageResult stopped = await HandleOneAsync(envelope);
        Assert.Equal(MessageSettlement.LeaveForRedelivery, stopped.Settlement);
        Assert.Empty(_store.Latest);

        _store.BeforeLatest = static _ => { };
        MessageResult again = await HandleOneAsync(envelope);

        Assert.Equal(MessageSettlement.Complete, again.Settlement);
        Assert.Equal(3m, Assert.Single(_store.Latest.Values).Prices[PriceType.Last].Price);
    }

    // Documents from before the field envelopeId exist for as long as their time to live
    [Fact]
    public async Task A_tick_stored_before_envelopes_had_ids_is_a_duplicate()
    {
        CloudEvent<PriceTickData> tick = Ticks.NewEvent();
        PriceTickDocument old = PriceTickDocument.From(tick, "any") with { EnvelopeId = null };
        _store.Ticks.Add(tick.Id, old);

        MessageResult result = await HandleOneAsync(Ticks.Message(tick));

        Assert.Equal([PersistOutcome.Duplicate], Outcomes(result));
        Assert.Equal(MessageSettlement.Complete, result.Settlement);
    }

    [Fact]
    public async Task The_latest_price_is_written_once_for_all_messages_and_is_the_newest()
    {
        CloudEvent<PriceTickData>[] ticks = Ticks.NewEvents(6);

        // The newest tick comes in the first message
        await HandleAsync(_store, [Ticks.Envelope(ticks[3..]), Ticks.Envelope(ticks[..3])]);

        Assert.Equal(["add 3", "add 3", "latest"], _store.Calls);
        Assert.Equal(6m, Assert.Single(_store.Latest.Values).Prices[PriceType.Last].Price);
    }

    [Fact]
    public async Task A_message_that_the_store_refuses_does_not_return_the_others()
    {
        CloudEvent<PriceTickData>[] ticks = Ticks.NewEvents(6);
        _store.BeforeWrite = tick => ThrowIf(tick.Id == ticks[2].Id);

        IReadOnlyList<MessageResult> results = await HandleAsync(
            _store,
            [Ticks.Envelope(ticks[..2]), Ticks.Envelope(ticks[2..4]), Ticks.Envelope(ticks[4..])]);

        Assert.Equal(
            [MessageSettlement.Complete, MessageSettlement.LeaveForRedelivery, MessageSettlement.Complete],
            results.Select(static result => result.Settlement));
        Assert.IsType<CosmosException>(results[1].Failure);
        Assert.Equal(4, _store.Ticks.Count);
        Assert.Equal(6m, Assert.Single(_store.Latest.Values).Prices[PriceType.Last].Price);
    }

    [Fact]
    public async Task A_failed_latest_price_returns_only_the_messages_with_its_instrument()
    {
        _store.BeforeLatest = static instrumentId => ThrowIf(instrumentId == OtherInstrument);

        IReadOnlyList<MessageResult> results = await HandleAsync(
            _store,
            [Ticks.Envelope(Ticks.NewEvents(2)), Ticks.Envelope(Ticks.NewEvents(2, OtherInstrument))]);

        Assert.Equal(
            [MessageSettlement.Complete, MessageSettlement.LeaveForRedelivery],
            results.Select(static result => result.Settlement));
    }

    [Fact]
    public async Task When_the_time_for_the_history_is_over_the_stored_messages_are_still_completed()
    {
        PersistOptions options = new();
        CloudEvent<PriceTickData>[] ticks = Ticks.NewEvents(4);
        _store.BeforeWrite = tick =>
        {
            if (tick.Id == ticks[2].Id)
            {
                _time.Advance(options.HistoryTimeLimit);
            }
        };

        IReadOnlyList<MessageResult> results = await HandleAsync(
            _store,
            [Ticks.Envelope(ticks[..2]), Ticks.Envelope(ticks[2..])]);

        Assert.Equal(
            [MessageSettlement.Complete, MessageSettlement.LeaveForRedelivery],
            results.Select(static result => result.Settlement));
        Assert.Equal(2m, Assert.Single(_store.Latest.Values).Prices[PriceType.Last].Price);
    }

    [Fact]
    public async Task When_the_whole_time_is_over_no_message_is_completed_without_its_latest_price()
    {
        _store.BeforeLatest = _ => _time.Advance(new PersistOptions().TotalTimeLimit);

        MessageResult result = await HandleOneAsync(Ticks.Envelope(Ticks.NewEvents(2)));

        Assert.Equal(MessageSettlement.LeaveForRedelivery, result.Settlement);
        Assert.Equal(2, _store.Ticks.Count);
    }

    [Fact]
    public async Task A_stop_of_the_host_ends_the_run()
    {
        using CancellationTokenSource stop = new();
        _store.BeforeWrite = _ => stop.Cancel();
        TickMessageHandler handler = CreateHandler(_store);

        await Assert.ThrowsAnyAsync<OperationCanceledException>(
            () => handler.HandleAsync([Ticks.Envelope(Ticks.NewEvents(2))], stop.Token));
    }

    // A defect of the code must not look like a store that is not available
    [Fact]
    public async Task An_unexpected_exception_is_not_hidden()
    {
        _store.BeforeWrite = static _ => throw new InvalidOperationException("A defect");

        await Assert.ThrowsAsync<InvalidOperationException>(() => HandleOneAsync(Ticks.Message(Ticks.NewEvent())));
    }

    [Fact]
    public async Task A_bad_tick_in_an_envelope_is_dead_lettered_after_the_good_ones_are_stored()
    {
        CloudEvent<PriceTickData>[] ticks = Ticks.NewEvents(3);
        string bad = Encoding.UTF8.GetString(Ticks.Serialize(ticks[1])).Replace(Euro, NotACurrency, StringComparison.Ordinal);
        string json = $"[{Json(ticks[0])},{bad},{Json(ticks[2])}]";

        MessageResult result = await HandleOneAsync(Ticks.Envelope(json));

        Assert.Equal(MessageSettlement.DeadLetter, result.Settlement);
        Assert.Equal(1, result.InvalidTicks);
        Assert.StartsWith("[1] /data/currency", Assert.Single(result.Errors), StringComparison.Ordinal);
        Assert.Equal([ticks[0].Id, ticks[2].Id], _store.Ticks.Keys);
    }

    // Dead-lettered before the good ticks are stored, the envelope would take them with it
    [Fact]
    public async Task An_envelope_with_a_bad_tick_comes_back_when_the_store_fails()
    {
        CloudEvent<PriceTickData> good = Ticks.NewEvent();
        _store.BeforeWrite = static _ => ThrowIf(true);

        MessageResult result = await HandleOneAsync(Ticks.Envelope($"[{Json(good)},{{}}]"));

        Assert.Equal(MessageSettlement.LeaveForRedelivery, result.Settlement);
    }

    [Fact]
    public async Task The_contract_sample_with_unknown_fields_is_stored()
    {
        MessageResult result = await HandleOneAsync(Ticks.Message(Ticks.Sample("valid-unknown-fields.json")));

        Assert.Equal([PersistOutcome.Stored], Outcomes(result));
    }

    [Fact]
    public async Task A_body_that_is_not_json_is_dead_lettered_and_nothing_is_stored()
    {
        MessageResult result = await HandleOneAsync(Ticks.Message(Encoding.UTF8.GetBytes("not json")));

        Assert.Equal(MessageSettlement.DeadLetter, result.Settlement);
        Assert.NotEmpty(result.Errors);
        Assert.Empty(_store.Calls);
    }

    [Fact]
    public async Task A_body_that_cannot_be_decompressed_is_dead_lettered_and_has_no_id()
    {
        TickMessage message = Ticks.Envelope(Ticks.NewEvents(2)) with { ContentEncoding = "br" };

        MessageResult result = await HandleOneAsync(message);

        Assert.Equal(MessageSettlement.DeadLetter, result.Settlement);
        Assert.Equal(1, result.InvalidTicks);
        Assert.Null(result.EnvelopeId);
        Assert.Contains("'br'", Assert.Single(result.Errors), StringComparison.Ordinal);
    }

    // .NET decompresses a cut gzip body without an error, so the JSON is what must not pass
    [Fact]
    public async Task A_compressed_body_that_was_cut_is_dead_lettered_and_nothing_is_stored()
    {
        TickMessage whole = Ticks.Envelope(Ticks.NewEvents(20));

        MessageResult result = await HandleOneAsync(whole with { Body = whole.Body[..(whole.Body.Length / 2)] });

        Assert.Equal(MessageSettlement.DeadLetter, result.Settlement);
        Assert.Empty(_store.Calls);
    }

    private static string Json(CloudEvent<PriceTickData> tick)
    {
        return Encoding.UTF8.GetString(Ticks.Serialize(tick));
    }

    private static string ToJsonWithoutEnvelope(PriceTickDocument document)
    {
        return JsonSerializer.Serialize(document with { EnvelopeId = null }, ContractJson.Options);
    }

    private static IEnumerable<PersistOutcome> Outcomes(MessageResult result)
    {
        return result.Ticks.Select(static tick => tick.Outcome);
    }

    private static void ThrowIf(bool condition)
    {
        if (condition)
        {
            throw new CosmosException("Too many requests", HttpStatusCode.TooManyRequests, 0, "activity", 0);
        }
    }

    private async Task<MessageResult> HandleOneAsync(TickMessage message)
    {
        return Assert.Single(await HandleAsync(_store, [message]));
    }

    private Task<IReadOnlyList<MessageResult>> HandleAsync(FakeTickStore store, IReadOnlyList<TickMessage> messages)
    {
        return CreateHandler(store).HandleAsync(messages, TestContext.Current.CancellationToken);
    }

    private TickMessageHandler CreateHandler(FakeTickStore store)
    {
        return new TickMessageHandler(store, _time, Options.Create(new PersistOptions()));
    }
}
