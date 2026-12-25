namespace SignalLog.Adapters.Core;

/// <summary>
/// One fast noise layer of the replay price: random values at knots a few seconds apart, on top of the hourly and the
/// daily layer, so that a visitor sees the price go up and down. The amplitudes are assumptions of the author, not
/// measurements of a market (ADR 0011).
/// </summary>
/// <param name="KnotSeconds">Time between two knots, in seconds.</param>
/// <param name="AmplitudeTicks">
/// The most that the layer moves the price up or down, in minimum price steps
/// (<see cref="ReplayInstrument.TickSize"/>).
/// </param>
/// <seealso href="https://alexeygane.github.io/signallog/domain/replay-price-generator/#fast-layers"/>
public sealed record ReplayFastNoise(int KnotSeconds, double AmplitudeTicks)
{
    /// <summary>
    /// The layers, from the fastest: 1 step around the price every 2 seconds, 3 steps in a quarter of a minute and
    /// 6 steps in a minute.
    /// </summary>
    public static readonly IReadOnlyList<ReplayFastNoise> Layers = [new(2, 1.0), new(15, 3.0), new(60, 6.0)];

    /// <summary>The most that all layers together move the price up or down, in minimum price steps.</summary>
    public static readonly double ReachTicks = Layers.Sum(static layer => layer.AmplitudeTicks);
}
