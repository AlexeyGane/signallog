using System.Diagnostics;

namespace SignalLog.AppHost;

/// <summary>Starts the Docker engine before Aspire needs it.</summary>
internal static class DockerEngine
{
    /// <summary>
    /// Runs the Docker part of the platform script in <paramref name="localFolder"/> and waits for its end. It cannot
    /// be a resource of the AppHost, because Aspire checks the container runtime before it starts any resource.
    /// </summary>
    /// <exception cref="InvalidOperationException">The engine did not start; the output has the reason.</exception>
    public static void EnsureStarted(string localFolder)
    {
        ProcessStartInfo startInfo = new(PlatformScript.Shell, PlatformScript.DockerOnly)
        {
            WorkingDirectory = localFolder,
            UseShellExecute = false,
        };

        using Process process = Process.Start(startInfo)
            ?? throw new InvalidOperationException($"{PlatformScript.Shell} did not start.");
        process.WaitForExit();

        if (process.ExitCode != 0)
        {
            throw new InvalidOperationException(
                "The Docker engine did not start. The reason is in the console output of the AppHost.");
        }
    }
}
