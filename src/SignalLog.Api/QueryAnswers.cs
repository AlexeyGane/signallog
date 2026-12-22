using Microsoft.AspNetCore.Mvc;

namespace SignalLog.Api;

/// <summary>The answers that the functions of the Query API share.</summary>
internal static class QueryAnswers
{
    private const string InvalidRequestTitle = "The request for bars has wrong parameters.";

    /// <summary>HTTP 400 with problem details that name each wrong parameter of a request for bars.</summary>
    public static BadRequestObjectResult CreateInvalidBarRequest(IReadOnlyDictionary<string, string[]> errors)
    {
        ValidationProblemDetails problems = new(errors.ToDictionary())
        {
            Title = InvalidRequestTitle,
        };

        return new BadRequestObjectResult(problems);
    }
}
