namespace SignalLog.Contracts;

/// <summary>
/// The query parameters of <see cref="QueryRoutes.BarsV1"/> and <see cref="QueryRoutes.BarSeriesV1"/>, their values and
/// their defaults: what a client may ask for and the API accepts, in one place.
/// </summary>
public static class BarParameters
{
    /// <summary>
    /// The query parameter of the bar length: <see cref="OneMinute"/>, <see cref="FiveMinutes"/> or
    /// <see cref="FifteenMinutes"/>.
    /// </summary>
    public const string Interval = "interval";

    /// <summary>
    /// The query parameter of the number of bars of each instrument, from 1 to <see cref="MaxLimit"/>.
    /// </summary>
    public const string Limit = "limit";

    /// <summary>
    /// The query parameter of the instruments of <see cref="QueryRoutes.BarSeriesV1"/>, required: from 1 to
    /// <see cref="MaxInstruments"/> instrument IDs (ADR 0014) with <see cref="InstrumentIdSeparator"/> between them.
    /// </summary>
    public const string InstrumentIds = "instrumentIds";

    /// <summary>
    /// The query parameter of <see cref="QueryRoutes.BarSeriesV1"/> that asks only for what is new: a time in UTC. The
    /// answer starts with the bar that contains it, which is whole, because it may have been open when the client read
    /// it.
    /// </summary>
    public const string Since = "since";

    /// <summary>Separates the values of <see cref="InstrumentIds"/>.</summary>
    public const char InstrumentIdSeparator = ',';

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
    /// The most instruments one request may name: a chart with more lines is hard to read, and each instrument gets
    /// only its share of the ticks that a request may read.
    /// </summary>
    public const int MaxInstruments = 4;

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
