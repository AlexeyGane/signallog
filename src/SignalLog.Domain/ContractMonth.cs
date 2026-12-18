using System.Globalization;

namespace SignalLog.Domain;

/// <summary>
/// The delivery month of a monthly contract (ADR 0014): the last part of an instrument id such as
/// <c>NDEX.TFM.2027-01</c>.
/// </summary>
public readonly record struct ContractMonth
{
    /// <summary>The first month of a year.</summary>
    private const int January = 1;

    /// <summary>The last month of a year.</summary>
    private const int December = 12;

    /// <summary>Creates the contract month <paramref name="month"/> of <paramref name="year"/>.</summary>
    public ContractMonth(int year, int month)
    {
        ArgumentOutOfRangeException.ThrowIfLessThan(year, DateOnly.MinValue.Year);
        ArgumentOutOfRangeException.ThrowIfGreaterThan(year, DateOnly.MaxValue.Year);
        ArgumentOutOfRangeException.ThrowIfLessThan(month, January);
        ArgumentOutOfRangeException.ThrowIfGreaterThan(month, December);

        Year = year;
        Month = month;
    }

    /// <summary>The year, for example 2027.</summary>
    public int Year { get; }

    /// <summary>The month of the year, 1 for January to 12 for December.</summary>
    public int Month { get; }

    /// <summary>The first calendar day of the month, the first delivery day of a monthly gas contract.</summary>
    public DateOnly FirstDay => new(Year, Month, 1);

    /// <summary>The month that holds <paramref name="date"/>.</summary>
    public static ContractMonth FromDate(DateOnly date)
    {
        return new ContractMonth(date.Year, date.Month);
    }

    /// <summary>The month <paramref name="months"/> later, or earlier when the number is negative.</summary>
    public ContractMonth AddMonths(int months)
    {
        return FromDate(FirstDay.AddMonths(months));
    }

    /// <summary>
    /// The month as the instrument id writes it, <c>yyyy-MM</c> (ADR 0014), for example <c>2027-01</c>.
    /// </summary>
    public override string ToString()
    {
        // D4: the year with four digits; D2: the month with two digits, 01 to 12
        string year = Year.ToString("D4", CultureInfo.InvariantCulture);
        string month = Month.ToString("D2", CultureInfo.InvariantCulture);

        return $"{year}-{month}";
    }
}
