namespace SignalLog.Adapters.Core;

/// <summary>
/// One fast noise layer of the replay price: random values at knots a few seconds apart, on top of the hourly and the
/// daily layer, so that a visitor sees the price go up and down.
/// </summary>
/// <remarks>
/// The layers are constants and not settings, because they are part of the algorithm: another value gives other prices
/// for the same seed, instrument and time.
/// </remarks>
/// <param name="KnotSeconds">Time between two knots, in whole seconds.</param>
/// <param name="AmplitudeTicks">
/// The most that the layer moves the price up or down, in minimum price steps
/// (<see cref="ReplayInstrument.TickSize"/>).
/// </param>
/// <seealso href="https://alexeygane.github.io/signallog/domain/replay-price-generator/#fast-layers"/>
public sealed record ReplayFastNoise(int KnotSeconds, double AmplitudeTicks)
{
    /// <summary>
    /// The fastest layer: a new knot every 2 seconds, as often as the page reads the prices, and 1 price step. The step
    /// is an assumption with a source for its size: the noise of prices at high frequency is of the order of the
    /// minimum price step [benzaquen-2016] (section 3, equation 6 and table III).
    /// </summary>
    /// <seealso href="https://alexeygane.github.io/signallog/domain/replay-price-generator/#fast-layers"/>
    /// <seealso href="https://arxiv.org/abs/1602.03011">[benzaquen-2016]</seealso>
    public static readonly ReplayFastNoise Seconds = new(KnotSeconds: 2, AmplitudeTicks: 1.0);

    /// <summary>
    /// The middle layer: a new knot every 15 seconds and 3 price steps, so the price moves within a bar of one minute.
    /// Both numbers are assumptions of the author; no source gives them.
    /// </summary>
    /// <seealso href="https://alexeygane.github.io/signallog/domain/replay-price-generator/#fast-layers"/>
    public static readonly ReplayFastNoise QuarterMinute = new(KnotSeconds: 15, AmplitudeTicks: 3.0);

    /// <summary>
    /// The slowest of the fast layers: a new knot every 60 seconds and 6 price steps, so neighbouring bars of one
    /// minute differ. Both numbers are assumptions of the author; no source gives them.
    /// </summary>
    /// <seealso href="https://alexeygane.github.io/signallog/domain/replay-price-generator/#fast-layers"/>
    public static readonly ReplayFastNoise Minute = new(KnotSeconds: 60, AmplitudeTicks: 6.0);

    /// <summary>The layers of the replay price.</summary>
    public static IReadOnlyList<ReplayFastNoise> Layers { get; } = [Seconds, QuarterMinute, Minute];
}
