namespace SignalLog.Ingestion.Core;

/// <summary>What happened to one tick of the subscription persist.</summary>
public enum PersistOutcome
{
    /// <summary>The tick was added to the history.</summary>
    Stored,

    /// <summary>
    /// The tick was already in the history from the same message, which Service Bus delivered again: a success.
    /// </summary>
    Duplicate,

    /// <summary>
    /// The tick was already in the history from another message: a success too, but something before Service Bus sent
    /// the tick twice.
    /// </summary>
    Resent,

    /// <summary>
    /// The tick does not match the contract; its message goes to the dead-letter queue with the reasons.
    /// </summary>
    Invalid,

    /// <summary>The store failed or the time was over; Service Bus delivers the message again.</summary>
    NotStored,
}
