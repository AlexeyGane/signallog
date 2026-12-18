using System.Net;

using Microsoft.Azure.Cosmos;

using SignalLog.Domain;

namespace SignalLog.Store;

/// <summary>
/// Reads a business day calendar from the container <see cref="CosmosResources.BusinessCalendars"/> with one point
/// read, about one request unit (ADR 0025). The apps only read it; iac.yml and the local start script load it.
/// </summary>
public sealed class CosmosBusinessCalendarSource : IBusinessCalendarSource
{
    private readonly Container _calendars;

    /// <summary>Creates the source over the container of the database <paramref name="databaseName"/>.</summary>
    public CosmosBusinessCalendarSource(CosmosClient client, string databaseName)
    {
        ArgumentNullException.ThrowIfNull(client);
        ArgumentException.ThrowIfNullOrWhiteSpace(databaseName);

        _calendars = client.GetContainer(databaseName, CosmosResources.BusinessCalendars);
    }

    /// <inheritdoc/>
    public async Task<BusinessCalendar> GetAsync(string calendarId, CancellationToken cancellationToken)
    {
        ArgumentException.ThrowIfNullOrWhiteSpace(calendarId);

        try
        {
            ItemResponse<BusinessCalendarDocument> response = await _calendars.ReadItemAsync<BusinessCalendarDocument>(
                calendarId,
                new PartitionKey(calendarId),
                cancellationToken: cancellationToken).ConfigureAwait(false);

            return response.Resource.ToCalendar();
        }
        catch (CosmosException exception) when (exception.StatusCode == HttpStatusCode.NotFound)
        {
            // HTTP 404: the reference data was not loaded; without the calendar the caller must not guess (ADR 0025)
            throw new InvalidOperationException(
                $"The calendar {calendarId} is not in the container {CosmosResources.BusinessCalendars}.",
                exception);
        }
    }
}
