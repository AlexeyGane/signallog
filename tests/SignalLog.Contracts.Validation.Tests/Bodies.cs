using System.Text;

namespace SignalLog.Contracts.Validation.Tests;

// Bodies derived from the valid sample of contracts/, changed one string replacement at a time
internal static class Bodies
{
    public static string Valid { get; } = File.ReadAllText(
        Path.Combine(AppContext.BaseDirectory, "contracts", "samples", "price-tick", "v1", "valid-ttf-last.json"));

    public static string Replace(string oldValue, string newValue)
    {
        Assert.Contains(oldValue, Valid, StringComparison.Ordinal);

        return Valid.Replace(oldValue, newValue, StringComparison.Ordinal);
    }

    public static byte[] Utf8(string json)
    {
        return Encoding.UTF8.GetBytes(json);
    }
}
