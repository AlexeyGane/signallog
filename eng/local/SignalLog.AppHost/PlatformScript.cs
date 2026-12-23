using System.Diagnostics;

namespace SignalLog.AppHost;

/// <summary>
/// Runs eng/local/Start-LocalPlatform.ps1 for the parts that Aspire does not start: the Docker engine and the Cosmos DB
/// emulator.
/// </summary>
/// <remarks>
/// The script runs before Aspire and not as a resource, for two reasons. Aspire checks the container runtime before it
/// starts any resource. And it puts the process of a resource into a job of its own, which Windows can refuse with
/// "Access is denied" when PowerShell comes from the Microsoft Store (AB#107); that job would also end the emulator
/// together with the AppHost.
/// </remarks>
internal static class PlatformScript
{
    private const string Shell = "pwsh";

    private const string FileName = "Start-LocalPlatform.ps1";

    /// <summary>Starts Docker Desktop when the engine does not answer, and waits for the engine.</summary>
    public static void EnsureDocker(string localFolder)
    {
        Run(localFolder, "-DockerOnly", "The Docker engine did not start.");
    }

    /// <summary>
    /// Starts the Cosmos DB emulator when it does not answer, and creates the database and the reference data.
    /// </summary>
    public static void EnsureCosmos(string localFolder)
    {
        Run(localFolder, "-CosmosOnly", "The Cosmos DB emulator is not ready.");
    }

    /// <exception cref="InvalidOperationException">The script failed; its output has the reason.</exception>
    private static void Run(string localFolder, string part, string failure)
    {
        ProcessStartInfo startInfo = new(Shell, ["-NoProfile", "-File", FileName, part])
        {
            WorkingDirectory = localFolder,
            UseShellExecute = false,
        };

        using Process process = Process.Start(startInfo)
            ?? throw new InvalidOperationException($"{Shell} did not start.");
        process.WaitForExit();

        if (process.ExitCode != 0)
        {
            throw new InvalidOperationException(
                $"{failure} The reason is above, in the console output of the AppHost.");
        }
    }
}
