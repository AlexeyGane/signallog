namespace SignalLog.Observability;

/// <summary>
/// Virtual terminal sequences: control characters that a terminal such as Windows Terminal interprets instead of
/// printing. Written to the output, they set the window title or the colour of the text that follows
/// [ms-console-vt-sequences].
/// </summary>
/// <seealso href="https://learn.microsoft.com/windows/console/console-virtual-terminal-sequences">[ms-console-vt-sequences]</seealso>
public static class TerminalSequences
{
    /// <summary>ESC (U+001B): every sequence starts with it.</summary>
    public const string Escape = "\u001b";

    /// <summary>
    /// OSC, "operating system command" (ESC ]): starts a command to the terminal, such as a new title.
    /// </summary>
    public const string OperatingSystemCommand = Escape + "]";

    /// <summary>ST, "string terminator" (ESC \): ends an operating system command.</summary>
    public const string StringTerminator = Escape + "\\";

    /// <summary>CSI, "control sequence introducer" (ESC [): starts a formatting sequence such as a colour.</summary>
    public const string ControlSequenceIntroducer = Escape + "[";

    /// <summary>The OSC command that sets the window title: <c>ESC ] 0 ; title ST</c>.</summary>
    private const int SetWindowTitleCommand = 0;

    /// <summary>The final character of SGR, "set graphics rendition": <c>ESC [ parameters m</c>.</summary>
    private const char SetGraphicsRendition = 'm';

    /// <summary>SGR parameter that returns all attributes to the default state.</summary>
    private const int Default = 0;

    /// <summary>SGR parameter that makes the foreground colour bold and bright.</summary>
    private const int Bold = 1;

    /// <summary>
    /// SGR parameter for an extended foreground colour; <see cref="Palette256"/> and an index follow it.
    /// </summary>
    private const int ForegroundExtended = 38;

    /// <summary>After <see cref="ForegroundExtended"/>: the colour is an index into the 256-colour table.</summary>
    private const int Palette256 = 5;

    /// <summary>The sequence that sets the title of the terminal window or tab to <paramref name="title"/>.</summary>
    public static string SetWindowTitle(string title)
    {
        ArgumentNullException.ThrowIfNull(title);

        return $"{OperatingSystemCommand}{SetWindowTitleCommand};{title}{StringTerminator}";
    }

    /// <summary>
    /// <paramref name="text"/> in bold, in colour <paramref name="colour"/> of the 256-colour table, followed by the
    /// default attributes again, so the colour ends with the text.
    /// </summary>
    public static string Colour(string text, int colour)
    {
        ArgumentNullException.ThrowIfNull(text);
        ArgumentOutOfRangeException.ThrowIfNegative(colour);
        ArgumentOutOfRangeException.ThrowIfGreaterThan(colour, byte.MaxValue);

        string parameters = $"{Bold};{ForegroundExtended};{Palette256};{colour}";
        string start = $"{ControlSequenceIntroducer}{parameters}{SetGraphicsRendition}";
        string reset = $"{ControlSequenceIntroducer}{Default}{SetGraphicsRendition}";

        return start + text + reset;
    }
}
