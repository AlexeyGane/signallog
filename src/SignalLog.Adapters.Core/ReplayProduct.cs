using SignalLog.Domain;

namespace SignalLog.Adapters.Core;

/// <summary>
/// One product of the replay source: which contract is the front month on a date, and the band its synthetic price
/// moves in. The replay always prices the front month, so the instrument id moves to the next contract month the
/// day after the last trading day (ADR 0014, ADR 0025).
/// </summary>
public sealed record ReplayProduct
{
    /// <summary>
    /// The product part of the instrument id (ADR 0014): the venue MIC and the product code, for example
    /// <c>NDEX.TFM</c>. The contract month is appended, as in <c>NDEX.TFM.2027-01</c>.
    /// </summary>
    public required string ProductId { get; init; }

    /// <summary>
    /// The ID of the business day calendar that <see cref="LastTradingDayRule"/> counts in and whose zone gives the
    /// trading date, for example <c>uk-business-days</c>.
    /// </summary>
    public required string CalendarId { get; init; }

    /// <summary>How the contract of a month gets its last trading day.</summary>
    public required ILastTradingDayRule LastTradingDayRule { get; init; }

    /// <summary>Centre of the band, in <see cref="Currency"/> per <see cref="Unit"/>.</summary>
    public required decimal BasePrice { get; init; }

    /// <summary>Three-letter ISO 4217 currency code [iso-4217], for example EUR.</summary>
    /// <seealso href="https://www.iso.org/iso-4217-currency-codes.html">[iso-4217]</seealso>
    public required string Currency { get; init; }

    /// <summary>Quantity unit, for example MWh or bbl.</summary>
    public required string Unit { get; init; }

    /// <summary>
    /// Minimum price step, in <see cref="Currency"/> per <see cref="Unit"/>; every price is a multiple of it.
    /// </summary>
    public required decimal TickSize { get; init; }

    /// <summary>Half-width of the band as a fraction of <see cref="BasePrice"/> (no unit); 0.05 means ±5 %.</summary>
    public required double Range { get; init; }

    /// <summary>The instrument of the contract of <paramref name="month"/>, with the band of the product.</summary>
    public ReplayInstrument ToInstrument(ContractMonth month)
    {
        return new ReplayInstrument
        {
            InstrumentId = $"{ProductId}.{month}",
            BasePrice = BasePrice,
            Currency = Currency,
            Unit = Unit,
            TickSize = TickSize,
            Range = Range,
        };
    }
}
