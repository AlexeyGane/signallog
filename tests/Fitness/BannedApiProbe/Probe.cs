using Microsoft.Extensions.Logging;

namespace SignalLog.Fitness.BannedApiProbe;

internal static partial class Probe
{
    internal static void Identifiers()
    {
        _ = Guid.NewGuid(); // BANNED ADR 0012
        _ = Guid.Empty.ToByteArray(); // BANNED ADR 0012
        _ = Guid.Empty.ToByteArray(bigEndian: true);
        _ = Guid.CreateVersion7();
    }

    internal static void Time()
    {
        _ = DateTime.Now; // BANNED ADR 0017
        _ = DateTime.UtcNow; // BANNED ADR 0017
        _ = DateTime.Today; // BANNED ADR 0017
        _ = DateTimeOffset.Now; // BANNED ADR 0017
        _ = DateTimeOffset.UtcNow; // BANNED ADR 0017
        _ = TimeProvider.System.GetUtcNow();
    }

    internal static void Logging()
    {
        EventId id = new(1, "Probe");
        _ = LoggerMessage.Define<int>(LogLevel.Information, id, "Probe {Count}"); // BANNED coding standard, section 12
        // The overload with LogDefineOptions stays allowed: the [LoggerMessage] source generator emits it
        _ = LoggerMessage.Define<int>(LogLevel.Information, id, "Probe {Count}", new LogDefineOptions());
    }

    [LoggerMessage(EventId = 2, Level = LogLevel.Information, Message = "Probe {Count}")]
    internal static partial void LogProbe(ILogger logger, int count);
}
