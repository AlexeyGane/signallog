namespace SignalLog.Common;

/// <summary>
/// FNV-1a [rfc-9923] with the 64-bit offset basis and prime, fed one UTF-16 code unit at a time instead of one byte:
/// a stable, deterministic variant, not the byte-exact FNV-1a value. Unlike <see cref="string.GetHashCode()"/>, it
/// gives the same value in every process and every .NET version. For keys and spreading values, not for security.
/// </summary>
/// <seealso href="https://alexeygane.github.io/signallog/domain/replay-price-generator/#instrument-key"/>
/// <seealso href="https://www.rfc-editor.org/rfc/rfc9923">[rfc-9923]</seealso>
public static class Fnv1a
{
    /// <summary>
    /// The 64-bit offset basis, the starting value of the hash (no unit): the FNV-0 hash (FNV-1 with a starting value
    /// of 0) of the 32-character ASCII string <c>chongo &lt;Landon Curt Noll&gt; /\../\</c> [rfc-9923] (section 2.2,
    /// table 2).
    /// </summary>
    /// <seealso href="https://alexeygane.github.io/signallog/domain/replay-price-generator/#fnv-constants"/>
    /// <seealso href="https://www.rfc-editor.org/rfc/rfc9923">[rfc-9923]</seealso>
    public const ulong OffsetBasis = 0xCBF29CE484222325; // 14_695_981_039_346_656_037UL

    /// <summary>
    /// The 64-bit FNV prime, the multiplier of each step (no unit): 2^40 + 2^8 + 179 (0xB3), the prime that the
    /// FNV rules give for 64 bits [rfc-9923] (section 2.1, table 1).
    /// </summary>
    /// <seealso href="https://alexeygane.github.io/signallog/domain/replay-price-generator/#fnv-constants"/>
    /// <seealso href="https://www.rfc-editor.org/rfc/rfc9923">[rfc-9923]</seealso>
    public const ulong Prime = 0x100000001B3; // 1_099_511_628_211UL

    /// <summary>The hash of <paramref name="text"/>; the empty string hashes to <see cref="OffsetBasis"/>.</summary>
    public static ulong Hash64(string text)
    {
        ArgumentNullException.ThrowIfNull(text);

        unchecked
        {
            ulong hash = OffsetBasis;
            foreach (char c in text)
            {
                hash = (hash ^ c) * Prime;
            }

            return hash;
        }
    }
}
