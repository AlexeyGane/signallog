namespace SignalLog.Ingestion.Core;

/// <summary>What happened to one message of the subscription persist.</summary>
public enum PersistOutcome
{
    /// <summary>The tick was added to the history.</summary>
    Stored,

    /// <summary>The tick was already in the history: a redelivered or duplicate message, a success.</summary>
    Duplicate,

    /// <summary>The message does not match the contract; it goes to the dead-letter queue with the reasons.</summary>
    Invalid,
}
