using System.Globalization;

using SignalLog.Contracts;

namespace SignalLog.Api.Core;

/// <summary>A checked request for the bars of one instrument (<see cref="QueryRoutes.BarsV1"/>).</summary>
public sealed record BarRequest
{
    // The messages of the HTTP 400 answer, one per parameter that is wrong
    private const string InstrumentIdError =
        "Use {venueMic}.{productCode}.{deliveryPeriodId}, for example NDEX.TFM.2027-02.";

    private const string IntervalError =
        $"Use {BarParameters.OneMinute}, {BarParameters.FiveMinutes} or {BarParameters.FifteenMinutes}.";

    private const string RepeatedError = "Give the parameter at most once.";
    private static readonly string LimitError = $"Use a whole number from 1 to {BarParameters.MaxLimit}.";

    private BarRequest()
    {
    }

    /// <summary>The instrument (ADR 0014).</summary>
    public required string InstrumentId { get; init; }

    /// <summary>The name of the bar length, one of those in <see cref="BarParameters"/>.</summary>
    public required string Interval { get; init; }

    /// <summary>The bar length.</summary>
    public required TimeSpan Length { get; init; }

    /// <summary>The most bars to return.</summary>
    public required int Limit { get; init; }

    /// <summary>
    /// Checks the request for <paramref name="instrumentId"/> with the values of the query parameters
    /// <see cref="BarParameters.Interval"/> and <see cref="BarParameters.Limit"/>, each as many times as the query
    /// gives it (none when it is absent). Every wrong parameter gets its error, so one answer names them all.
    /// </summary>
    public static BarRequestResult Create(
        string? instrumentId,
        IReadOnlyCollection<string?> intervalValues,
        IReadOnlyCollection<string?> limitValues)
    {
        ArgumentNullException.ThrowIfNull(intervalValues);
        ArgumentNullException.ThrowIfNull(limitValues);

        Dictionary<string, string[]> errors = [];
        if (!Identifiers.IsInstrumentId(instrumentId))
        {
            errors[QueryRoutes.InstrumentIdParameter] = [InstrumentIdError];
        }

        string interval = BarParameters.DefaultInterval;
        TimeSpan length = TimeSpan.Zero;
        if (intervalValues.Count > 1)
        {
            errors[BarParameters.Interval] = [RepeatedError];
        }
        else
        {
            interval = intervalValues.SingleOrDefault() ?? BarParameters.DefaultInterval;
            if (!BarParameters.TryGetLength(interval, out length))
            {
                errors[BarParameters.Interval] = [IntervalError];
            }
        }

        int limit = BarParameters.DefaultLimit;
        if (limitValues.Count > 1)
        {
            errors[BarParameters.Limit] = [RepeatedError];
        }
        else if (limitValues.SingleOrDefault() is { } text && !TryParseLimit(text, out limit))
        {
            errors[BarParameters.Limit] = [LimitError];
        }

        if (errors.Count > 0)
        {
            return BarRequestResult.FromErrors(errors);
        }

        BarRequest request = new()
        {
            InstrumentId = instrumentId!,
            Interval = interval,
            Length = length,
            Limit = limit,
        };

        return BarRequestResult.FromRequest(request);
    }

    // Digits only: no sign, no spaces, no thousands separator, as the parameter appears in a URL
    private static bool TryParseLimit(string text, out int limit)
    {
        bool isNumber = int.TryParse(text, NumberStyles.None, CultureInfo.InvariantCulture, out limit);

        return isNumber && limit is >= 1 and <= BarParameters.MaxLimit;
    }
}
