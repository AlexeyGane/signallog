namespace SignalLog.Contracts;

/// <summary>
/// Names of the Service Bus topics, subscriptions and queues that producers and consumers share (ADR 0009), in one
/// place. The local emulator declares the same names in <c>eng/local/servicebus-config.json</c>.
/// </summary>
public static class ServiceBusEntities
{
    /// <summary>The topic every price tick goes to.</summary>
    public const string PriceTicksTopic = "price-ticks";

    /// <summary>The subscription of <see cref="PriceTicksTopic"/> that the ingestion stores (ADR 0008).</summary>
    public const string PersistSubscription = "persist";

    /// <summary>The subscription of <see cref="PriceTicksTopic"/> that the live push broadcasts (ADR 0015).</summary>
    public const string LivePushSubscription = "live-push";

    /// <summary>
    /// The queue whose scheduled messages run the replay adapter while the live demo runs (ADR 0024); see
    /// <see cref="ReplayDemoSlots"/>.
    /// </summary>
    public const string ReplayDemoQueue = "replay-demo";
}
