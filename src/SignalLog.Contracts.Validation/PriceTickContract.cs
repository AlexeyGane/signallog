using System.Text.Json;

using Json.Schema;

namespace SignalLog.Contracts.Validation;

/// <summary>
/// Checks a tick against <c>contracts/schemas/price-tick/v1.json</c>, the schema the gateway's
/// <c>validate-content</c> policy uses (ADR 0010). The ingress refuses what the gateway would refuse, also locally
/// without API Management; the ingestion dead-letters a message that does not match (ADR 0008).
/// </summary>
public static class PriceTickContract
{
    /// <summary>
    /// The most schema errors that a refusal lists. A body can break the schema in thousands of places, and the list
    /// goes into an HTTP 400 response and into the dead-letter description of the ingestion, a message property of
    /// at most 32 KB [ms-service-bus-quotas].
    /// </summary>
    /// <seealso href="https://learn.microsoft.com/azure/service-bus-messaging/service-bus-quotas">[ms-service-bus-quotas]</seealso>
    public const int MaxReportedErrors = 20;

    // An applicator that fails only when one of its children fails, and the list format reports that child too, so
    // its own error adds nothing. Only this keyword is dropped: the others of the schema assert something themselves,
    // and a test fails when the schema gains another applicator.
    private const string PropertiesKeyword = "properties";

    private static readonly JsonSchema Schema = LoadSchema();

    // A repeated name could mean one id here and another in a consumer that keeps the first value (ADR 0012)
    private static readonly JsonDocumentOptions Strict = new() { AllowDuplicateProperties = false };

    // Flag builds no tree of results, the cheaper evaluation that a valid tick needs; List builds every result, which
    // only a refusal needs to explain itself. The library shares its own default options across calls the same way.
    private static readonly EvaluationOptions Verdict = new() { OutputFormat = OutputFormat.Flag };
    private static readonly EvaluationOptions Report = new() { OutputFormat = OutputFormat.List };

    /// <summary>
    /// Returns the accepted tick when <paramref name="body"/> is UTF-8 JSON that matches the schema, otherwise null
    /// and the reasons in <paramref name="errors"/>, at most <see cref="MaxReportedErrors"/> of them and a count of
    /// the rest. A JSON object that repeats a property name is not accepted (ADR 0012).
    /// </summary>
    public static AcceptedTick? Check(ReadOnlyMemory<byte> body, out IReadOnlyList<string> errors)
    {
        return Check(body, MaxReportedErrors, out errors);
    }

    // The limit is a parameter for the tests: no body breaks the v1 schema in more than MaxReportedErrors places
    internal static AcceptedTick? Check(
        ReadOnlyMemory<byte> body,
        int maxReportedErrors,
        out IReadOnlyList<string> errors)
    {
        JsonDocument document;
        try
        {
            document = JsonDocument.Parse(body, Strict);
        }
        catch (JsonException exception)
        {
            errors = [$"The body is not JSON: {exception.Message}"];

            return null;
        }

        using (document)
        {
            JsonElement root = document.RootElement;
            if (!Schema.Evaluate(root, Verdict).IsValid)
            {
                errors = Describe(Schema.Evaluate(root, Report), maxReportedErrors);

                return null;
            }

            // The schema requires these attributes as strings, so after a valid evaluation they are present
            errors = [];

            return new AcceptedTick(
                root.GetProperty(CloudEventAttributes.Id).GetString()!,
                root.GetProperty(CloudEventAttributes.Type).GetString()!,
                root.GetProperty(CloudEventAttributes.TraceParent).GetString()!,
                body);
        }
    }

    // One line per failed assertion, "path: message", without the summary lines of PropertiesKeyword
    private static List<string> Describe(EvaluationResults results, int maxReportedErrors)
    {
        List<string> errors = [];
        int failed = 0;
        foreach (EvaluationResults detail in results.Details ?? [])
        {
            if (detail.Errors is not { Count: > 0 } detailErrors)
            {
                continue;
            }

            string? path = null;
            foreach ((string keyword, string message) in detailErrors)
            {
                if (keyword == PropertiesKeyword)
                {
                    continue;
                }

                failed++;
                if (errors.Count < maxReportedErrors)
                {
                    path ??= PathOf(detail);
                    errors.Add($"{path}: {message}");
                }
            }
        }

        if (failed > errors.Count)
        {
            errors.Add($"... and {failed - errors.Count} more.");
        }

        if (errors.Count == 0)
        {
            errors.Add($"The body does not match the {PriceTickEvents.EventType} schema.");
        }

        return errors;
    }

    // The JSON Pointer of the instance location; the root, an empty pointer, reads better as "/"
    private static string PathOf(EvaluationResults detail)
    {
        string location = detail.InstanceLocation.ToString();

        return location.Length == 0 ? "/" : location;
    }

    private static JsonSchema LoadSchema()
    {
        const string name = EmbeddedResources.PriceTickSchemaV1;
        const string message = $"The embedded schema {name} is missing.";

        using Stream stream = typeof(PriceTickContract).Assembly.GetManifestResourceStream(name)
            ?? throw new InvalidOperationException(message);
        using JsonDocument document = JsonDocument.Parse(stream);

        // The schema keeps the element, and the document returns its buffers to the pool when disposed: a clone
        // owns its own copy. A registry of its own keeps the schema's $id out of the library's global registry.
        JsonElement root = document.RootElement.Clone();

        return JsonSchema.Build(root, new BuildOptions { SchemaRegistry = new() });
    }
}
