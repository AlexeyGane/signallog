namespace SignalLog.Adapters.Core;

/// <summary>One instrument of the replay source and the band its synthetic price moves in.</summary>
public sealed record ReplayInstrument
{
    /// <summary>Instrument id (ADR 0014), for example <c>NDEX.TFM.2026-12</c>.</summary>
    public required string InstrumentId { get; init; }

    /// <summary>Centre of the band, in <see cref="Currency"/> per <see cref="Unit"/>.</summary>
    public required decimal BasePrice { get; init; }

    /// <summary>Three-letter ISO 4217 currency code [iso-4217], for example EUR.</summary>
    public required string Currency { get; init; }

    /// <summary>Quantity unit, for example MWh or bbl.</summary>
    public required string Unit { get; init; }

    /// <summary>Minimum price step; every price is a multiple of it.</summary>
    public required decimal TickSize { get; init; }

    /// <summary>Half-width of the band as a fraction of <see cref="BasePrice"/>; 0.05 means ±5 %.</summary>
    public required double Range { get; init; }

    /// <summary>
    /// Strength of the fast noise as a multiple of its default (no unit): 1 is the default, 0 leaves only the hourly
    /// and the daily layer.
    /// </summary>
    /// <seealso href="https://alexeygane.github.io/signallog/domain/replay-price-generator/#fast-layers"/>
    public double FastNoise { get; init; } = 1.0;
}
