using System.Text.Json;

using SignalLog.Adapters.Core;
using SignalLog.Contracts;
using SignalLog.Domain;
using SignalLog.Store;

namespace SignalLog.Adapters.Tests;

// The calendars of contracts/reference/business-calendars, read with the JSON options of the Cosmos DB client, so the
// replay tests run on the reference data that iac.yml loads and on the document mapping of the store (ADR 0025)
internal static class ReferenceCalendars
{
    public static BusinessCalendar UkBusinessDays { get; } = Load(ReplayOptions.UkBusinessDays);

    public static BusinessCalendarDocument ReadDocument(string calendarId)
    {
        string path = Path.Combine(
            AppContext.BaseDirectory, "contracts", "reference", "business-calendars", calendarId + ".json");

        return JsonSerializer.Deserialize<BusinessCalendarDocument>(File.ReadAllText(path), ContractJson.Options)!;
    }

    private static BusinessCalendar Load(string calendarId)
    {
        return ReadDocument(calendarId).ToCalendar();
    }
}
