using SignalLog.Contracts;

namespace SignalLog.Adapters.Core;

/// <summary>Hands price tick events to the ingestion path (ADR 0010).</summary>
public interface ITickPublisher
{
    /// <summary>
    /// Publishes the events in one envelope (ADR 0026); throws when the envelope was not taken. Bad ticks in it do not
    /// throw: the result counts them.
    /// </summary>
    Task<PublishResult> PublishAsync(
        IReadOnlyList<CloudEvent<PriceTickData>> events,
        CancellationToken cancellationToken);
}
