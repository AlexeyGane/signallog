using System.IO.Compression;
using System.Security.Cryptography;

namespace SignalLog.Contracts;

/// <summary>
/// The body of a message on <see cref="ServiceBusEntities.PriceTicksTopic"/>: how it is decompressed and how its id is
/// computed (ADR 0009, ADR 0026). The ingestion and the script that shows messages read a body the same way.
/// </summary>
public static class TickMessageBody
{
    /// <summary>
    /// How many characters of an id people see, in logs and in the output of scripts; as many as a short commit hash
    /// needs in a large repository. Comparisons always use the whole id.
    /// </summary>
    public const int ShortIdLength = 12;

    // The size of the first buffer in relation to the compressed body. An envelope of 20 ticks shrinks to about a tenth
    // (ADR 0026), so one buffer is usually enough; a wrong guess costs a copy, not an error
    private const int ExpectedGzipRatio = 12;

    /// <summary>
    /// The id of a message: SHA-256 of its body before compression, as 64 lowercase hexadecimal characters. The same
    /// bytes always have the same id, and any other bytes another one, whatever the compression (ADR 0009).
    /// </summary>
    public static string ComputeId(ReadOnlySpan<byte> body)
    {
        return Convert.ToHexStringLower(SHA256.HashData(body));
    }

    /// <summary>The first <see cref="ShortIdLength"/> characters of <paramref name="id"/>, for people.</summary>
    public static string ShortenId(string id)
    {
        ArgumentNullException.ThrowIfNull(id);

        return id.Length <= ShortIdLength ? id : id[..ShortIdLength];
    }

    /// <summary>
    /// The body before compression: <paramref name="body"/> itself without an encoding or with
    /// <see cref="ContentEncodings.Identity"/>. Stops at <paramref name="maxBytes"/>, because a small gzip body can
    /// decompress to a very large one. A gzip body that ends too early gives what it holds, without an error: cut JSON
    /// has no end, so the check of the contract refuses it.
    /// </summary>
    /// <exception cref="InvalidDataException">
    /// The encoding is not known, the body is damaged, or it is larger than <paramref name="maxBytes"/>.
    /// </exception>
    public static ReadOnlyMemory<byte> Decompress(ReadOnlyMemory<byte> body, string? encoding, int maxBytes)
    {
        ArgumentOutOfRangeException.ThrowIfNegativeOrZero(maxBytes);

        switch (encoding)
        {
            case null or "" or ContentEncodings.Identity:
                if (body.Length > maxBytes)
                {
                    throw CreateTooLarge(maxBytes);
                }

                return body;

            case ContentEncodings.Gzip:
                return Gunzip(body, maxBytes);

            default:
                throw new InvalidDataException($"The content encoding '{encoding}' is not known.");
        }
    }

    /// <summary>
    /// The body as it travels with <paramref name="encoding"/>, one of <see cref="ContentEncodings"/>: the counterpart
    /// of <see cref="Decompress"/>.
    /// </summary>
    /// <exception cref="ArgumentException">The encoding is not known.</exception>
    public static ReadOnlyMemory<byte> Compress(ReadOnlyMemory<byte> body, string encoding)
    {
        switch (encoding)
        {
            case ContentEncodings.Identity:
                return body;

            case ContentEncodings.Gzip:
                using (MemoryStream compressed = new())
                {
                    using (GZipStream gzip = new(compressed, CompressionLevel.Optimal, leaveOpen: true))
                    {
                        gzip.Write(body.Span);
                    }

                    return compressed.ToArray();
                }

            default:
                throw new ArgumentException($"The content encoding '{encoding}' is not known.", nameof(encoding));
        }
    }

    private static ReadOnlyMemory<byte> Gunzip(ReadOnlyMemory<byte> body, int maxBytes)
    {
        using MemoryStream compressed = new(body.ToArray(), writable: false);
        using GZipStream gzip = new(compressed, CompressionMode.Decompress);

        // One byte more than allowed shows that the body is too large without reading all of it
        long limit = (long)maxBytes + 1;
        byte[] buffer = new byte[Math.Clamp((long)body.Length * ExpectedGzipRatio, 1, limit)];
        int length = 0;

        while (true)
        {
            int read = gzip.Read(buffer, length, buffer.Length - length);
            if (read == 0)
            {
                break;
            }

            length += read;
            if (length > maxBytes)
            {
                throw CreateTooLarge(maxBytes);
            }

            if (length == buffer.Length)
            {
                Array.Resize(ref buffer, (int)Math.Min((long)buffer.Length * 2, limit));
            }
        }

        return buffer.AsMemory(0, length);
    }

    private static InvalidDataException CreateTooLarge(int maxBytes)
    {
        return new InvalidDataException($"The body is larger than {maxBytes} bytes.");
    }
}
