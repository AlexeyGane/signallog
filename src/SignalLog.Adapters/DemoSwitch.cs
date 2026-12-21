namespace SignalLog.Adapters;

/// <summary>
/// The kill switch of the live demo (ADR 0024) as the adapter app sees it; bound to the section
/// <see cref="AppSettings.Demo"/> with the options pattern [ms-options-pattern].
/// </summary>
public sealed class DemoSwitch
{
    /// <summary>False stops the chain of the live demo at its next slot. On by default, as on the API.</summary>
    public bool Enabled { get; set; } = true;
}
