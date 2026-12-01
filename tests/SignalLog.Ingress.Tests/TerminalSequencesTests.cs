using SignalLog.Observability;

namespace SignalLog.Ingress.Tests;

// The sequences Windows Terminal interprets: the window title (OSC 0) and a 256-colour foreground (SGR 38;5)
public sealed class TerminalSequencesTests
{
    [Fact]
    public void The_title_is_an_operating_system_command_0_ended_by_the_string_terminator()
    {
        Assert.Equal("\u001b]0;SignalLog.Ingress\u001b\\", TerminalSequences.SetWindowTitle("SignalLog.Ingress"));
    }

    [Fact]
    public void Coloured_text_is_bold_in_the_256_colour_index_and_resets_after_the_text()
    {
        Assert.Equal("\u001b[1;38;5;208mabc\u001b[0m", TerminalSequences.Colour("abc", 208));
    }

    [Theory]
    [InlineData(-1)]
    [InlineData(256)]
    public void A_colour_outside_the_256_colour_table_is_refused(int colour)
    {
        Assert.Throws<ArgumentOutOfRangeException>(() => TerminalSequences.Colour("abc", colour));
    }
}
