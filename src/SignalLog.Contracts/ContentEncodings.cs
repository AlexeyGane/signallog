namespace SignalLog.Contracts;

/// <summary>
/// Values of <see cref="TickMessageProperties.ContentEncoding"/>, named like the content codings of HTTP [rfc-9110].
/// </summary>
/// <seealso href="https://www.rfc-editor.org/rfc/rfc9110.html">[rfc-9110]</seealso>
public static class ContentEncodings
{
    /// <summary>The body is as it was sent, not compressed.</summary>
    public const string Identity = "identity";

    /// <summary>The body is compressed with gzip.</summary>
    public const string Gzip = "gzip";
}
