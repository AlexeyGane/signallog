using System.Globalization;

using SignalLog.Contracts;

namespace SignalLog.Api.Core;

/// <summary>
/// Reads the query parameters that both requests for bars have (<see cref="BarParameters"/>). Each method takes the
/// values of its parameter, as many times as the query gives it (none when it is absent), returns the value or its
/// default, and adds an error under the name of the parameter when the value is wrong.
/// </summary>
internal static class BarParameterReader
{
    /// <summary>The message for a parameter that the query gives more than once.</summary>
    public const string RepeatedError = "Give the parameter at most once.";

    private const string IntervalError =
        $"Use {BarParameters.OneMinute}, {BarParameters.FiveMinutes} or {BarParameters.FifteenMinutes}.";

    private static readonly string LimitError = $"Use a whole number from 1 to {BarParameters.MaxLimit}.";

    /// <summary>The name of the bar length and the length itself.</summary>
    public static (string Name, TimeSpan Length) ReadInterval(
        IReadOnlyCollection<string?> values,
        Dictionary<string, string[]> errors)
    {
        if (values.Count > 1)
        {
            errors[BarParameters.Interval] = [RepeatedError];

            return (BarParameters.DefaultInterval, TimeSpan.Zero);
        }

        string name = values.SingleOrDefault() ?? BarParameters.DefaultInterval;
        if (!BarParameters.TryGetLength(name, out TimeSpan length))
        {
            errors[BarParameters.Interval] = [IntervalError];
        }

        return (name, length);
    }

    /// <summary>The most bars to return.</summary>
    public static int ReadLimit(IReadOnlyCollection<string?> values, Dictionary<string, string[]> errors)
    {
        int limit = BarParameters.DefaultLimit;
        if (values.Count > 1)
        {
            errors[BarParameters.Limit] = [RepeatedError];
        }
        else if (values.SingleOrDefault() is { } text && !TryParseLimit(text, out limit))
        {
            errors[BarParameters.Limit] = [LimitError];
        }

        return limit;
    }

    // Digits only: no sign, no spaces, no thousands separator, as the parameter appears in a URL
    private static bool TryParseLimit(string text, out int limit)
    {
        bool isNumber = int.TryParse(text, NumberStyles.None, CultureInfo.InvariantCulture, out limit);

        return isNumber && limit is >= 1 and <= BarParameters.MaxLimit;
    }
}
