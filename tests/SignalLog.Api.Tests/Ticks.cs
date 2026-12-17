using SignalLog.Api.Core;
using SignalLog.Contracts;

namespace SignalLog.Api.Tests;

// Ticks for the tests: one instrument, prices at whole seconds from a fixed time, event ids made from the time
internal static class Ticks
{
    public const string InstrumentId = "NDEX.TFM.2027-02";

    public static readonly DateTimeOffset Start = new(2026, 12, 17, 9, 0, 0, TimeSpan.Zero);

    public static StoredTick Create(
        DateTimeOffset eventTimeUtc,
        decimal price,
        SourceKind sourceKind = SourceKind.Replay,
        string? id = null)
    {
        return new StoredTick
        {
            Id = id ?? CreateId(eventTimeUtc),
            Price = price,
            Currency = "EUR",
            Unit = "MWh",
            EventTimeUtc = eventTimeUtc,
            SourceKind = sourceKind,
        };
    }

    // A UUID-shaped id of fixed width from all 64 bits of the time, so the same tick always gets the same id in any
    // order of the tests; two ticks of the same time need an explicit id, as the tests of the order key give them
    private static string CreateId(DateTimeOffset eventTimeUtc)
    {
        // UtcTicks counts 100-nanosecond intervals since 0001-01-01: a positive long, 64 bits at most
        long ticks = eventTimeUtc.UtcTicks;

        // The top 16 bits: shift right by 48 so they become the lowest 16 bits, which is 4 hexadecimal digits
        long high = ticks >> 48;

        // The low 48 bits: AND with a mask of 48 one-bits (12 hexadecimal F) clears the top 16 bits
        long low = ticks & 0xFFFF_FFFF_FFFF;

        // x4 and x12 write the number in lowercase hexadecimal, padded with leading zeros to 4 and 12 digits: the
        // fourth and fifth groups of a UUID, 8-4-4-4-12 digits, so every id has the same width
        return $"019b2c3d-4e5f-7000-{high:x4}-{low:x12}";
    }
}
