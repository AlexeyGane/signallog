namespace SignalLog.Ingress.Core;

/// <summary>What the ingress did with one request.</summary>
public enum IngressOutcome
{
    /// <summary>The tick was sent to Service Bus; HTTP 202.</summary>
    Accepted,

    /// <summary>The body is not <c>application/cloudevents+json</c>; HTTP 415, nothing sent.</summary>
    UnsupportedMediaType,

    /// <summary>The body does not match the PriceTick v1 schema; HTTP 400, nothing sent.</summary>
    Invalid,
}
