namespace SignalLog.Ingestion.Core;

/// <summary>
/// The latest prices of an instrument changed between the read and the write in every attempt (ADR 0008). The message
/// is delivered again.
/// </summary>
public sealed class LatestPriceContentionException : Exception
{
    /// <summary>Creates the exception without a message.</summary>
    public LatestPriceContentionException()
    {
    }

    /// <summary>Creates the exception with a message.</summary>
    public LatestPriceContentionException(string message)
        : base(message)
    {
    }

    /// <summary>Creates the exception with a message and its cause.</summary>
    public LatestPriceContentionException(string message, Exception innerException)
        : base(message, innerException)
    {
    }
}
