namespace SignalLog.Contracts;

/// <summary>
/// Event identifiers: UUID version 7, transported and stored as the canonical lowercase string (ADR 0012).
/// </summary>
public static class EventIds
{
    /// <summary>Length of a UUID, in bytes: 128 bits [rfc-9562] (section 4).</summary>
    /// <seealso href="https://alexeygane.github.io/signallog/adr/0012-message-contract-and-versioning/#event-id"/>
    /// <seealso href="https://www.rfc-editor.org/rfc/rfc9562">[rfc-9562]</seealso>
    private const int UuidLength = 16;

    /// <summary>
    /// The version of a time-ordered UUID (no unit): the 4-bit field ver is 0b0111 [rfc-9562] (section 5.7).
    /// </summary>
    /// <seealso href="https://alexeygane.github.io/signallog/adr/0012-message-contract-and-versioning/#event-id"/>
    /// <seealso href="https://www.rfc-editor.org/rfc/rfc9562">[rfc-9562]</seealso>
    private const int TimeOrderedVersion = 7;

    /// <summary>
    /// Length of the timestamp at the start of a UUID version 7, in bytes: unix_ts_ms, a 48-bit big-endian count of
    /// milliseconds since the Unix epoch [rfc-9562] (section 5.7).
    /// </summary>
    /// <seealso href="https://alexeygane.github.io/signallog/adr/0012-message-contract-and-versioning/#event-id"/>
    /// <seealso href="https://www.rfc-editor.org/rfc/rfc9562">[rfc-9562]</seealso>
    private const int TimestampLength = 6;

    /// <summary>Creates a time-ordered event id from the given clock.</summary>
    public static Guid New(TimeProvider timeProvider)
    {
        ArgumentNullException.ThrowIfNull(timeProvider);
        return Guid.CreateVersion7(timeProvider.GetUtcNow());
    }

    /// <summary>Canonical wire form: lowercase, hyphenated, no braces.</summary>
    public static string ToCanonicalString(Guid id)
    {
        return id.ToString("D");
    }

    /// <summary>Reads the Unix-millisecond timestamp from the first 48 bits in RFC 9562 byte order [rfc-9562].</summary>
    /// <seealso href="https://www.rfc-editor.org/rfc/rfc9562">[rfc-9562]</seealso>
    public static DateTimeOffset GetTimestamp(Guid id)
    {
        if (id.Version != TimeOrderedVersion)
        {
            throw new ArgumentException($"Expected a UUID version 7, got version {id.Version}.", nameof(id));
        }

        Span<byte> bytes = stackalloc byte[UuidLength];
        _ = id.TryWriteBytes(bytes, bigEndian: true, out _);

        long unixMilliseconds = 0;
        for (int i = 0; i < TimestampLength; i++)
        {
            unixMilliseconds = (unixMilliseconds << 8) | bytes[i];
        }

        return DateTimeOffset.FromUnixTimeMilliseconds(unixMilliseconds);
    }
}
