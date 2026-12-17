namespace SignalLog.Api.Core;

/// <summary>What one call to <see cref="IPriceStore"/> returned and what it cost.</summary>
/// <typeparam name="T">The type of what was read.</typeparam>
/// <param name="Value">What was read.</param>
/// <param name="RequestCharge">The request units that Cosmos DB charged for it.</param>
public sealed record StoreRead<T>(T Value, double RequestCharge);
