using System.Globalization;

namespace SignalLog.MessageReader;

/// <summary>The arguments of the reader, which Get-TickMessage.ps1 passes.</summary>
/// <param name="Path">A snapshot to read instead of Service Bus.</param>
/// <param name="FullyQualifiedNamespace">
/// The namespace in Azure, read with the sign-in of the Azure CLI; null for the emulator, whose connection string is in
/// <see cref="ConnectionVariable"/>.
/// </param>
/// <param name="IsDeadLetter">True for the dead-letter queue, false for the messages that wait.</param>
/// <param name="First">The most messages to read, the oldest first.</param>
/// <param name="SnapshotPath">Where to keep the messages as a snapshot; null for not at all.</param>
public sealed record ReaderOptions(
    string? Path,
    string? FullyQualifiedNamespace,
    bool IsDeadLetter,
    int First,
    string? SnapshotPath)
{
    /// <summary>
    /// The environment variable with the connection string of the emulator: arguments are visible to other processes.
    /// </summary>
    public const string ConnectionVariable = "SIGNALLOG_SERVICEBUS_CONNECTION";

    private const string PathName = "--path";
    private const string NamespaceName = "--namespace";
    private const string QueueName = "--queue";
    private const string FirstName = "--first";
    private const string SnapshotName = "--snapshot";

    /// <summary>Reads pairs of a name and a value.</summary>
    /// <exception cref="ArgumentException">A name is not known or has no value.</exception>
    public static ReaderOptions Parse(IReadOnlyList<string> arguments)
    {
        ArgumentNullException.ThrowIfNull(arguments);

        Dictionary<string, string> values = new(StringComparer.Ordinal);
        string[] names = [PathName, NamespaceName, QueueName, FirstName, SnapshotName];
        foreach (string[] pair in arguments.Chunk(2))
        {
            if (pair.Length != 2 || !names.Contains(pair[0], StringComparer.Ordinal))
            {
                throw new ArgumentException($"The argument {pair[0]} is not known or has no value.", nameof(arguments));
            }

            values[pair[0]] = pair[1];
        }

        return new ReaderOptions(
            values.GetValueOrDefault(PathName),
            values.GetValueOrDefault(NamespaceName),
            values.GetValueOrDefault(QueueName) != "Active",
            int.Parse(values.GetValueOrDefault(FirstName, "1000"), CultureInfo.InvariantCulture),
            values.GetValueOrDefault(SnapshotName));
    }
}
