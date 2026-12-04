using System.Globalization;

namespace SignalLog.Ingestion.Core;

/// <summary>
/// The key that orders the ticks of one instrument and price type: the venue time, UTC, then the event id
/// (ADR 0008). Both parts have a fixed width, so comparing two keys as ordinal strings gives the same answer as
/// comparing the time and then the id, in C# and in a Cosmos DB query or patch condition alike.
/// </summary>
/// <remarks>
/// The JSON of a <see cref="DateTimeOffset"/> has a variable number of fractional digits, and <c>...:02+00:00</c>
/// sorts after <c>...:02.123+00:00</c> as a string, so a timestamp as written by the serializer cannot be compared
/// as text. The key always writes seven fractional digits and <c>Z</c>; the event id is a lowercase UUIDv7 of 36
/// characters (ADR 0012).
/// </remarks>
public static class TickOrder
{
    private const string TimeFormat = "yyyy-MM-dd'T'HH:mm:ss.fffffff'Z'";
    private const char Separator = '|';

    /// <summary>
    /// The order key of the tick <paramref name="eventId"/> priced at <paramref name="eventTimeUtc"/>.
    /// </summary>
    public static string KeyOf(DateTimeOffset eventTimeUtc, string eventId)
    {
        ArgumentException.ThrowIfNullOrEmpty(eventId);

        string time = eventTimeUtc.UtcDateTime.ToString(TimeFormat, CultureInfo.InvariantCulture);

        return $"{time}{Separator}{eventId}";
    }
}
