using SignalLog.Contracts.Validation;

namespace SignalLog.Ingress.Core;

/// <summary>Sends an accepted tick to the broker; Service Bus in the app, a fake in unit tests.</summary>
public interface ITickSender
{
    /// <summary>Sends the tick; throws when the broker does not accept it.</summary>
    Task SendAsync(AcceptedTick tick, CancellationToken cancellationToken);
}
