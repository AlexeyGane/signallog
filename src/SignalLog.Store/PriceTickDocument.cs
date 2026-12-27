using System.Globalization;

using SignalLog.Contracts;

namespace SignalLog.Store;

/// <summary>
/// One tick in the container <see cref="CosmosResources.PriceTicks"/> (ADR 0008): the data of the event with its
/// envelope attributes. Written once; the container's time to live removes it after 90 days.
/// </summary>
public sealed record PriceTickDocument
{
    // The synthetic partition key: {instrumentId}|{yyyy-MM} of the venue's price time (ADR 0008)
    private const char PartitionSeparator = '|';
    private const string MonthFormat = "yyyy-MM";

    /// <summary>The event id, a UUIDv7; a redelivered message has the same id, so it cannot be stored twice.</summary>
    public required string Id { get; init; }

    /// <summary>
    /// The partition key <c>{instrumentId}|{yyyy-MM}</c>: one month of one contract per logical partition, far below
    /// the 20 GB limit of a logical partition (ADR 0008).
    /// </summary>
    public required string Pk { get; init; }

    /// <summary>The instrument, <c>{venueMic}.{productCode}.{deliveryPeriodId}</c> (ADR 0014).</summary>
    public required string InstrumentId { get; init; }

    /// <summary>Price in <see cref="Currency"/> per <see cref="Unit"/>.</summary>
    public required decimal Price { get; init; }

    /// <summary>Three-letter ISO 4217 currency code [iso-4217].</summary>
    /// <seealso href="https://www.iso.org/iso-4217-currency-codes.html">[iso-4217]</seealso>
    public required string Currency { get; init; }

    /// <summary>Quantity unit of the price, for example MWh.</summary>
    public required string Unit { get; init; }

    /// <summary>Kind of price.</summary>
    public required PriceType PriceType { get; init; }

    /// <summary>The venue's timestamp of the price, UTC (ADR 0017).</summary>
    public required DateTimeOffset EventTimeUtc { get; init; }

    /// <summary>Live or replay.</summary>
    public required SourceKind SourceKind { get; init; }

    /// <summary>The producing adapter, the CloudEvents <c>source</c>.</summary>
    public required string Source { get; init; }

    /// <summary>When the adapter produced the event, the CloudEvents <c>time</c>, UTC.</summary>
    public required DateTimeOffset Time { get; init; }

    /// <summary>The W3C trace context of the producing operation (ADR 0007).</summary>
    public required string TraceParent { get; init; }

    /// <summary>
    /// The id of the message that brought the tick, <see cref="TickMessageBody.ComputeId"/> (ADR 0009). It tells a
    /// second delivery of the same message from the same tick in another message (ADR 0008). Null in the documents
    /// written before the field existed.
    /// </summary>
    public string? EnvelopeId { get; init; }

    /// <summary>
    /// The document of <paramref name="tick"/>, which came in the message <paramref name="envelopeId"/>.
    /// </summary>
    public static PriceTickDocument From(CloudEvent<PriceTickData> tick, string envelopeId)
    {
        ArgumentNullException.ThrowIfNull(tick);
        ArgumentException.ThrowIfNullOrWhiteSpace(envelopeId);

        PriceTickData data = tick.Data;

        return new PriceTickDocument
        {
            Id = tick.Id,
            Pk = CreatePartitionKey(data.InstrumentId, data.EventTimeUtc),
            InstrumentId = data.InstrumentId,
            Price = data.Price,
            Currency = data.Currency,
            Unit = data.Unit,
            PriceType = data.PriceType,
            EventTimeUtc = data.EventTimeUtc,
            SourceKind = data.SourceKind,
            Source = tick.Source,
            Time = tick.Time,
            TraceParent = tick.TraceParent,
            EnvelopeId = envelopeId,
        };
    }

    /// <summary>
    /// The partition key of a tick of <paramref name="instrumentId"/> priced at <paramref name="eventTimeUtc"/>.
    /// </summary>
    public static string CreatePartitionKey(string instrumentId, DateTimeOffset eventTimeUtc)
    {
        string month = eventTimeUtc.UtcDateTime.ToString(MonthFormat, CultureInfo.InvariantCulture);

        return $"{instrumentId}{PartitionSeparator}{month}";
    }
}
