using SignalLog.Api.Core;
using SignalLog.Contracts;

namespace SignalLog.Api.Tests;

public sealed class BarRequestTests
{
    private static readonly string[] None = [];

    [Fact]
    public void A_request_without_parameters_gets_the_defaults()
    {
        BarRequest request = Valid(BarRequest.Create(Ticks.InstrumentId, None, None));

        Assert.Equal(Ticks.InstrumentId, request.InstrumentId);
        Assert.Equal("1m", request.Interval);
        Assert.Equal(TimeSpan.FromMinutes(1), request.Length);
        Assert.Equal(120, request.Limit);
    }

    [Theory]
    [InlineData("1m", 1)]
    [InlineData("5m", 5)]
    [InlineData("15m", 15)]
    public void Each_interval_gives_its_length(string interval, int minutes)
    {
        BarRequest request = Valid(BarRequest.Create(Ticks.InstrumentId, [interval], ["500"]));

        Assert.Equal(interval, request.Interval);
        Assert.Equal(TimeSpan.FromMinutes(minutes), request.Length);
        Assert.Equal(BarParameters.MaxLimit, request.Limit);
    }

    [Theory]
    [InlineData("1h")]
    [InlineData("1M")]
    [InlineData("")]
    [InlineData(" 1m")]
    public void Another_interval_is_refused(string interval)
    {
        RequestResult<BarRequest> result = BarRequest.Create(Ticks.InstrumentId, [interval], None);

        Assert.False(result.IsValid);
        Assert.Null(result.Request);
        Assert.Equal(BarParameters.Interval, Assert.Single(result.Errors).Key);
    }

    [Theory]
    [InlineData("0")]
    [InlineData("501")]
    [InlineData("-1")]
    [InlineData("+5")]
    [InlineData("1.5")]
    [InlineData("1,000")]
    [InlineData(" 5")]
    [InlineData("")]
    [InlineData("99999999999")]
    public void A_limit_outside_1_to_500_or_not_a_whole_number_is_refused(string limit)
    {
        RequestResult<BarRequest> result = BarRequest.Create(Ticks.InstrumentId, None, [limit]);

        Assert.False(result.IsValid);
        Assert.Null(result.Request);
        Assert.Equal(BarParameters.Limit, Assert.Single(result.Errors).Key);
    }

    [Theory]
    [InlineData("1")]
    [InlineData("500")]
    public void The_limits_of_the_range_are_accepted(string limit)
    {
        Assert.True(BarRequest.Create(Ticks.InstrumentId, None, [limit]).IsValid);
    }

    [Fact]
    public void A_repeated_parameter_is_refused()
    {
        RequestResult<BarRequest> result = BarRequest.Create(Ticks.InstrumentId, ["1m", "5m"], ["10", "20"]);

        Assert.False(result.IsValid);
        Assert.Null(result.Request);
        Assert.Equal([BarParameters.Interval, BarParameters.Limit], result.Errors.Keys.Order(StringComparer.Ordinal));
    }

    [Theory]
    [InlineData("TTF M+1")]
    [InlineData("ndex.tfm.2027-02")]
    [InlineData("")]
    [InlineData(null)]
    public void A_malformed_instrument_is_refused(string? instrumentId)
    {
        RequestResult<BarRequest> result = BarRequest.Create(instrumentId, None, None);

        Assert.False(result.IsValid);
        Assert.Null(result.Request);
        Assert.Equal(QueryRoutes.InstrumentIdParameter, Assert.Single(result.Errors).Key);
    }

    [Fact]
    public void Every_wrong_parameter_is_named_at_once()
    {
        RequestResult<BarRequest> result = BarRequest.Create("TTF", ["2m"], ["0"]);

        Assert.False(result.IsValid);
        Assert.Null(result.Request);
        Assert.Equal(3, result.Errors.Count);
    }

    private static BarRequest Valid(RequestResult<BarRequest> result)
    {
        Assert.True(result.IsValid);
        Assert.Empty(result.Errors);

        return result.Request;
    }
}
