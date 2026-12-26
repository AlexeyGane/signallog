using System.Globalization;

namespace SignalLog.Adapters.Core;

/// <summary>
/// One fast noise layer of the replay price: random values at knots a few seconds apart, on top of the hourly and the
/// daily layer, so that a visitor sees the price go up and down. The layers are the setting
/// <see cref="ReplayOptions.FastLayers"/>.
/// </summary>
/// <param name="KnotSeconds">Time between two knots, in whole seconds.</param>
/// <param name="AmplitudeTicks">
/// The most that the layer moves the price up or down, in minimum price steps
/// (<see cref="ReplayInstrument.TickSize"/>).
/// </param>
/// <seealso href="https://alexeygane.github.io/signallog/domain/replay-price-generator/#fast-layers"/>
public sealed record ReplayFastNoise(int KnotSeconds, double AmplitudeTicks)
{
    /// <summary>
    /// The layers of a text such as <c>2:1, 15:3</c>: for each layer the seconds between two knots, a colon and the
    /// amplitude in price steps. An empty text has no layers. Null when the text is something else.
    /// </summary>
    public static IReadOnlyList<ReplayFastNoise>? Parse(string text)
    {
        ArgumentNullException.ThrowIfNull(text);

        List<ReplayFastNoise> layers = [];
        foreach (string part in text.Split(',', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries))
        {
            string[] numbers = part.Split(':');
            if (numbers.Length != 2
                || !int.TryParse(numbers[0], NumberStyles.None, CultureInfo.InvariantCulture, out int seconds)
                || !double.TryParse(
                    numbers[1],
                    NumberStyles.AllowDecimalPoint,
                    CultureInfo.InvariantCulture,
                    out double amplitude)
                || seconds == 0
                || layers.Exists(layer => layer.KnotSeconds == seconds))
            {
                return null;
            }

            layers.Add(new ReplayFastNoise(seconds, amplitude));
        }

        return layers;
    }
}
