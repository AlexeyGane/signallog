namespace SignalLog.AppHost;

/// <summary>Where the Cosmos DB emulator for Windows answers, the same on every machine.</summary>
internal static class CosmosEmulator
{
    /// <summary>The endpoint of the emulator.</summary>
    public const string Endpoint = "https://localhost:8081/";

    /// <summary>
    /// The well-known key of the emulator [ms-cosmos-emulator]: published by Microsoft and valid only on this machine,
    /// so not a secret.
    /// </summary>
    /// <seealso href="https://learn.microsoft.com/azure/cosmos-db/emulator">[ms-cosmos-emulator]</seealso>
    public const string Key =
        "C2y6yDjf5/R+ob0N8A7Cgv30VRDJIWEHLM+4QDU5DE2nQ9nDuVTqobD4b8mGGyPMbIZnqyMsEcaGQy67XIw/Jw==";
}
