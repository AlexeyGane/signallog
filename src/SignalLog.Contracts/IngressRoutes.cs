namespace SignalLog.Contracts;

/// <summary>
/// Routes of the ingress API, shared by the producers that call it and the ingress that serves it. The gateway exposes
/// the same paths (ADR 0010); the version is the first segment.
/// </summary>
public static class IngressRoutes
{
    /// <summary>
    /// Price ticks, version 1: <c>POST</c> one <c>signallog.price.tick.v1</c> event in CloudEvents JSON structured
    /// mode. Relative, without a leading slash, as an Azure Functions route template takes it.
    /// </summary>
    public const string TicksV1 = "v1/ticks";
}
