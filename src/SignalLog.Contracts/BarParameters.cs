namespace SignalLog.Contracts;

/// <summary>
/// The query parameters of <see cref="QueryRoutes.BarsV1"/>, their values and their defaults: what a client may ask
/// for and the API accepts, in one place.
/// </summary>
public static class BarParameters
{
    /// <summary>
    /// The query parameter of the bar length: <see cref="OneMinute"/>, <see cref="FiveMinutes"/> or
    /// <see cref="FifteenMinutes"/>.
    /// </summary>
    public const string Interval = "interval";

    /// <summary>The query parameter of the number of bars, from 1 to <see cref="MaxLimit"/>.</summary>
    public const string Limit = "limit";

    /// <summary>Bars of one minute.</summary>
    public const string OneMinute = "1m";

    /// <summary>Bars of five minutes.</summary>
    public const string FiveMinutes = "5m";

    /// <summary>Bars of fifteen minutes.</summary>
    public const string FifteenMinutes = "15m";

    /// <summary>The bar length when the request names none.</summary>
    public const string DefaultInterval = OneMinute;

    /// <summary>The number of bars when the request names none: two hours of one-minute bars.</summary>
    public const int DefaultLimit = 120;

    /// <summary>The most bars one request may ask for; it bounds what one call reads from the store.</summary>
    public const int MaxLimit = 500;

    /// <summary>
    /// The length of the interval <paramref name="name"/>; false for a name that is not one of the three. Names are
    /// matched exactly: <c>1M</c> is not <c>1m</c>.
    /// </summary>
    public static bool TryGetLength(string? name, out TimeSpan length)
    {
        length = name switch
        {
            OneMinute => TimeSpan.FromMinutes(1),
            FiveMinutes => TimeSpan.FromMinutes(5),
            FifteenMinutes => TimeSpan.FromMinutes(15),
            _ => TimeSpan.Zero,
        };

        return length != TimeSpan.Zero;
    }
}
