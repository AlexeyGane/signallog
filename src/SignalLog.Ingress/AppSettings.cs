namespace SignalLog.Ingress;

/// <summary>
/// Names of the app settings of func-signallog-ingress, in one place. Configuration keys separate sections with a
/// colon (<c>ServiceBus:ConnectionString</c>); as app settings and environment variables they use a double
/// underscore (<c>ServiceBus__ConnectionString</c>) [ms-configuration-providers].
/// </summary>
/// <seealso href="https://learn.microsoft.com/dotnet/core/extensions/configuration-providers">[ms-configuration-providers]</seealso>
public static class AppSettings
{
    /// <summary>
    /// The Service Bus client: <c>ConnectionString</c> locally (the emulator), <c>FullyQualifiedNamespace</c> in Azure,
    /// where the system-assigned managed identity signs in (ADR 0005).
    /// </summary>
    public const string ServiceBus = "ServiceBus";

    /// <summary>How envelopes are sent, bound to <see cref="Core.EnvelopeOptions"/>.</summary>
    public const string Ingress = "Ingress";
}
