using SignalLog.Adapters.Core;

namespace SignalLog.Adapters.Tests;

// The app setting Replay__FastLayers: a text of layers is read as it is written, and a text that is not one, or whose
// layers would leave the band of a product, is refused when the replay starts.
public sealed class ReplayFastNoiseTests
{
    [Fact]
    public void A_text_gives_its_layers()
    {
        Assert.Equal([new ReplayFastNoise(7, 1.5), new ReplayFastNoise(20, 3)], ReplayFastNoise.Parse("7:1.5, 20:3"));
        Assert.Equal([], ReplayFastNoise.Parse(""));
    }

    [Theory]
    [InlineData("7")]
    [InlineData("7:1:2")]
    [InlineData("0:1")]
    [InlineData("-7:1")]
    [InlineData("7:-1")]
    [InlineData("7:one")]
    [InlineData("7:1, 7:2")]
    public void A_text_that_is_not_a_list_of_layers_is_refused(string text)
    {
        Assert.Null(ReplayFastNoise.Parse(text));
        Assert.False(new ReplayOptions { FastLayers = text }.HasValidFastLayers());
    }

    // The smallest band is that of Brent: 6 % of 91 USD/bbl is 546 price steps of 0.01 USD/bbl
    [Theory]
    [InlineData(ReplayOptions.DefaultFastLayers, true)]
    [InlineData("", true)]
    [InlineData("2:300, 15:247", false)]
    public void The_layers_stay_inside_the_band_of_every_product(string text, bool valid)
    {
        Assert.Equal(valid, new ReplayOptions { FastLayers = text }.HasValidFastLayers());
    }
}
