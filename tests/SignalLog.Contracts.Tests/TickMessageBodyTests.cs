using System.IO.Compression;
using System.Text;

namespace SignalLog.Contracts.Tests;

// ADR 0009, ADR 0026: the id and the compression of a message body
public sealed class TickMessageBodyTests
{
    private const int MaxBytes = 10_000;

    // The SHA-256 test vector for "abc" from FIPS 180-4
    private const string AbcId = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad";

    [Fact]
    public void The_id_is_the_whole_sha_256_of_the_body()
    {
        string id = TickMessageBody.ComputeId("abc"u8);

        Assert.Equal(AbcId, id);
        Assert.Equal("ba7816bf8f01", TickMessageBody.ShortenId(id));
    }

    [Theory]
    [InlineData(null)]
    [InlineData("")]
    [InlineData(ContentEncodings.Identity)]
    public void A_body_without_compression_stays_as_it_is(string? encoding)
    {
        byte[] body = "[1, 2]"u8.ToArray();

        Assert.Equal(body, TickMessageBody.Decompress(body, encoding, MaxBytes).ToArray());
    }

    // 9,999 repeated characters shrink far more than expected, so the buffer has to grow
    [Theory]
    [InlineData(0)]
    [InlineData(1)]
    [InlineData(9_999)]
    [InlineData(MaxBytes)]
    public void A_gzip_body_gets_back_its_bytes_and_its_id(int length)
    {
        byte[] body = Encoding.UTF8.GetBytes(new string('a', length));

        ReadOnlyMemory<byte> decompressed =
            TickMessageBody.Decompress(Compress(body), ContentEncodings.Gzip, MaxBytes);

        Assert.Equal(body, decompressed.ToArray());
        Assert.Equal(TickMessageBody.ComputeId(body), TickMessageBody.ComputeId(decompressed.Span));
    }

    // The ingress compresses and the ingestion decompresses
    [Theory]
    [InlineData(ContentEncodings.Identity)]
    [InlineData(ContentEncodings.Gzip)]
    public void What_is_compressed_for_a_message_comes_back(string encoding)
    {
        byte[] body = "[{\"id\":1},{\"id\":2}]"u8.ToArray();

        ReadOnlyMemory<byte> sent = TickMessageBody.Compress(body, encoding);

        Assert.Equal(body, TickMessageBody.Decompress(sent, encoding, MaxBytes).ToArray());
    }

    [Fact]
    public void Compressing_with_an_unknown_encoding_is_refused()
    {
        Assert.ThrowsAny<ArgumentException>(static () => TickMessageBody.Compress("{}"u8.ToArray(), "br"));
    }

    [Theory]
    [InlineData(ContentEncodings.Identity)]
    [InlineData(ContentEncodings.Gzip)]
    public void A_body_over_the_limit_is_refused(string encoding)
    {
        byte[] body = new byte[MaxBytes + 1];
        byte[] sent = encoding == ContentEncodings.Gzip ? Compress(body) : body;

        InvalidDataException exception =
            Assert.Throws<InvalidDataException>(() => TickMessageBody.Decompress(sent, encoding, MaxBytes));

        Assert.Contains("larger than 10000 bytes", exception.Message, StringComparison.Ordinal);
    }

    [Fact]
    public void A_damaged_gzip_body_is_refused()
    {
        Assert.Throws<InvalidDataException>(
            static () => TickMessageBody.Decompress("not gzip"u8.ToArray(), ContentEncodings.Gzip, MaxBytes));
    }

    [Fact]
    public void An_unknown_encoding_is_refused()
    {
        Assert.Throws<InvalidDataException>(static () => TickMessageBody.Decompress("{}"u8.ToArray(), "br", MaxBytes));
    }

    private static byte[] Compress(byte[] body)
    {
        using MemoryStream compressed = new();
        using (GZipStream gzip = new(compressed, CompressionLevel.Fastest))
        {
            gzip.Write(body);
        }

        return compressed.ToArray();
    }
}
