using System.Globalization;

using SignalLog.Contracts;

namespace SignalLog.Api.Core;

/// <summary>A checked request for the bars of several instruments (<see cref="QueryRoutes.BarSeriesV1"/>).</summary>
public sealed record BarSeriesRequest
{
    // The messages of the HTTP 400 answer; those of the interval and the limit are in BarParameterReader
    private const string SinceError = "Use a time in UTC with a trailing Z, for example 2026-12-17T09:15:00.000Z.";

    // The timestamps of the contract (ADR 0017): a trailing Z and up to seven decimals of a second. F writes a decimal
    // only when it is there, and the point before it belongs to it
    private const string SinceFormat = "yyyy'-'MM'-'dd'T'HH':'mm':'ss.FFFFFFF'Z'";

    private static readonly string InstrumentIdsError =
        $"Name 1 to {BarParameters.MaxInstruments} different instruments, separated by commas, each as"
        + " {venueMic}.{productCode}.{deliveryPeriodId}, for example NDEX.TFM.2027-02,IFEU.BRN.2027-03.";

    private BarSeriesRequest()
    {
    }

    /// <summary>The instruments (ADR 0014) in the order of the request, each once.</summary>
    public required IReadOnlyList<string> InstrumentIds { get; init; }

    /// <summary>The name of the bar length, one of those in <see cref="BarParameters"/>.</summary>
    public required string Interval { get; init; }

    /// <summary>The bar length.</summary>
    public required TimeSpan Length { get; init; }

    /// <summary>The most bars to return for each instrument.</summary>
    public required int Limit { get; init; }

    /// <summary>
    /// The start of the oldest bar to return: the bar that contains <see cref="BarParameters.Since"/>, so that this bar
    /// is whole; null without the parameter.
    /// </summary>
    public required DateTimeOffset? OldestStart { get; init; }

    /// <summary>
    /// Checks the values of the query parameters <see cref="BarParameters.InstrumentIds"/>,
    /// <see cref="BarParameters.Interval"/>, <see cref="BarParameters.Limit"/> and <see cref="BarParameters.Since"/>,
    /// each as many times as the query gives it (none when it is absent). Every wrong parameter gets its error, so one
    /// answer names them all.
    /// </summary>
    public static RequestResult<BarSeriesRequest> Create(
        IReadOnlyCollection<string?> instrumentIdsValues,
        IReadOnlyCollection<string?> intervalValues,
        IReadOnlyCollection<string?> limitValues,
        IReadOnlyCollection<string?> sinceValues)
    {
        ArgumentNullException.ThrowIfNull(instrumentIdsValues);
        ArgumentNullException.ThrowIfNull(intervalValues);
        ArgumentNullException.ThrowIfNull(limitValues);
        ArgumentNullException.ThrowIfNull(sinceValues);

        Dictionary<string, string[]> errors = [];
        string[] instrumentIds = ReadInstrumentIds(instrumentIdsValues, errors);
        (string interval, TimeSpan length) = BarParameterReader.ReadInterval(intervalValues, errors);
        int limit = BarParameterReader.ReadLimit(limitValues, errors);
        DateTimeOffset? since = ReadSince(sinceValues, errors);
        if (errors.Count > 0)
        {
            return new RequestResult<BarSeriesRequest>(errors);
        }

        BarSeriesRequest request = new()
        {
            InstrumentIds = instrumentIds,
            Interval = interval,
            Length = length,
            Limit = limit,
            OldestStart = since is { } time ? BarBuilder.GetBarStart(time, length) : null,
        };

        return new RequestResult<BarSeriesRequest>(request);
    }

    private static string[] ReadInstrumentIds(
        IReadOnlyCollection<string?> values,
        Dictionary<string, string[]> errors)
    {
        if (values.Count > 1)
        {
            errors[BarParameters.InstrumentIds] = [BarParameterReader.RepeatedError];

            return [];
        }

        string[] instrumentIds = values.SingleOrDefault()?.Split(BarParameters.InstrumentIdSeparator) ?? [];
        bool isValid = instrumentIds.Length is >= 1 and <= BarParameters.MaxInstruments
            && instrumentIds.All(Identifiers.IsInstrumentId)
            && instrumentIds.Distinct(StringComparer.Ordinal).Count() == instrumentIds.Length;
        if (!isValid)
        {
            errors[BarParameters.InstrumentIds] = [InstrumentIdsError];
        }

        return instrumentIds;
    }

    private static DateTimeOffset? ReadSince(IReadOnlyCollection<string?> values, Dictionary<string, string[]> errors)
    {
        if (values.Count > 1)
        {
            errors[BarParameters.Since] = [BarParameterReader.RepeatedError];

            return null;
        }

        if (values.SingleOrDefault() is not { } text)
        {
            return null;
        }

        bool isTime = DateTimeOffset.TryParseExact(
            text,
            SinceFormat,
            CultureInfo.InvariantCulture,
            DateTimeStyles.AssumeUniversal,
            out DateTimeOffset since);
        if (!isTime)
        {
            errors[BarParameters.Since] = [SinceError];
        }

        return since;
    }
}
