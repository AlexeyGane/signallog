namespace SignalLog.Common.Tests;

// For ASCII text, one UTF-16 code unit per character equals one byte, so the published FNV-1a 64-bit test vectors
// apply (RFC 9923, section 8.3)
public sealed class Fnv1aTests
{
    [Theory]
    [InlineData("", 0xCBF29CE484222325UL)]
    [InlineData("a", 0xAF63DC4C8601EC8CUL)]
    [InlineData("foobar", 0x85944171F73967E8UL)]
    public void Ascii_text_hashes_to_the_published_values(string text, ulong expected)
    {
        Assert.Equal(expected, Fnv1a.Hash64(text));
    }

    [Fact]
    public void The_same_text_gives_the_same_hash_and_another_text_another_hash()
    {
        Assert.Equal(Fnv1a.Hash64("NDEX.TFM.2027-01"), Fnv1a.Hash64(new string("NDEX.TFM.2027-01".ToCharArray())));
        Assert.NotEqual(Fnv1a.Hash64("NDEX.TFM.2027-01"), Fnv1a.Hash64("NDEX.TFM.2027-02"));
    }
}
