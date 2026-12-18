using System.Globalization;
using System.Text.Json;

using Json.Schema;

namespace SignalLog.Contracts.Tests;

// The business day calendars of the reference data (ADR 0025): every file under contracts/reference matches the
// schema, is named by its ID and lists its dates in order, once, inside its coverage and never on a non-business
// weekday, and every calendar covers the next 12 months. The last test fails once a year until someone adds the
// next year: that is its purpose.
public sealed class BusinessCalendarTests
{
    private const string CalendarsFolder = "reference/business-calendars";
    private const string SchemaPath = "reference/schemas/business-calendar.json";
    private const string DateFormat = "yyyy-MM-dd";
    private const int CoverageMonths = 12;

    private static readonly JsonSchema Schema = LoadSchema();

    public static TheoryData<string> Calendars => [.. ListCalendars()];

    [Fact]
    public void Folder_holds_at_least_the_uk_business_days()
    {
        Assert.Contains("uk-business-days.json", ListCalendars());
    }

    [Theory]
    [MemberData(nameof(Calendars))]
    public void Calendar_matches_the_schema(string fileName)
    {
        using JsonDocument document = ReadCalendar(fileName);

        Assert.True(Schema.Evaluate(document.RootElement).IsValid, fileName);
    }

    [Theory]
    [MemberData(nameof(Calendars))]
    public void Calendar_is_named_by_its_id(string fileName)
    {
        using JsonDocument document = ReadCalendar(fileName);

        string id = document.RootElement.GetProperty("id").GetString()!;

        Assert.Equal(Path.GetFileNameWithoutExtension(fileName), id);
    }

    [Theory]
    [MemberData(nameof(Calendars))]
    public void Dates_are_sorted_unique_covered_and_not_on_a_non_business_weekday(string fileName)
    {
        using JsonDocument document = ReadCalendar(fileName);
        JsonElement root = document.RootElement;
        DateOnly coversFrom = ParseDate(root.GetProperty("coversFrom"));
        DateOnly coversThrough = ParseDate(root.GetProperty("coversThrough"));
        HashSet<DayOfWeek> weekend = [.. root.GetProperty("nonBusinessWeekdays").EnumerateArray()
            .Select(static day => Enum.Parse<DayOfWeek>(day.GetString()!))];
        DateOnly[] dates = [.. root.GetProperty("nonBusinessDays").EnumerateArray()
            .Select(static day => ParseDate(day.GetProperty("date")))];

        Assert.True(coversFrom <= coversThrough, $"{fileName}: coversFrom is after coversThrough");
        Assert.Equal(dates.Order().Distinct(), dates);
        Assert.All(dates, date => Assert.InRange(date, coversFrom, coversThrough));
        Assert.All(dates, date => Assert.DoesNotContain(date.DayOfWeek, weekend));
    }

    [Theory]
    [MemberData(nameof(Calendars))]
    public void Calendar_covers_the_next_12_months(string fileName)
    {
        using JsonDocument document = ReadCalendar(fileName);
        DateOnly today = DateOnly.FromDateTime(TimeProvider.System.GetUtcNow().UtcDateTime);
        DateOnly coversThrough = ParseDate(document.RootElement.GetProperty("coversThrough"));

        Assert.True(
            coversThrough >= today.AddMonths(CoverageMonths),
            $"{fileName} covers only through {coversThrough:yyyy-MM-dd}: add the next year from its source.");
    }

    private static string[] ListCalendars()
    {
        string folder = Path.Combine(AppContext.BaseDirectory, "contracts", CalendarsFolder);

        return [.. Directory.GetFiles(folder, "*.json").Select(static path => Path.GetFileName(path)).Order()];
    }

    private static JsonDocument ReadCalendar(string fileName)
    {
        string path = Path.Combine(AppContext.BaseDirectory, "contracts", CalendarsFolder, fileName);

        return JsonDocument.Parse(File.ReadAllText(path));
    }

    private static JsonSchema LoadSchema()
    {
        string path = Path.Combine(AppContext.BaseDirectory, "contracts", SchemaPath);
        using JsonDocument document = JsonDocument.Parse(File.ReadAllText(path));

        return JsonSchema.Build(document.RootElement.Clone(), new BuildOptions { SchemaRegistry = new() });
    }

    private static DateOnly ParseDate(JsonElement value)
    {
        return DateOnly.ParseExact(value.GetString()!, DateFormat, CultureInfo.InvariantCulture);
    }
}
