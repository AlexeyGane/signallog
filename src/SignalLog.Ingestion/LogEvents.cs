namespace SignalLog.Ingestion;

/// <summary>Ids and names of the log events of func-signallog-ingestion, in one place; each id is used once.</summary>
public static class LogEvents
{
    /// <summary>Id of <see cref="TickStored"/>.</summary>
    public const int TickStoredId = 1;

    /// <summary>A tick was added to the history (Information).</summary>
    public const string TickStored = nameof(TickStored);

    /// <summary>Id of <see cref="TickDuplicate"/>.</summary>
    public const int TickDuplicateId = 2;

    /// <summary>A tick was already in the history: a redelivered or duplicate message (Information).</summary>
    public const string TickDuplicate = nameof(TickDuplicate);

    /// <summary>Id of <see cref="TickDeadLettered"/>.</summary>
    public const int TickDeadLetteredId = 3;

    /// <summary>A message that breaks the contract went to the dead-letter queue (Warning).</summary>
    public const string TickDeadLettered = nameof(TickDeadLettered);

    /// <summary>Id of <see cref="MessageNotStored"/>.</summary>
    public const int MessageNotStoredId = 4;

    /// <summary>The store failed or the time was over; the message is delivered again (Error).</summary>
    public const string MessageNotStored = nameof(MessageNotStored);

    /// <summary>Id of <see cref="MessageNotSettled"/>.</summary>
    public const int MessageNotSettledId = 5;

    /// <summary>The ticks are stored, but the message could not be completed or dead-lettered (Warning).</summary>
    public const string MessageNotSettled = nameof(MessageNotSettled);
}
