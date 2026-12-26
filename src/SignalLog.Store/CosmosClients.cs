using System.Text.Json;

using Azure.Core;
using Azure.Identity;

using Microsoft.Azure.Cosmos;

using SignalLog.Contracts;

namespace SignalLog.Store;

/// <summary>
/// Creates the Cosmos DB client of the operational store, so the function apps and the integration tests use the same
/// serialization: the contract's JSON options (camelCase, enums as upper-case strings, UTC timestamps; ADR 0012).
/// </summary>
public static class CosmosClients
{
    /// <summary>
    /// The client that <paramref name="options"/> describe: the emulator locally, the system-assigned managed identity
    /// in Azure (ADR 0005). One per process, as the Cosmos DB SDK recommends [ms-cosmos-dotnet-best-practices].
    /// </summary>
    /// <seealso href="https://learn.microsoft.com/azure/cosmos-db/best-practice-dotnet">[ms-cosmos-dotnet-best-practices]</seealso>
    public static CosmosClient Create(CosmosOptions options)
    {
        ArgumentNullException.ThrowIfNull(options);

        CosmosClientOptions clientOptions = CreateOptions();
        clientOptions.CosmosClientTelemetryOptions.DisableDistributedTracing = !options.DistributedTracing;

        return options.ConnectionString is { Length: > 0 } connectionString
            ? new CosmosClient(connectionString, clientOptions)
            : new CosmosClient(
                options.AccountEndpoint!.AbsoluteUri,
                new ManagedIdentityCredential(ManagedIdentityId.SystemAssigned),
                clientOptions);
    }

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
