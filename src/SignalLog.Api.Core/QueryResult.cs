namespace SignalLog.Api.Core;

/// <summary>The answer of a query and what reading it cost, for the log (ADR 0007).</summary>
/// <typeparam name="T">The type of the answer.</typeparam>
public sealed record QueryResult<T>
{
    /// <summary>The answer.</summary>
    public required T Response { get; init; }

    /// <summary>The request units that Cosmos DB charged for all the reads.</summary>
    public required double RequestCharge { get; init; }

    /// <summary>The documents read.</summary>
    public required int DocumentCount { get; init; }

    /// <summary>The logical partitions of <c>price-ticks</c> read; none for the latest prices.</summary>
    public int PartitionCount { get; init; }

    /// <summary>
    /// True when a request for bars stopped at <see cref="QueryOptions.MaxTicksPerRequest"/>, or one of its instruments
    /// at its share, and returns fewer bars.
    /// </summary>
    public bool IsTruncated { get; init; }
}
