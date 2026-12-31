using SignalLog.Ingestion.Core;

namespace SignalLog.Ingestion.Tests;

public sealed class PersistOptionsTests
{
    [Fact]
    public void The_default_limits_are_valid()
    {
        Assert.True(new PersistOptions().HasValidTimeLimits());
    }

    [Theory]
    [InlineData(0, 50)]
    [InlineData(-1, 50)]
    [InlineData(50, 50)]
    [InlineData(51, 50)]
    public void The_total_must_be_longer_than_the_history(int historySeconds, int totalSeconds)
    {
        PersistOptions options = new()
        {
            HistoryTimeLimit = TimeSpan.FromSeconds(historySeconds),
            TotalTimeLimit = TimeSpan.FromSeconds(totalSeconds),
        };

        Assert.False(options.HasValidTimeLimits());
    }
}
