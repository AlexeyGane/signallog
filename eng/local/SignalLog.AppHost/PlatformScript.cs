namespace SignalLog.AppHost;

/// <summary>How the AppHost calls eng/local/Start-LocalPlatform.ps1 for the parts that Aspire does not start.</summary>
internal static class PlatformScript
{
    /// <summary>PowerShell 7.</summary>
    public const string Shell = "pwsh";

    private const string FileName = "Start-LocalPlatform.ps1";

    /// <summary>Starts Docker Desktop when the engine does not answer, and waits for the engine.</summary>
    public static readonly string[] DockerOnly = ["-NoProfile", "-File", FileName, "-DockerOnly"];

    /// <summary>
    /// Starts the Cosmos DB emulator when it does not answer, and creates the database and the reference data.
    /// </summary>
    public static readonly string[] CosmosOnly = ["-NoProfile", "-File", FileName, "-CosmosOnly"];
}
