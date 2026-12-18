namespace SignalLog.Adapters;

/// <summary>
/// Names of the app settings of the adapter function app, in one place. Configuration keys separate sections with a
/// colon (<c>Ingress:BaseAddress</c>); as app settings and environment variables they use a double underscore
/// (<c>Ingress__BaseAddress</c>) [ms-configuration-providers]. Set by IaC, locally in local.settings.json.
/// </summary>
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
}
