namespace SignalLog.Ingress.Core;

/// <summary>What the ingress did with one request.</summary>
public enum IngressOutcome
{
    /// <summary>
    /// The ticks were sent to Service Bus, the bad ones of an envelope too, for the dead-letter queue; HTTP 202.
    /// </summary>
    Accepted,

    /// <summary>The body is neither one event nor an envelope in CloudEvents JSON; HTTP 415, nothing sent.</summary>
    UnsupportedMediaType,

    /// <summary>
    /// The one tick does not match the PriceTick v1 schema, or the envelope is no JSON array with events; HTTP 400,
    /// nothing sent.
    /// </summary>
    Invalid,
}
