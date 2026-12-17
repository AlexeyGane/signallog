using System.Diagnostics.CodeAnalysis;

namespace SignalLog.Api.Core;

/// <summary>
/// What <see cref="BarRequest.Create"/> made of the parameters of a request: the checked request, or an error per wrong
/// parameter for the HTTP 400 answer.
/// </summary>
public sealed record BarRequestResult
{
    private static readonly IReadOnlyDictionary<string, string[]> NoErrors = new Dictionary<string, string[]>();

    private BarRequestResult()
    {
    }

    /// <summary>The checked request; null when <see cref="IsValid"/> is false.</summary>
    public BarRequest? Request { get; private init; }

    /// <summary>The errors by parameter name; empty when <see cref="IsValid"/> is true.</summary>
    public IReadOnlyDictionary<string, string[]> Errors { get; private init; } = NoErrors;

    /// <summary>True when every parameter is right and <see cref="Request"/> is set.</summary>
    [MemberNotNullWhen(true, nameof(Request))]
    public bool IsValid => Request is not null;

    /// <summary>A result with the checked <paramref name="request"/>.</summary>
    public static BarRequestResult FromRequest(BarRequest request)
    {
        ArgumentNullException.ThrowIfNull(request);

        return new BarRequestResult { Request = request };
    }

    /// <summary>A result with the <paramref name="errors"/>, at least one.</summary>
    public static BarRequestResult FromErrors(IReadOnlyDictionary<string, string[]> errors)
    {
        ArgumentNullException.ThrowIfNull(errors);
        ArgumentOutOfRangeException.ThrowIfZero(errors.Count);

        return new BarRequestResult { Errors = errors };
    }
}
