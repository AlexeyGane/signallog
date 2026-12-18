namespace SignalLog.Store;

/// <summary>One non-business date of a <see cref="BusinessCalendarDocument"/>.</summary>
public sealed record BusinessCalendarDay
{
    /// <summary>The local date that is not a business day.</summary>
    public required DateOnly Date { get; init; }
}
