using System.Reflection;

using SignalLog.Common;

namespace SignalLog.Observability;

/// <summary>
/// Console helpers for local runs under Azure Functions Core Tools only: a window title per function app, and ids
/// coloured by their value, so an id that both windows log (the trace id) has the same colour in each. Both write
/// <see cref="TerminalSequences"/>, which Windows Terminal interprets. In Azure nothing changes:
/// <see cref="IsEnabled"/> is false and ids stay plain text in the logs.
/// </summary>
public static class LocalConsole
{
    // Indexes of the 256-colour table that are readable on dark and light backgrounds; an id picks one by its hash
    private static readonly int[] Palette = [39, 45, 49, 76, 112, 142, 178, 208, 203, 170, 135, 99];

    /// <summary>
    /// True when Core Tools run the app locally without Aspire (<see cref="ShouldEnable"/>).
    /// </summary>
    public static bool IsEnabled { get; } = ShouldEnable(
        Environment.GetEnvironmentVariable(EnvironmentVariables.AzureFunctionsEnvironment),
        Environment.GetEnvironmentVariable(EnvironmentVariables.OtlpEndpoint));

    /// <summary>
    /// True for a local run (<see cref="EnvironmentVariables.AzureFunctionsEnvironment"/>) that exports no telemetry.
    /// Under Aspire (<see cref="EnvironmentVariables.OtlpEndpoint"/>) the ids stay plain: a coloured id would put
    /// control characters into the attributes of the exported logs, and the dashboard could not search for it.
    /// </summary>
    public static bool ShouldEnable(string? functionsEnvironment, string? otlpEndpoint)
    {
        bool isLocal = string.Equals(
            functionsEnvironment,
            EnvironmentVariables.DevelopmentEnvironment,
            StringComparison.Ordinal);

        return isLocal && string.IsNullOrWhiteSpace(otlpEndpoint);
    }

    /// <summary>
    /// Titles the terminal window or tab with the name of <paramref name="app"/>, such as SignalLog.Ingress.
    /// </summary>
    public static void SetTitle(Assembly app)
    {
        ArgumentNullException.ThrowIfNull(app);

        if (IsEnabled)
        {
            // A whole line: Core Tools pass the worker's output on line by line
            Console.Out.WriteLine(TerminalSequences.SetWindowTitle(app.GetName().Name ?? app.FullName ?? string.Empty));
        }
    }

    /// <summary>The id coloured by its value when enabled; otherwise the id unchanged.</summary>
    public static string Highlight(string id)
    {
        return Highlight(id, IsEnabled);
    }

    /// <summary>The id coloured by its value when <paramref name="enabled"/>; otherwise the id unchanged.</summary>
    public static string Highlight(string id, bool enabled)
    {
        ArgumentNullException.ThrowIfNull(id);

        return enabled ? TerminalSequences.Colour(id, ColourOf(id)) : id;
    }

    /// <summary>The 256-colour index for an id: the same id always gets the same colour, in every process.</summary>
    public static int ColourOf(string id)
    {
        ArgumentNullException.ThrowIfNull(id);

        return Palette[Fnv1a.Hash64(id) % (ulong)Palette.Length];
    }
}
