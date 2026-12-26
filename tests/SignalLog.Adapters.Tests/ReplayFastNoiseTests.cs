using SignalLog.Adapters.Core;

namespace SignalLog.Adapters.Tests;

// The fast noise layers leave room for the slow ones: the generator takes their reach out of the band of the product.
public sealed class ReplayFastNoiseTests
{
    [Fact]
    public void The_fast_layers_stay_inside_the_band_of_every_product()
    {
        double reachTicks = ReplayFastNoise.Layers.Sum(static layer => layer.AmplitudeTicks);

        Assert.All(new ReplayOptions().Products, product =>
            Assert.True(reachTicks * (double)product.TickSize < (double)product.BasePrice * product.Range));
    }
}
