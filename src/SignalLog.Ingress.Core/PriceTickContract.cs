using System.Reflection;
using System.Text.Json;

using Json.Schema;

using SignalLog.Contracts;

namespace SignalLog.Ingress.Core;

/// <summary>
/// Checks a request body against <c>contracts/schemas/price-tick/v1.json</c>, the schema the gateway's
/// <c>validate-content</c> policy uses (ADR 0010), so the local path without API Management refuses what the gateway
/// would refuse, and a call that bypasses the gateway in Azure does too.
/// </summary>
public static class PriceTickContract
{
    private static readonly JsonSchema Schema = LoadSchema();

    /// <summary>
    /// Returns the accepted tick when <paramref name="body"/> is UTF-8 JSON that matches the schema, otherwise null
    /// and the reasons in <paramref name="errors"/>.
    /// </summary>
    public static AcceptedTick? Check(ReadOnlyMemory<byte> body, out IReadOnlyList<string> errors)
    {
        JsonDocument document;
        try
        {
            document = JsonDocument.Parse(body);
        }
        catch (JsonException exception)
        {
            errors = [$"The body is not JSON: {exception.Message}"];

            return null;
        }

        using (document)
        {
            EvaluationOptions options = new() { OutputFormat = OutputFormat.List };
            EvaluationResults results = Schema.Evaluate(document.RootElement, options);
            if (!results.IsValid)
            {
                errors = Describe(results);

                return null;
            }

            // The schema requires these attributes as strings, so after a valid evaluation they are present
            JsonElement root = document.RootElement;
            errors = [];

            return new AcceptedTick(
                root.GetProperty(CloudEventAttributes.Id).GetString()!,
                root.GetProperty(CloudEventAttributes.Type).GetString()!,
                root.GetProperty(CloudEventAttributes.TraceParent).GetString()!,
                body);
        }
    }

    private static List<string> Describe(EvaluationResults results)
    {
        List<string> errors = [];
        foreach (EvaluationResults detail in results.Details ?? [])
        {
            foreach (KeyValuePair<string, string> error in detail.Errors ?? [])
            {
                string location = detail.InstanceLocation.ToString();
                errors.Add($"{(location.Length == 0 ? "/" : location)}: {error.Value}");
            }
        }

        if (errors.Count == 0)
        {
            errors.Add($"The body does not match the {PriceTickEvents.EventType} schema.");
        }

        return errors;
    }

    private static JsonSchema LoadSchema()
    {
        Assembly assembly = Assembly.GetExecutingAssembly();
        const string name = EmbeddedResources.PriceTickSchemaV1;
        const string message = $"The embedded schema {name} is missing.";

        using Stream stream = assembly.GetManifestResourceStream(name) ?? throw new InvalidOperationException(message);
        using JsonDocument document = JsonDocument.Parse(stream);
        JsonElement jsonSchemaRootElement = document.RootElement.Clone();
        JsonSchema jsonSchema = JsonSchema.Build(jsonSchemaRootElement, new BuildOptions { SchemaRegistry = new() });

        return jsonSchema;
    }
}
