using System.Text.Json;

using SignalLog.Adapters.Core;

namespace SignalLog.Adapters.Tests;

// The web UI takes the decimals of a price from its own list of tick sizes, so that list cannot drift from the products
public sealed class ReplayOptionsTests
{
    [Fact]
    public void Web_ui_lists_the_same_products_with_the_same_tick_sizes()
    {
        string path = Path.Combine(AppContext.BaseDirectory, "web", "tickSizes.json");
        Dictionary<string, decimal> expected = new ReplayOptions().Products.ToDictionary(
            static product => product.ProductId,
            static product => product.TickSize);

        Dictionary<string, decimal>? actual =
            JsonSerializer.Deserialize<Dictionary<string, decimal>>(File.ReadAllText(path));

        Assert.Equal(expected, actual);
    }
}
