namespace SignalLog.Ingress;

/// <summary>Ids and names of the log events of func-signallog-ingress, in one place; each id is used once.</summary>
public static class LogEvents
{
    /// <summary>Id of <see cref="TickSent"/>.</summary>
    public const int TickSentId = 1;

    /// <summary>A tick was sent to Service Bus (Information).</summary>
    public const string TickSent = nameof(TickSent);

    /// <summary>Id of <see cref="TickBody"/>.</summary>
    public const int TickBodyId = 2;

    /// <summary>The whole tick, indented, for local debugging (Debug).</summary>
    public const string TickBody = nameof(TickBody);

    /// <summary>Id of <see cref="TickUnsupportedMediaType"/>.</summary>
    public const int TickUnsupportedMediaTypeId = 3;

    /// <summary>A request with another media type was refused with HTTP 415 (Warning).</summary>
    public const string TickUnsupportedMediaType = nameof(TickUnsupportedMediaType);

    /// <summary>Id of <see cref="TickInvalid"/>.</summary>
    public const int TickInvalidId = 4;

    /// <summary>
    /// A tick that breaks the schema, or an envelope that is no list of events, was refused with HTTP 400 (Warning).
    /// </summary>
    public const string TickInvalid = nameof(TickInvalid);

    /// <summary>Id of <see cref="TickRejected"/>.</summary>
    public const int TickRejectedId = 5;

    /// <summary>A bad tick of an envelope was sent to the dead-letter path, the good ones go on (Warning).</summary>
    public const string TickRejected = nameof(TickRejected);
}
