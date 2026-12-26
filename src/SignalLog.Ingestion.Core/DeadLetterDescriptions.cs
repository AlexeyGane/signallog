namespace SignalLog.Ingestion.Core;

/// <summary>The dead-letter description of a message that breaks the contract: its schema errors, bounded.</summary>
public static class DeadLetterDescriptions
{
    /// <summary>
    /// The longest description written. A message property holds at most 32 KB and the whole header 64 KB
    /// [ms-service-bus-quotas], and a longer description would make the dead-lettering itself fail. The contract
    /// check lists at most 20 errors already; this bounds what remains, such as very long values in the messages.
    /// </summary>
    /// <seealso href="https://learn.microsoft.com/azure/service-bus-messaging/service-bus-quotas">[ms-service-bus-quotas]</seealso>
    public const int MaxLength = 4_096;

    private const string Separator = "; ";
    private const string Cut = "...";

    /// <summary>
    /// The errors joined by <c>"; "</c>, cut to <see cref="MaxLength"/> characters with a trailing "...".
    /// </summary>
    public static string Of(IReadOnlyList<string> errors)
    {
        ArgumentNullException.ThrowIfNull(errors);

        string description = string.Join(Separator, errors);

        return description.Length <= MaxLength
            ? description
            : string.Concat(description.AsSpan(0, MaxLength - Cut.Length), Cut);
    }
}
