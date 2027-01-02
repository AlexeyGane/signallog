using Microsoft.Azure.Cosmos;

using SignalLog.Store;
using SignalLog.Testing;

namespace SignalLog.Api.IntegrationTests;

// The containers that the other integration tests use. These tests need no Cosmos DB, so CI runs them as well
public sealed class CosmosFixtureTests
{
    [Theory]
    [InlineData(CosmosResources.PriceTicks, CosmosResources.PriceTicksPartitionKeyPath)]
    [InlineData(CosmosResources.LatestPrices, CosmosResources.LatestPricesPartitionKeyPath)]
    public void Test_container_indexes_only_the_declared_paths(string id, string partitionKeyPath)
    {
        ContainerProperties container = CosmosFixture.ReadContainer(id);

        Assert.Equal(id, container.Id);
        Assert.Equal(partitionKeyPath, container.PartitionKeyPath);
        Assert.Equal(IndexingMode.Consistent, container.IndexingPolicy.IndexingMode);
        Assert.Equal(["/*"], container.IndexingPolicy.ExcludedPaths.Select(static path => path.Path));
        Assert.NotEmpty(container.IndexingPolicy.IncludedPaths);
        Assert.DoesNotContain("/*", container.IndexingPolicy.IncludedPaths.Select(static path => path.Path));
    }

    [Fact]
    public void Test_container_of_the_ticks_keeps_the_declared_time_to_live()
    {
        // 90 days (ADR 0008)
        int expected = (int)TimeSpan.FromDays(90).TotalSeconds;

        Assert.Equal(expected, CosmosFixture.ReadContainer(CosmosResources.PriceTicks).DefaultTimeToLive);
        Assert.Null(CosmosFixture.ReadContainer(CosmosResources.LatestPrices).DefaultTimeToLive);
    }
}
