import { describe, expect, it, vi } from 'vitest';
import { barsSample, latestPricesSample } from './fixture';
import { createQueryApi, QueryApiError } from './queryApi';

const baseUrl = 'https://apim.example.net/query/v1';

/** A fetch that answers every request with the body and the status, and records the URLs it was called with. */
function fakeFetch(body: unknown, status = 200) {
  return vi.fn<typeof fetch>(() => Promise.resolve(Response.json(body, { status })));
}

describe('createQueryApi', () => {
  it('reads the latest prices from the base URL', async () => {
    const fetchResponse = fakeFetch(latestPricesSample);

    const prices = await createQueryApi(baseUrl, fetchResponse).getLatestPrices(new AbortController().signal);

    expect(prices).toEqual(latestPricesSample);
    expect(fetchResponse.mock.calls[0]?.[0]).toBe(`${baseUrl}/prices/latest`);
  });

  it('reads the bars of an instrument with the interval and the default number of bars', async () => {
    const fetchResponse = fakeFetch(barsSample);

    const bars = await createQueryApi(baseUrl, fetchResponse).getBars(
      'NDEX.TFM.2027-02',
      '5m',
      new AbortController().signal,
    );

    expect(bars).toEqual(barsSample);
    expect(fetchResponse.mock.calls[0]?.[0]).toBe(`${baseUrl}/instruments/NDEX.TFM.2027-02/bars?interval=5m`);
  });

  it('passes the signal that cancels the request', async () => {
    const fetchResponse = fakeFetch(latestPricesSample);
    const controller = new AbortController();

    await createQueryApi(baseUrl, fetchResponse).getLatestPrices(controller.signal);

    expect(fetchResponse.mock.calls[0]?.[1]?.signal).toBe(controller.signal);
  });

  it('fails with the HTTP status code of an answer other than HTTP 200', async () => {
    const api = createQueryApi(baseUrl, fakeFetch({ title: 'Bad Request' }, 400));

    const read = api.getBars('NDEX.TFM.2027-02', '1m', new AbortController().signal);

    await expect(read).rejects.toThrow(QueryApiError);
    await expect(read).rejects.toThrow('The Query API answered HTTP 400 to /instruments/NDEX.TFM.2027-02/bars');
  });
});
