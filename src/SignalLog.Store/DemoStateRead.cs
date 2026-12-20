namespace SignalLog.Store;

/// <summary>A read of the demo state: the document and its ETag, both null before the first start.</summary>
/// <param name="State">The document, or null.</param>
/// <param name="ETag">Its ETag, or null.</param>
public sealed record DemoStateRead(DemoStateDocument? State, string? ETag);
