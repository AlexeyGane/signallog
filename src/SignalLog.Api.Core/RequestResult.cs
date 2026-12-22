using System.Diagnostics.CodeAnalysis;

namespace SignalLog.Api.Core;

/// <summary>
/// What a check made of the parameters of a request: the checked request, or an error per wrong parameter for the
/// HTTP 400 answer.
/// </summary>
/// <typeparam name="TRequest">
/// The checked request, <see cref="BarRequest"/> or <see cref="BarSeriesRequest"/>.
/// </typeparam>
public sealed record RequestResult<TRequest>
    where TRequest : class
{
    private static readonly IReadOnlyDictionary<string, string[]> NoErrors = new Dictionary<string, string[]>();

    /// <summary>A result with the checked <paramref name="request"/>.</summary>
    internal RequestResult(TRequest request)
    {
        ArgumentNullException.ThrowIfNull(request);

        Request = request;
    }

    /// <summary>A result with the <paramref name="errors"/>, at least one.</summary>
    internal RequestResult(IReadOnlyDictionary<string, string[]> errors)
    {
        ArgumentNullException.ThrowIfNull(errors);
        ArgumentOutOfRangeException.ThrowIfZero(errors.Count);

        Errors = errors;
    }

    /// <summary>The checked request; null when <see cref="IsValid"/> is false.</summary>
    public TRequest? Request { get; }

    /// <summary>The errors by parameter name; empty when <see cref="IsValid"/> is true.</summary>
    public IReadOnlyDictionary<string, string[]> Errors { get; } = NoErrors;

    /// <summary>True when every parameter is right and <see cref="Request"/> is set.</summary>
    [MemberNotNullWhen(true, nameof(Request))]
    public bool IsValid => Request is not null;
}
