using SignalLog.Api.Core;
using SignalLog.Contracts;

namespace SignalLog.Api.Tests;

public sealed class BarSeriesRequestTests
{
    private const string TwoInstruments = "NDEX.TFM.2027-02,IFEU.BRN.2027-03";

    private static readonly string[] None = [];

    [Fact]
    public void A_request_with_instruments_only_gets_the_defaults()
    {
        RequestResult<BarSeriesRequest> result = BarSeriesRequest.Create([TwoInstruments], None, None, None);

        Assert.True(result.IsValid);
        Assert.Equal(["NDEX.TFM.2027-02", "IFEU.BRN.2027-03"], result.Request.InstrumentIds);
        Assert.Equal("1m", result.Request.Interval);
        Assert.Equal(TimeSpan.FromMinutes(1), result.Request.Length);
        Assert.Equal(120, result.Request.Limit);
        Assert.Null(result.Request.OldestStart);
    }

    [Theory]
    [InlineData("NDEX.TFM.2027-02", true)]
    [InlineData("AAAA.A.2027,AAAA.B.2027,AAAA.C.2027,AAAA.D.2027", true)]
    [InlineData("AAAA.A.2027,AAAA.B.2027,AAAA.C.2027,AAAA.D.2027,AAAA.E.2027", false)]
    [InlineData("NDEX.TFM.2027-02,NDEX.TFM.2027-02", false)]
    [InlineData("NDEX.TFM.2027-02,", false)]
    [InlineData("NDEX.TFM.2027-02, IFEU.BRN.2027-03", false)]
    [InlineData("TTF M+1", false)]
    [InlineData("", false)]
    [InlineData(null, false)]
    public void From_one_to_four_different_instruments_are_accepted(string? instrumentIds, bool isValid)
    {
        RequestResult<BarSeriesRequest> result = BarSeriesRequest.Create([instrumentIds], None, None, None);

        Assert.Equal(isValid, result.IsValid);
        if (!isValid)
        {
            Assert.Equal(BarParameters.InstrumentIds, Assert.Single(result.Errors).Key);
        }
    }

    [Fact]
    public void A_request_without_instruments_is_refused()
    {
        RequestResult<BarSeriesRequest> result = BarSeriesRequest.Create(None, None, None, None);

        Assert.False(result.IsValid);
        Assert.Equal(BarParameters.InstrumentIds, Assert.Single(result.Errors).Key);
    }

    [Theory]
    [InlineData("1m", "2026-12-17T09:17:42.123Z", "2026-12-17T09:17:00Z")]
    [InlineData("5m", "2026-12-17T09:17:42Z", "2026-12-17T09:15:00Z")]
    [InlineData("15m", "2026-12-17T09:15:00.000Z", "2026-12-17T09:15:00Z")]
    [InlineData("15m", "2026-12-17T09:14:59.9999999Z", "2026-12-17T09:00:00Z")]
    public void Since_starts_at_the_bar_that_contains_it(string interval, string since, string oldestStart)
    {
        RequestResult<BarSeriesRequest> result = BarSeriesRequest.Create([TwoInstruments], [interval], None, [since]);

        Assert.True(result.IsValid);
        Assert.Equal(
            DateTimeOffset.Parse(oldestStart, System.Globalization.CultureInfo.InvariantCulture),
            result.Request.OldestStart);
    }

    [Theory]
    [InlineData("2026-12-17T09:15:00")]
    [InlineData("2026-12-17T09:15:00+00:00")]
    [InlineData("2026-12-17T10:15:00+01:00")]
    [InlineData("2026-12-17")]
    [InlineData("2026-02-30T09:15:00Z")]
    [InlineData("2026-12-17t09:15:00z")]
    [InlineData(" 2026-12-17T09:15:00Z")]
    [InlineData("1766000000")]
    [InlineData("")]
    public void Since_that_is_not_a_time_in_utc_is_refused(string since)
    {
        RequestResult<BarSeriesRequest> result = BarSeriesRequest.Create([TwoInstruments], None, None, [since]);

        Assert.False(result.IsValid);
        Assert.Equal(BarParameters.Since, Assert.Single(result.Errors).Key);
    }

    [Fact]
    public void Every_wrong_or_repeated_parameter_is_named_at_once()
    {
        RequestResult<BarSeriesRequest> result = BarSeriesRequest.Create(
            [TwoInstruments, TwoInstruments],
            ["2m"],
            ["501"],
            ["2026-12-17T09:15:00Z", "2026-12-17T09:16:00Z"]);

        Assert.False(result.IsValid);
        Assert.Null(result.Request);
        Assert.Equal(
            [BarParameters.InstrumentIds, BarParameters.Interval, BarParameters.Limit, BarParameters.Since],
            result.Errors.Keys.Order(StringComparer.Ordinal));
    }
}
