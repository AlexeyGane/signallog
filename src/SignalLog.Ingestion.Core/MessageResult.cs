namespace SignalLog.Ingestion.Core;

/// <summary>
/// What happened to one message: its ticks, the reasons for the dead-letter queue, and the failure that kept it from
/// being stored.
/// </summary>
/// <param name="EnvelopeId">
/// The id of the message, <see cref="Contracts.TickMessageBody.ComputeId"/>; null when the body could not be read.
/// </param>
/// <param name="Ticks">The readable ticks with their outcomes, in the order of the body.</param>
/// <param name="InvalidTicks">How many ticks break the contract; a body that cannot be read counts as one.</param>
/// <param name="Errors">Why ticks or the whole body break the contract; empty when nothing does.</param>
/// <param name="Failure">Why the message is not stored; null when it is.</param>
public sealed record MessageResult(
    string? EnvelopeId,
    IReadOnlyList<TickOutcome> Ticks,
    int InvalidTicks,
    IReadOnlyList<string> Errors,
    Exception? Failure)
{
    /// <summary>
    /// How to settle the message (ADR 0009). A failure wins over an invalid tick: until the good ticks are stored, the
    /// message must come back.
    /// </summary>
    public MessageSettlement Settlement
    {
        get
        {
            if (Failure is not null)
            {
                return MessageSettlement.LeaveForRedelivery;
            }

            return InvalidTicks > 0 ? MessageSettlement.DeadLetter : MessageSettlement.Complete;
        }
    }
}
