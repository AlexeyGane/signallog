namespace SignalLog.Ingestion.Core;

/// <summary>
/// Names of the Cosmos DB database and containers of the operational store (ADR 0008), in one place. The local
/// emulator gets the same names from <c>eng/local/cosmos-config.json</c>; in Azure the infrastructure creates them.
/// </summary>
public static class CosmosResources
{
    /// <summary>The database when the app setting does not name another one (one per environment, ADR 0016).</summary>
    public const string DefaultDatabase = "signallog";

    /// <summary>The history of every tick; document id the event id.</summary>
    public const string PriceTicks = "price-ticks";

    /// <summary>The partition key of <see cref="PriceTicks"/>, <see cref="PriceTickDocument.Pk"/>.</summary>
    public const string PriceTicksPartitionKeyPath = "/pk";

    /// <summary>The newest price of each instrument; document id the instrument.</summary>
    public const string LatestPrices = "latest-prices";

    /// <summary>
    /// The partition key of <see cref="LatestPrices"/>: <see cref="LatestPriceDocument.InstrumentId"/>.
    /// </summary>
    public const string LatestPricesPartitionKeyPath = "/instrumentId";
}
