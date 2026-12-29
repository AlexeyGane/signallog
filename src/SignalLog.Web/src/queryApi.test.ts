import { afterEach, describe, expect, it, vi } from 'vitest';
import { barSeriesSample, barsSample, latestPricesSample } from './fixture';
import { firstAnswerMilliseconds } from './liveDemo';
import { createQueryApi, QueryApiError, readTimeoutMilliseconds } from './queryApi';

const baseUrl = 'https://apim.example.net/query/v1';

/** A fetch that answers every request with the body and the status, and records the URLs it was called with. */
function fakeFetch(body: unknown, status = 200) {
  return vi.fn<typeof fetch>(() => Promise.resolve(Response.json(body, { status })));
}

describe('createQueryApi', () => {
  afterEach(() => {
    vi.restoreAllMocks();
  });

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

  it('reads the bars of several instruments, and only the new ones with a time', async () => {
    const fetchResponse = fakeFetch(barSeriesSample);
    const api = createQueryApi(baseUrl, fetchResponse);
    const instrumentIds = ['NDEX.TFM.2027-02', 'IFEU.BRN.2027-03'];
    const { signal } = new AbortController();

    const series = await api.getBarSeries(instrumentIds, '5m', null, signal);
    await api.getBarSeries(instrumentIds, '1m', Date.parse('2026-12-17T09:15:00Z'), signal);

    expect(series).toEqual(barSeriesSample);
    const path = `${baseUrl}/bars?instrumentIds=NDEX.TFM.2027-02,IFEU.BRN.2027-03`;
    expect(fetchResponse.mock.calls.map(([url]) => url)).toEqual([
      `${path}&interval=5m`,
      `${path}&interval=1m&since=2026-12-17T09%3A15%3A00.000Z`,
    ]);
  });

  it('passes the signal that cancels the request', async () => {
    const fetchResponse = fakeFetch(latestPricesSample);
    const controller = new AbortController();

    await createQueryApi(baseUrl, fetchResponse).getLatestPrices(controller.signal);

    const passed = fetchResponse.mock.calls[0]?.[1]?.signal;
    expect(passed?.aborted).toBe(false);
    controller.abort();
    expect(passed?.aborted).toBe(true);
  });

  it('cancels a request that takes longer than the timeout, without cancelling the signal of the caller', async () => {
    const timeout = new AbortController();
    const createTimeout = vi.spyOn(AbortSignal, 'timeout').mockReturnValue(timeout.signal);
    const caller = new AbortController();
    // A fetch that never answers and fails when its signal is cancelled, as the one of the browser does
    const hanging = vi.fn<typeof fetch>(
      (_input, init) =>
        new Promise((_resolve, reject) => {
          init?.signal?.addEventListener('abort', () => {
            reject(new DOMException('The operation timed out.', 'TimeoutError'));
          });
        }),
    );

    const read = createQueryApi(baseUrl, hanging).getLatestPrices(caller.signal);
    timeout.abort();

    await expect(read).rejects.toThrow('The operation timed out.');
    expect(createTimeout).toHaveBeenCalledExactlyOnceWith(readTimeoutMilliseconds);
    expect(caller.signal.aborted).toBe(false);
  });

  // On prod a start of the function app took longer than the timeout of 30 seconds that the page had: the prices were
  // on their way when the page gave up (ADR 0024, Waits of a visitor). The page must outlast the wait that it announces
  it('gives a read more time than the first answer after idle time is expected to take', () => {
    expect(readTimeoutMilliseconds).toBeGreaterThan(firstAnswerMilliseconds);
  });

  it('fails with the HTTP status code of an answer other than HTTP 200', async () => {
    const api = createQueryApi(baseUrl, fakeFetch({ title: 'Bad Request' }, 400));

    const read = api.getBars('NDEX.TFM.2027-02', '1m', new AbortController().signal);

    await expect(read).rejects.toThrow(QueryApiError);
    await expect(read).rejects.toThrow('The Query API answered HTTP 400 to /instruments/NDEX.TFM.2027-02/bars');
  });
});
