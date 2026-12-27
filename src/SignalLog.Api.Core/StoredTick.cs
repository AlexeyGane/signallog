using SignalLog.Contracts;

namespace SignalLog.Api.Core;

/// <summary>
/// The fields of a <see cref="Store.PriceTickDocument"/> that a bar needs: the query reads only these, so each
/// document costs less to send.
/// </summary>
public sealed record StoredTick
{
    /// <summary>The event id, which orders ticks of the same venue time (ADR 0008).</summary>
    public required string Id { get; init; }

    /// <summary>Price in <see cref="Currency"/> per <see cref="Unit"/>.</summary>
    public required decimal Price { get; init; }

    /// <summary>Three-letter ISO 4217 currency code [iso-4217].</summary>
    /// <seealso href="https://www.iso.org/iso-4217-currency-codes.html">[iso-4217]</seealso>
    public required string Currency { get; init; }

    /// <summary>Quantity unit of the price, for example MWh.</summary>
    public required string Unit { get; init; }

    /// <summary>The venue's timestamp of the price, UTC (ADR 0017).</summary>
    public required DateTimeOffset EventTimeUtc { get; init; }

    /// <summary>Live or replay.</summary>
    public required SourceKind SourceKind { get; init; }
}
