namespace SignalLog.Adapters;

/// <summary>
/// Names of the app settings of the adapter function app, in one place. Configuration keys separate sections with a
/// colon (<c>Ingress:BaseAddress</c>); as app settings and environment variables they use a double underscore
/// (<c>Ingress__BaseAddress</c>) [ms-configuration-providers]. Set by IaC, locally in local.settings.json.
/// </summary>
/// <seealso href="https://learn.microsoft.com/dotnet/core/extensions/configuration-providers">[ms-configuration-providers]</seealso>
public static class AppSettings
{
    /// <summary>The section bound to <see cref="IngressOptions"/>: where the adapters send their ticks.</summary>
    public const string Ingress = "Ingress";

    /// <summary>
    /// The Cosmos DB account and database, bound to <see cref="Store.CosmosOptions"/>: where the replay reads the
    /// business day calendars (ADR 0025).
    /// </summary>
    public const string Cosmos = "Cosmos";

    /// <summary>
    /// The NCRONTAB schedule of <see cref="ReplayAdapter"/> (six fields, seconds first), for example
    /// <c>0 */1 * * * *</c> for second 0 of every minute. A flat name, one per adapter function
    /// (<c>{FunctionName}Schedule</c>), so the same name works as an environment variable on Linux and on Windows.
    /// Without it the host reports, when it indexes the function, that the expression does not resolve to a value.
    /// </summary>
    public const string ReplayAdapterSchedule = nameof(ReplayAdapter) + "Schedule";

    /// <summary>
    /// The Service Bus namespace of the queue replay-demo (ADR 0024), for its trigger and for the sender that schedules
    /// the next slot: the setting itself holds a connection string locally (the emulator); in Azure
    /// <c>ServiceBus__fullyQualifiedNamespace</c> names the namespace, and the system-assigned managed identity signs
    /// in (ADR 0005).
    /// </summary>
    public const string ServiceBus = "ServiceBus";

    /// <summary>
    /// The kill switch of the live demo, bound to <see cref="DemoSwitch"/>: <c>Demo__Enabled</c>, the same setting as
    /// on the API, set by eng/azure/Set-LiveDemo.ps1. The rate and the limits of its ticks are bound to
    /// <see cref="Core.ReplayDemoOptions"/>.
    /// </summary>
    public const string Demo = "Demo";

    /// <summary>The generator of the replay prices, bound to <see cref="Core.ReplayOptions"/>.</summary>
    public const string Replay = "Replay";
}
