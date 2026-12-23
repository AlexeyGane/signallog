using SignalLog.Observability;

namespace SignalLog.Ingress.Tests;

// Locally an id gets a colour from its value, so the adapter and ingress windows show the same trace id alike
public sealed class LocalConsoleTests
{
    private const string TraceId = "f95bd09c5f78023914b6f10c1b8aa31c";

    // Under Aspire (an OTLP endpoint) the ids go into exported logs, where colour codes would break the search
    [Theory]
    [InlineData("Development", null, true)]
    [InlineData("Development", "http://localhost:4317", false)]
    [InlineData("Production", null, false)]
    [InlineData(null, null, false)]
    public void Only_a_local_run_without_telemetry_export_is_coloured(
        string? functionsEnvironment,
        string? otlpEndpoint,
        bool expected)
    {
        Assert.Equal(expected, LocalConsole.ShouldEnable(functionsEnvironment, otlpEndpoint));
    }

    [Fact]
    public void Disabled_leaves_the_id_plain()
    {
        Assert.Equal(TraceId, LocalConsole.Highlight(TraceId, enabled: false));
    }

    [Fact]
    public void Enabled_wraps_the_id_in_its_colour_and_resets_after_it()
    {
        string highlighted = LocalConsole.Highlight(TraceId, enabled: true);

        Assert.Equal(TerminalSequences.Colour(TraceId, LocalConsole.ColourOf(TraceId)), highlighted);
    }

    [Fact]
    public void The_same_id_always_gets_the_same_colour_and_ids_spread_over_the_palette()
    {
        Assert.Equal(LocalConsole.ColourOf(TraceId), LocalConsole.ColourOf(new string(TraceId.ToCharArray())));

        HashSet<int> colours = [.. Enumerable.Range(0, 200).Select(static i => LocalConsole.ColourOf($"{i:x32}"))];
        Assert.True(colours.Count >= 8, $"only {colours.Count} colours for 200 ids");
    }
}
