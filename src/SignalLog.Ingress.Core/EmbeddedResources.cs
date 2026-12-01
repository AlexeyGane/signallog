namespace SignalLog.Ingress.Core;

/// <summary>
/// Logical names of the files that SignalLog.Ingress.Core.csproj embeds (<c>EmbeddedResource LogicalName</c>), in
/// one place. A name here and in the project file must match; a missing resource fails the first schema check.
/// </summary>
public static class EmbeddedResources
{
    /// <summary>
    /// contracts/schemas/price-tick/v1.json, the schema the gateway's validate-content uses (ADR 0010).
    /// </summary>
    public const string PriceTickSchemaV1 = "SignalLog.Ingress.Core.price-tick-v1.json";
}
