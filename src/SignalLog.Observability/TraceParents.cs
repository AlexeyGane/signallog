using System.Diagnostics;

namespace SignalLog.Observability;

/// <summary>
/// Reads the parts of a W3C <c>traceparent</c> that the functions log (ADR 0007) [w3c-trace-context].
/// </summary>
/// <seealso href="https://www.w3.org/TR/trace-context/">[w3c-trace-context]</seealso>
public static class TraceParents
{
    /// <summary>
    /// The trace id of <paramref name="traceParent"/>, the part every window logs, so one tick can be found in the
    /// adapter, the ingress and the ingestion; the value itself when it is not a valid <c>traceparent</c>.
    /// </summary>
    public static string ExtractTraceId(string traceParent)
    {
        return ActivityContext.TryParse(traceParent, null, out ActivityContext context)
            ? context.TraceId.ToHexString()
            : traceParent;
    }
}
