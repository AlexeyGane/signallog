namespace SignalLog.Domain.Tests;

public sealed class ContractMonthTests
{
    [Fact]
    public void Is_written_as_the_instrument_id_writes_it()
    {
        Assert.Equal("2027-01", new ContractMonth(2027, 1).ToString());
    }

    [Fact]
    public void Adding_months_crosses_the_year()
    {
        Assert.Equal(new ContractMonth(2027, 2), new ContractMonth(2026, 12).AddMonths(2));
        Assert.Equal(new ContractMonth(2026, 11), new ContractMonth(2027, 1).AddMonths(-2));
    }

    [Theory]
    [InlineData(0)]
    [InlineData(13)]
    public void A_month_outside_1_to_12_is_refused(int month)
    {
        Assert.Throws<ArgumentOutOfRangeException>(() => new ContractMonth(2027, month));
    }
}
