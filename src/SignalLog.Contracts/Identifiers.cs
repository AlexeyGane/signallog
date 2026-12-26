using System.Text.RegularExpressions;

namespace SignalLog.Contracts;

/// <summary>
/// Format checks shared with the JSON Schema: the instrument id (ADR 0014), the adapter source and the W3C
/// <c>traceparent</c>.
/// [0-9] is used instead of \d, which in .NET also matches non-ASCII digits, and \z instead of $, which in .NET
/// also matches before a trailing newline.
/// </summary>
public static partial class Identifiers
{
    /// <summary>
    /// Length of the version and its dash at the start of a <c>traceparent</c>, <c>00-</c>, in characters: the version
    /// is two lowercase hexadecimal digits [w3c-trace-context] (section 3.2.2.1).
    /// </summary>
    /// <seealso href="https://alexeygane.github.io/signallog/adr/0007-observability/#distributed-trace"/>
    /// <seealso href="https://www.w3.org/TR/trace-context/">[w3c-trace-context]</seealso>
    private const int TraceIdOffset = 3;

    /// <summary>
    /// Length of the trace id, in characters: 16 bytes as 32 lowercase hexadecimal digits [w3c-trace-context]
    /// (section 3.2.2.3).
    /// </summary>
    /// <seealso href="https://alexeygane.github.io/signallog/adr/0007-observability/#distributed-trace"/>
    /// <seealso href="https://www.w3.org/TR/trace-context/">[w3c-trace-context]</seealso>
    private const int TraceIdLength = 32;

    /// <summary>
    /// Position of the parent id, in characters: after the version, the trace id and the dash between them.
    /// </summary>
    /// <seealso href="https://alexeygane.github.io/signallog/adr/0007-observability/#distributed-trace"/>
    private const int ParentIdOffset = TraceIdOffset + TraceIdLength + 1;

    /// <summary>
    /// Length of the parent id, in characters: 8 bytes as 16 lowercase hexadecimal digits [w3c-trace-context]
    /// (section 3.2.2.4).
    /// </summary>
    /// <seealso href="https://alexeygane.github.io/signallog/adr/0007-observability/#distributed-trace"/>
    /// <seealso href="https://www.w3.org/TR/trace-context/">[w3c-trace-context]</seealso>
    private const int ParentIdLength = 16;

    /// <summary>True for <c>{venueMic}.{productCode}.{deliveryPeriodId}</c> with a period kind from ADR 0014.</summary>
    public static bool IsInstrumentId(string? value)
    {
        return value is not null && InstrumentIdPattern().IsMatch(value);
    }

    /// <summary>True for an adapter source such as <c>/adapters/replay</c> or <c>/adapters/ice-endex</c>.</summary>
    public static bool IsAdapterSource(string? value)
    {
        return value is not null && AdapterSourcePattern().IsMatch(value);
    }

    /// <summary>
    /// True for a version-00 <c>traceparent</c> [w3c-trace-context] whose trace id and parent id are not all zeros.
    /// </summary>
    /// <seealso href="https://www.w3.org/TR/trace-context/">[w3c-trace-context]</seealso>
    public static bool IsTraceParent(string? value)
    {
        if (value is null || !TraceParentPattern().IsMatch(value))
        {
            return false;
        }

        // An all-zero trace id or parent id is invalid [w3c-trace-context] (sections 3.2.2.3 and 3.2.2.4)
        // [w3c-trace-context]: https://www.w3.org/TR/trace-context/
        bool hasTraceId = value.AsSpan(TraceIdOffset, TraceIdLength).ContainsAnyExcept('0');
        bool hasParentId = value.AsSpan(ParentIdOffset, ParentIdLength).ContainsAnyExcept('0');

        return hasTraceId && hasParentId;
    }

    [GeneratedRegex(@"^[A-Z0-9]{4}\.[A-Z0-9]{1,12}\.[0-9]{4}(-(0[1-9]|1[0-2])(-(0[1-9]|[12][0-9]|3[01])(-(WE|BOW|BOM))?)?|-W(0[1-9]|[1-4][0-9]|5[0-3])(-WD)?|-Q[1-4]|-(SUM|WIN|GY))?\z", RegexOptions.CultureInvariant)]
    private static partial Regex InstrumentIdPattern();

    [GeneratedRegex(@"^/adapters/[a-z0-9]+(-[a-z0-9]+)*\z", RegexOptions.CultureInvariant)]
    private static partial Regex AdapterSourcePattern();

    [GeneratedRegex(@"^00-[0-9a-f]{32}-[0-9a-f]{16}-[0-9a-f]{2}\z", RegexOptions.CultureInvariant)]
    private static partial Regex TraceParentPattern();
}
