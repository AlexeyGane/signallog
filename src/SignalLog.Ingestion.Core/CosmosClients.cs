using System.Text.Json;

using Azure.Core;

using Microsoft.Azure.Cosmos;

using SignalLog.Contracts;

namespace SignalLog.Ingestion.Core;

/// <summary>
/// Creates the Cosmos DB client of the operational store, so the function app and the integration tests use the same
/// serialization: the contract's JSON options (camelCase, enums as upper-case strings, UTC timestamps; ADR 0012).
/// </summary>
public static class CosmosClients
{
    /// <summary>A client from a connection string, for the local emulator.</summary>
    public static CosmosClient Create(string connectionString)
    {
        ArgumentException.ThrowIfNullOrWhiteSpace(connectionString);

        return new CosmosClient(connectionString, CreateOptions());
    }

    /// <summary>
    /// A client that signs in with <paramref name="credential"/>, in Azure the managed identity (ADR 0005).
    /// </summary>
    public static CosmosClient Create(Uri accountEndpoint, TokenCredential credential)
    {
        ArgumentNullException.ThrowIfNull(accountEndpoint);
        ArgumentNullException.ThrowIfNull(credential);

        return new CosmosClient(accountEndpoint.AbsoluteUri, credential, CreateOptions());
    }

    private static CosmosClientOptions CreateOptions()
    {
        // A copy: the SDK takes the options as its own, and the shared contract options are read-only
        JsonSerializerOptions serializerOptions = new(ContractJson.Options);

        return new CosmosClientOptions { UseSystemTextJsonSerializerWithOptions = serializerOptions };
    }
}
