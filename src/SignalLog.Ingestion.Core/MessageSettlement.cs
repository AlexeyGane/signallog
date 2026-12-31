namespace SignalLog.Ingestion.Core;

/// <summary>How the function settles a message with Service Bus (ADR 0009).</summary>
public enum MessageSettlement
{
    /// <summary>Every tick is stored: complete the message.</summary>
    Complete,

    /// <summary>
    /// The good ticks are stored and at least one breaks the contract: move the message to the dead-letter queue.
    /// </summary>
    DeadLetter,

    /// <summary>
    /// Do nothing: Service Bus delivers the message again when its lock expires. Not an abandon, which would deliver it
    /// again at once and use up its deliveries within seconds while the store is not available.
    /// </summary>
    LeaveForRedelivery,
}
