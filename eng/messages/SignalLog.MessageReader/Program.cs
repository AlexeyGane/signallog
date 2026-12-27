using System.Text.Json;

using SignalLog.MessageReader;

// One JSON object per tick on the standard output, which Get-TickMessage.ps1 turns into objects
ReaderOptions options = ReaderOptions.Parse(args);

IReadOnlyList<MessageSnapshot> messages = options.Path is null
    ? await MessagePeeker.PeekAsync(options, CancellationToken.None).ConfigureAwait(false)
    : JsonSerializer.Deserialize<MessageSnapshot[]>(
        await File.ReadAllBytesAsync(options.Path).ConfigureAwait(false),
        JsonSerializerOptions.Web) ?? [];

if (options.SnapshotPath is not null)
{
    JsonSerializerOptions indented = new(JsonSerializerOptions.Web) { WriteIndented = true };
    byte[] snapshot = JsonSerializer.SerializeToUtf8Bytes(messages, indented);
    await File.WriteAllBytesAsync(options.SnapshotPath, snapshot).ConfigureAwait(false);
}

foreach (TickRow row in messages.SelectMany(TickRows.Create))
{
    // The default encoder writes ASCII only, so the code page of the console cannot damage a text
    Console.WriteLine(JsonSerializer.Serialize(row));
}
