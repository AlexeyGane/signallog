using SignalLog.Contracts;

namespace SignalLog.Api.Core;

/// <summary>A checked request for the bars of one instrument (<see cref="QueryRoutes.BarsV1"/>).</summary>
public sealed record BarRequest
{
    // The message of the HTTP 400 answer for a wrong instrument; those of the query parameters are in
    // BarParameterReader
    private const string InstrumentIdError =
        "Use {venueMic}.{productCode}.{deliveryPeriodId}, for example NDEX.TFM.2027-02.";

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
    public static RequestResult<BarRequest> Create(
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

        (string interval, TimeSpan length) = BarParameterReader.ReadInterval(intervalValues, errors);
        int limit = BarParameterReader.ReadLimit(limitValues, errors);
        if (errors.Count > 0)
        {
            return new RequestResult<BarRequest>(errors);
        }

        BarRequest request = new()
        {
            InstrumentId = instrumentId!,
            Interval = interval,
            Length = length,
            Limit = limit,
        };

        return new RequestResult<BarRequest>(request);
    }
}
