import { act, cleanup, fireEvent, render, screen } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { App } from './App';
import type { BarSeries } from './contracts/bar-series-v1';
import type { PriceBar } from './contracts/bars-v1';
import { DemoApiError, type DemoApi } from './demoApi';
import { firstReadAttempts, firstReadPauseMilliseconds } from './firstRead';
import { barSeriesSample, barsSample, demoSpentSample, latestPricesSample } from './fixture';
import type { ComparedLine } from './lines';
import {
  firstAnswerMilliseconds,
  firstPriceMilliseconds,
  heartbeatIntervalMilliseconds,
  lastReadDelayMilliseconds,
  pauseNoticeMilliseconds,
  pricePollMilliseconds,
  waitNoticeMilliseconds,
} from './liveDemo';
import { QueryApiError, type QueryApi } from './queryApi';

// Lightweight Charts draws on a canvas, which jsdom does not have; the chart has its own tests of its data (bars.ts)
vi.mock('./PriceChart', () => ({
  PriceChart: ({ bars }: { readonly bars: readonly PriceBar[] }) => (
    <>
      <p>Chart of {bars.length} bars</p>
      <p>Close of the chart {bars.at(-1)?.close}</p>
    </>
  ),
}));

vi.mock('./ComparisonChart', () => ({
  ComparisonChart: ({ lines }: { readonly lines: readonly ComparedLine[] }) =>
    lines.map(({ instrumentId, color, bars }) => (
      <p
        key={instrumentId}
      >{`Line ${instrumentId} ${color}: ${bars.length} bars to ${bars.at(-1)?.close ?? 'none'}`}</p>
    )),
}));

afterEach(() => {
  cleanup();
  vi.useRealTimers();
});

const ttf = 'NDEX.TFM.2027-02';
const brent = 'IFEU.BRN.2027-03';

/** The sample answer with the series of these instruments only. */
function seriesOf(instrumentIds: readonly string[]) {
  const series = barSeriesSample.series.filter(({ instrumentId }) => instrumentIds.includes(instrumentId));
  return { ...barSeriesSample, series: series as [BarSeries, ...BarSeries[]] };
}

/** Ticks or unticks the instrument in the table. */
async function toggle(instrumentId: string) {
  fireEvent.click(await screen.findByRole('checkbox', { name: `Compare ${instrumentId}` }));
}

/** A Query API that answers with the samples of the contract. */
function fakeApi() {
  return {
    getLatestPrices: vi.fn<QueryApi['getLatestPrices']>(() => Promise.resolve(latestPricesSample)),
    getBars: vi.fn<QueryApi['getBars']>(() => Promise.resolve(barsSample)),
    getBarSeries: vi.fn<QueryApi['getBarSeries']>((instrumentIds) => Promise.resolve(seriesOf(instrumentIds))),
  };
}

/** A live demo API whose quota is spent for today, so the page never polls. */
function fakeDemoApi(): DemoApi {
  const answer = { status: demoSpentSample, refused: false };
  return {
    getStatus: vi.fn<DemoApi['getStatus']>(() => Promise.resolve(answer)),
    start: vi.fn<DemoApi['start']>(() => Promise.resolve({ ...answer, refused: true })),
    heartbeat: vi.fn<DemoApi['heartbeat']>(() => Promise.resolve({ ...answer, refused: true })),
  };
}

describe('App', () => {
  it('shows the latest prices when it opens', async () => {
    const api = fakeApi();

    render(<App api={api} demoApi={fakeDemoApi()} />);

    expect(await screen.findByRole('button', { name: 'NDEX.TFM.2027-02' })).toBeDefined();
    expect(screen.getByRole('button', { name: 'IFEU.BRN.2027-03' })).toBeDefined();
    expect(api.getLatestPrices).toHaveBeenCalledOnce();
    expect(api.getBars).not.toHaveBeenCalled();
  });

  it('says that the prices are frozen when the newest one is old', async () => {
    render(<App api={fakeApi()} demoApi={fakeDemoApi()} />);

    const notice = await screen.findByRole('note');
    expect(notice.textContent).toContain('The prices are not moving now.');
    expect(notice.textContent).toContain('The last one arrived on 2026-12-17 at 09:15 UTC.');
  });

  it('shows no notice while the prices are fresh', async () => {
    const api = fakeApi();
    const now = new Date().toISOString();
    api.getLatestPrices.mockResolvedValue({
      prices: latestPricesSample.prices.map((price) => ({ ...price, eventTimeUtc: now })),
    });

    render(<App api={api} demoApi={fakeDemoApi()} />);

    expect(await screen.findByRole('button', { name: 'NDEX.TFM.2027-02' })).toBeDefined();
    expect(screen.queryByRole('note')).toBeNull();
  });

  it('links the documentation and the source code', () => {
    render(<App api={fakeApi()} demoApi={fakeDemoApi()} />);

    expect(screen.getByRole('link', { name: 'documentation' }).getAttribute('href')).toBe(
      'https://alexeygane.github.io/signallog/',
    );
    expect(screen.getByRole('link', { name: 'source code on GitHub' }).getAttribute('href')).toBe(
      'https://github.com/AlexeyGane/signallog',
    );
  });

  it('shows the bars of the instrument that is clicked, with a caption', async () => {
    const api = fakeApi();
    render(<App api={api} demoApi={fakeDemoApi()} />);

    fireEvent.click(await screen.findByRole('button', { name: 'NDEX.TFM.2027-02' }));

    expect(await screen.findByText('Chart of 2 bars')).toBeDefined();
    expect(screen.getByText('Last 2 bars of 1 min with ticks, 2026-12-17 09:13 to 09:16 UTC')).toBeDefined();
    expect(api.getBars).toHaveBeenCalledExactlyOnceWith('NDEX.TFM.2027-02', '1m', expect.any(AbortSignal));
  });

  it('reads the bars again with the bar length that is chosen', async () => {
    const api = fakeApi();
    render(<App api={api} demoApi={fakeDemoApi()} />);
    fireEvent.click(await screen.findByRole('button', { name: 'NDEX.TFM.2027-02' }));
    await screen.findByText('Chart of 2 bars');

    fireEvent.change(screen.getByLabelText('Bar length'), { target: { value: '5m' } });

    expect(await screen.findByText('Last 2 bars of 5 min with ticks, 2026-12-17 09:13 to 09:20 UTC')).toBeDefined();
    expect(api.getBars).toHaveBeenLastCalledWith('NDEX.TFM.2027-02', '5m', expect.any(AbortSignal));
  });

  it('has no Refresh button', async () => {
    render(<App api={fakeApi()} demoApi={fakeDemoApi()} />);

    expect(await screen.findByRole('button', { name: 'NDEX.TFM.2027-02' })).toBeDefined();
    expect(screen.queryByRole('button', { name: 'Refresh' })).toBeNull();
    expect(screen.queryByRole('button', { name: 'Try again' })).toBeNull();
  });

  it('reads the prices again on Try again after a failed read', async () => {
    const api = fakeApi();
    api.getLatestPrices.mockRejectedValueOnce(new QueryApiError('/prices/latest', 404));
    render(<App api={api} demoApi={fakeDemoApi()} />);

    fireEvent.click(await screen.findByRole('button', { name: 'Try again' }));

    expect(await screen.findByRole('button', { name: 'NDEX.TFM.2027-02' })).toBeDefined();
    expect(screen.queryByRole('alert')).toBeNull();
    expect(api.getLatestPrices).toHaveBeenCalledTimes(2);
  });

  it('reads the bars again on Try again after a failed read', async () => {
    const api = fakeApi();
    api.getBars.mockRejectedValueOnce(new TypeError('Failed to fetch'));
    render(<App api={api} demoApi={fakeDemoApi()} />);
    fireEvent.click(await screen.findByRole('button', { name: 'NDEX.TFM.2027-02' }));

    fireEvent.click(await screen.findByRole('button', { name: 'Try again' }));

    expect(await screen.findByText('Chart of 2 bars')).toBeDefined();
    expect(screen.queryByRole('alert')).toBeNull();
    expect(api.getBars).toHaveBeenCalledTimes(2);
  });

  it('shows the HTTP status code when the Query API fails', async () => {
    const api = fakeApi();
    api.getLatestPrices.mockRejectedValue(new QueryApiError('/prices/latest', 404));

    render(<App api={api} demoApi={fakeDemoApi()} />);

    expect((await screen.findByRole('alert')).textContent).toBe('The Query API answered HTTP 404 to /prices/latest.');
  });

  it('says so when the Query API cannot be reached, after it has read again by itself', async () => {
    vi.useFakeTimers({ shouldAdvanceTime: true });
    const api = fakeApi();
    api.getLatestPrices.mockRejectedValue(new TypeError('Failed to fetch'));

    render(<App api={api} demoApi={fakeDemoApi()} />);
    await vi.advanceTimersByTimeAsync(2 * firstReadPauseMilliseconds * firstReadAttempts);

    expect((await screen.findByRole('alert')).textContent).toBe('The Query API could not be reached.');
    expect(api.getLatestPrices).toHaveBeenCalledTimes(firstReadAttempts);
  });

  it('says so when no adapter has sent a tick', async () => {
    const api = fakeApi();
    api.getLatestPrices.mockResolvedValue({ prices: [] });

    render(<App api={api} demoApi={fakeDemoApi()} />);

    expect(await screen.findByText('No prices yet: no adapter has sent a tick.')).toBeDefined();
  });
});

describe('App with a comparison', () => {
  it('draws candles for one ticked instrument and lines for two, and reads only the bars that are missing', async () => {
    const api = fakeApi();
    render(<App api={api} demoApi={fakeDemoApi()} />);

    await toggle(ttf);
    expect(await screen.findByText('Chart of 2 bars')).toBeDefined();

    await toggle(brent);
    expect(await screen.findByText(`Line ${brent} #f47230: 2 bars to 64.37`)).toBeDefined();
    expect(screen.getByText(`Line ${ttf} #257de0: 2 bars to 38.415`)).toBeDefined();
    expect(screen.queryByText('Chart of 2 bars')).toBeNull();
    expect(api.getBarSeries).toHaveBeenCalledExactlyOnceWith([brent], '1m', null, expect.any(AbortSignal));
  });

  it('goes back to candles when one instrument is left, and to no chart when none is', async () => {
    const api = fakeApi();
    render(<App api={api} demoApi={fakeDemoApi()} />);
    await toggle(ttf);
    await toggle(brent);
    await screen.findByText(`Line ${brent} #f47230: 2 bars to 64.37`);

    await toggle(ttf);
    expect(await screen.findByRole('region', { name: `Bars of ${brent}` })).toBeDefined();
    expect(screen.getByText('Chart of 2 bars')).toBeDefined();

    await toggle(brent);
    expect(screen.queryByRole('region', { name: `Bars of ${brent}` })).toBeNull();
  });

  it('opens the candles of an instrument that is clicked during a comparison', async () => {
    render(<App api={fakeApi()} demoApi={fakeDemoApi()} />);
    await toggle(ttf);
    await toggle(brent);

    fireEvent.click(screen.getByRole('button', { name: ttf }));

    expect(await screen.findByRole('region', { name: `Bars of ${ttf}` })).toBeDefined();
    expect(screen.queryByRole('region', { name: 'Comparison of instruments' })).toBeNull();
  });

  it('reads all lines again with the bar length that is chosen', async () => {
    const api = fakeApi();
    render(<App api={api} demoApi={fakeDemoApi()} />);
    await toggle(ttf);
    await toggle(brent);

    fireEvent.change(screen.getByLabelText('Bar length'), { target: { value: '5m' } });

    expect(await screen.findByText(`Line ${ttf} #257de0: 2 bars to 38.415`)).toBeDefined();
    expect(api.getBarSeries).toHaveBeenLastCalledWith([ttf, brent], '5m', null, expect.any(AbortSignal));
  });

  it('reads the bars again on Try again after a failed read', async () => {
    const api = fakeApi();
    api.getBarSeries.mockRejectedValueOnce(new QueryApiError('/bars', 404));
    render(<App api={api} demoApi={fakeDemoApi()} />);
    await toggle(ttf);
    await toggle(brent);

    fireEvent.click(await screen.findByRole('button', { name: 'Try again' }));

    expect(await screen.findByText(`Line ${brent} #f47230: 2 bars to 64.37`)).toBeDefined();
    expect(screen.queryByRole('alert')).toBeNull();
    expect(api.getBarSeries).toHaveBeenCalledTimes(2);
  });
});

describe('App with the live demo', () => {
  // jsdom renders no page, so its document is not visible; the demo sends heartbeats only from a visible tab
  beforeEach(() => {
    vi.spyOn(document, 'visibilityState', 'get').mockReturnValue('visible');
  });

  afterEach(() => {
    vi.useRealTimers();
    vi.restoreAllMocks();
  });

  /** A live demo API that runs the demo once it is started, with the idle time of its status. */
  function runningDemoApi(idleAfterSeconds = 300) {
    const stopped = { ...demoSpentSample, secondsLeftToday: 1800, availableAgainUtc: null, idleAfterSeconds };
    const running = () => ({
      status: { ...stopped, running: true, endsUtc: new Date(Date.now() + 3 * 60 * 1000).toISOString() },
      refused: false,
    });
    return {
      getStatus: vi.fn<DemoApi['getStatus']>(() => Promise.resolve({ status: stopped, refused: false })),
      start: vi.fn<DemoApi['start']>(() => Promise.resolve(running())),
      heartbeat: vi.fn<DemoApi['heartbeat']>(() => Promise.resolve(running())),
    };
  }

  /** Starts the demo on the page and waits until it runs; the sample prices are not new, so the page still waits. */
  async function startDemo() {
    fireEvent.click(await screen.findByRole('button', { name: 'Start live demo' }));
    await act(async () => {
      await vi.advanceTimersByTimeAsync(0);
    });
    expect(screen.getByText('Waking up the live demo.')).toBeDefined();
  }

  /** The texts of the event log, the oldest first, without their times. */
  const logTexts = () =>
    screen
      .getAllByRole('listitem')
      .map((item) => item.textContent.slice('00:00:00'.length))
      .reverse();

  /** The sample prices with another price of TTF. */
  const pricesAt = (price: number, eventTimeUtc: string) => ({
    prices: latestPricesSample.prices.map((row) =>
      row.instrumentId === 'NDEX.TFM.2027-02' ? { ...row, price, eventTimeUtc } : row,
    ),
  });

  it('reads the prices at once and at every interval of the poll while the demo runs, with heartbeats', async () => {
    vi.useFakeTimers({ shouldAdvanceTime: true });
    const api = fakeApi();
    const demoApi = runningDemoApi();
    render(<App api={api} demoApi={demoApi} />);
    await screen.findByRole('button', { name: 'NDEX.TFM.2027-02' });

    await startDemo();
    expect(api.getLatestPrices).toHaveBeenCalledTimes(2);

    await vi.advanceTimersByTimeAsync(pricePollMilliseconds);
    expect(api.getLatestPrices).toHaveBeenCalledTimes(3);
    expect(demoApi.heartbeat).not.toHaveBeenCalled();

    await vi.advanceTimersByTimeAsync(heartbeatIntervalMilliseconds - pricePollMilliseconds);
    await vi.waitFor(() => {
      expect(demoApi.heartbeat).toHaveBeenCalledOnce();
    });
    expect(demoApi.start).toHaveBeenCalledOnce();
  });

  it('waits for a slow answer instead of starting another read', async () => {
    vi.useFakeTimers({ shouldAdvanceTime: true });
    const api = fakeApi();
    render(<App api={api} demoApi={runningDemoApi()} />);
    await screen.findByRole('button', { name: 'NDEX.TFM.2027-02' });
    let answer: (value: typeof latestPricesSample) => void = () => undefined;
    api.getLatestPrices.mockImplementationOnce(
      () =>
        new Promise((resolve) => {
          answer = resolve;
        }),
    );
    await startDemo();

    await vi.advanceTimersByTimeAsync(6 * pricePollMilliseconds);
    expect(api.getLatestPrices).toHaveBeenCalledTimes(2);

    answer(latestPricesSample);
    await vi.advanceTimersByTimeAsync(pricePollMilliseconds);
    expect(api.getLatestPrices).toHaveBeenCalledTimes(3);
  });

  it('moves the newest bar with the price, and reads the bars again only when a new bar starts', async () => {
    vi.useFakeTimers({ shouldAdvanceTime: true });
    const api = fakeApi();
    render(<App api={api} demoApi={runningDemoApi()} />);
    // The newest bar of the sample is the minute from 09:15, and the sample price of TTF is its close
    fireEvent.click(await screen.findByRole('button', { name: 'NDEX.TFM.2027-02' }));
    expect(await screen.findByText('Close of the chart 38.415')).toBeDefined();
    await startDemo();

    api.getLatestPrices.mockResolvedValue(pricesAt(38.5, '2026-12-17T09:15:40.000Z'));
    await vi.advanceTimersByTimeAsync(pricePollMilliseconds);
    expect(await screen.findByText('Close of the chart 38.5')).toBeDefined();
    expect(api.getBars).toHaveBeenCalledOnce();

    api.getLatestPrices.mockResolvedValue(pricesAt(38.6, '2026-12-17T09:16:10.000Z'));
    await vi.advanceTimersByTimeAsync(pricePollMilliseconds);
    expect(await screen.findByText('Chart of 3 bars')).toBeDefined();
    expect(screen.getByText('Close of the chart 38.6')).toBeDefined();
    expect(api.getBars).toHaveBeenCalledTimes(2);
  });

  it('moves the lines with the prices, and reads what is new once for all of them when a new bar starts', async () => {
    vi.useFakeTimers({ shouldAdvanceTime: true });
    const api = fakeApi();
    render(<App api={api} demoApi={runningDemoApi()} />);
    await toggle(ttf);
    await toggle(brent);
    await screen.findByText(`Line ${brent} #f47230: 2 bars to 64.37`);
    await startDemo();
    const reads = api.getBarSeries.mock.calls.length;

    api.getLatestPrices.mockResolvedValue(pricesAt(38.5, '2026-12-17T09:15:40.000Z'));
    await vi.advanceTimersByTimeAsync(pricePollMilliseconds);
    expect(await screen.findByText(`Line ${ttf} #257de0: 2 bars to 38.5`)).toBeDefined();
    expect(api.getBarSeries).toHaveBeenCalledTimes(reads);

    api.getLatestPrices.mockResolvedValue(pricesAt(38.6, '2026-12-17T09:16:10.000Z'));
    await vi.advanceTimersByTimeAsync(pricePollMilliseconds);
    expect(await screen.findByText(`Line ${ttf} #257de0: 3 bars to 38.6`)).toBeDefined();
    expect(api.getBarSeries).toHaveBeenCalledTimes(reads + 1);
    // One bar before the newest one read, 09:15
    const since = Date.parse('2026-12-17T09:14:00.000Z');
    expect(api.getBarSeries).toHaveBeenLastCalledWith([ttf, brent], '1m', since, expect.any(AbortSignal));

    // More polls with the same price
    await vi.advanceTimersByTimeAsync(10 * pricePollMilliseconds);
    expect(api.getBarSeries).toHaveBeenCalledTimes(reads + 1);
    expect(api.getBars).toHaveBeenCalledOnce();
  });

  it('keeps the table and the chart when a read fails, and reads again by itself', async () => {
    vi.useFakeTimers({ shouldAdvanceTime: true });
    const api = fakeApi();
    render(<App api={api} demoApi={runningDemoApi()} />);
    fireEvent.click(await screen.findByRole('button', { name: 'NDEX.TFM.2027-02' }));
    await screen.findByText('Chart of 2 bars');
    await startDemo();

    api.getLatestPrices.mockRejectedValueOnce(new QueryApiError('/prices/latest', 503));
    await vi.advanceTimersByTimeAsync(pricePollMilliseconds);
    expect((await screen.findByRole('alert')).textContent).toBe('The Query API answered HTTP 503 to /prices/latest.');
    expect(screen.getByRole('button', { name: 'NDEX.TFM.2027-02' })).toBeDefined();
    expect(screen.getByText('Chart of 2 bars')).toBeDefined();
    expect(screen.queryByRole('button', { name: 'Try again' })).toBeNull();
    expect(api.getBars).toHaveBeenCalledOnce();

    await vi.advanceTimersByTimeAsync(pricePollMilliseconds);
    expect(screen.queryByRole('alert')).toBeNull();

    // A failed read of the bars at the start of a new bar: the chart stays, and the next poll makes the read again
    api.getLatestPrices.mockResolvedValue(pricesAt(38.6, '2026-12-17T09:16:10.000Z'));
    api.getBars.mockRejectedValueOnce(new TypeError('Failed to fetch'));
    await vi.advanceTimersByTimeAsync(pricePollMilliseconds);
    expect((await screen.findByRole('alert')).textContent).toBe('The Query API could not be reached.');
    expect(screen.getByText('Chart of 3 bars')).toBeDefined();

    await vi.advanceTimersByTimeAsync(pricePollMilliseconds);
    await vi.waitFor(() => {
      expect(screen.queryByRole('alert')).toBeNull();
    });
    expect(api.getBars).toHaveBeenCalledTimes(3);
  });

  it('does not cancel a slow retry of the bars with the next poll', async () => {
    vi.useFakeTimers({ shouldAdvanceTime: true });
    const api = fakeApi();
    api.getBars.mockRejectedValueOnce(new TypeError('Failed to fetch'));
    render(<App api={api} demoApi={runningDemoApi()} />);
    fireEvent.click(await screen.findByRole('button', { name: 'NDEX.TFM.2027-02' }));
    await screen.findByRole('alert');
    // The retry takes longer than several polls
    const retryMilliseconds = 3 * pricePollMilliseconds;
    api.getBars.mockImplementation(
      () =>
        new Promise((resolve) => {
          setTimeout(() => {
            resolve(barsSample);
          }, retryMilliseconds);
        }),
    );

    await startDemo();
    await vi.advanceTimersByTimeAsync(retryMilliseconds + pricePollMilliseconds);

    expect(await screen.findByText('Chart of 2 bars')).toBeDefined();
    expect(screen.queryByRole('alert')).toBeNull();
    expect(api.getBars).toHaveBeenCalledTimes(2);
  });

  it('reads the prices once more after the demo has stopped, and then no more', async () => {
    vi.useFakeTimers({ shouldAdvanceTime: true });
    const api = fakeApi();
    const demoApi = runningDemoApi();
    // The server refuses the heartbeat: the demo has stopped
    demoApi.heartbeat.mockResolvedValue({ status: demoSpentSample, refused: true });
    render(<App api={api} demoApi={demoApi} />);
    await startDemo();
    await vi.advanceTimersByTimeAsync(heartbeatIntervalMilliseconds);
    await vi.waitFor(() => {
      expect(logTexts().at(-1)).toBe('The live demo stopped before a new price arrived.');
    });
    const reads = api.getLatestPrices.mock.calls.length;

    await vi.advanceTimersByTimeAsync(lastReadDelayMilliseconds - 1000);
    expect(api.getLatestPrices).toHaveBeenCalledTimes(reads);

    await vi.advanceTimersByTimeAsync(2 * lastReadDelayMilliseconds);
    expect(api.getLatestPrices).toHaveBeenCalledTimes(reads + 1);
  });

  it('does not read while the tab is hidden, and reads at once when it is visible again', async () => {
    vi.useFakeTimers({ shouldAdvanceTime: true });
    const api = fakeApi();
    render(<App api={api} demoApi={runningDemoApi()} />);
    await startDemo();
    const visibility = vi.spyOn(document, 'visibilityState', 'get').mockReturnValue('hidden');
    fireEvent(document, new Event('visibilitychange'));
    const reads = api.getLatestPrices.mock.calls.length;

    await vi.advanceTimersByTimeAsync(10 * pricePollMilliseconds);
    expect(api.getLatestPrices).toHaveBeenCalledTimes(reads);

    visibility.mockReturnValue('visible');
    fireEvent(document, new Event('visibilitychange'));
    expect(api.getLatestPrices).toHaveBeenCalledTimes(reads + 1);
  });

  // The built-in browser of a desktop app has shown a page without a visibilitychange event (AB#97)
  it('reads and sends heartbeats when the tab became visible without an event', async () => {
    vi.useFakeTimers({ shouldAdvanceTime: true });
    const visibility = vi.spyOn(document, 'visibilityState', 'get').mockReturnValue('hidden');
    const api = fakeApi();
    const demoApi = runningDemoApi();
    render(<App api={api} demoApi={demoApi} />);
    await startDemo();
    const reads = api.getLatestPrices.mock.calls.length;

    visibility.mockReturnValue('visible');
    await vi.advanceTimersByTimeAsync(pricePollMilliseconds);
    await vi.waitFor(() => {
      expect(api.getLatestPrices).toHaveBeenCalledTimes(reads + 1);
    });

    await vi.advanceTimersByTimeAsync(heartbeatIntervalMilliseconds + pricePollMilliseconds);
    await vi.waitFor(() => {
      expect(demoApi.heartbeat).toHaveBeenCalled();
    });
  });

  it('stops reading and sending heartbeats when the tab was hidden without an event', async () => {
    vi.useFakeTimers({ shouldAdvanceTime: true });
    const api = fakeApi();
    const demoApi = runningDemoApi();
    render(<App api={api} demoApi={demoApi} />);
    await startDemo();

    vi.spyOn(document, 'visibilityState', 'get').mockReturnValue('hidden');
    await vi.advanceTimersByTimeAsync(pricePollMilliseconds);
    const reads = api.getLatestPrices.mock.calls.length;

    await vi.advanceTimersByTimeAsync(heartbeatIntervalMilliseconds + pricePollMilliseconds);
    expect(api.getLatestPrices).toHaveBeenCalledTimes(reads);
    expect(demoApi.heartbeat).not.toHaveBeenCalled();
  });

  it('offers to resume after the idle time that the status gives, and goes on when the visitor is back', async () => {
    vi.useFakeTimers({ shouldAdvanceTime: true });
    const idleAfterSeconds = 60;
    const demoApi = runningDemoApi(idleAfterSeconds);
    render(<App api={fakeApi()} demoApi={demoApi} />);
    await startDemo();

    await vi.advanceTimersByTimeAsync(1.5 * idleAfterSeconds * 1000);
    expect(await screen.findByRole('button', { name: 'Resume live demo' })).toBeDefined();
    const heartbeats = demoApi.heartbeat.mock.calls.length;

    await vi.advanceTimersByTimeAsync(heartbeatIntervalMilliseconds);
    expect(demoApi.heartbeat).toHaveBeenCalledTimes(heartbeats);

    fireEvent.pointerMove(window);
    await vi.waitFor(() => {
      expect(screen.queryByRole('button', { name: 'Resume live demo' })).toBeNull();
    });
    await vi.waitFor(() => {
      expect(demoApi.heartbeat).toHaveBeenCalledTimes(heartbeats + 1);
    });
  });

  it('neither polls nor sends heartbeats while the demo does not run', async () => {
    vi.useFakeTimers({ shouldAdvanceTime: true });
    const api = fakeApi();
    const demoApi = runningDemoApi();
    render(<App api={api} demoApi={demoApi} />);

    expect(await screen.findByRole('button', { name: 'Start live demo' })).toBeDefined();
    await vi.advanceTimersByTimeAsync(2 * heartbeatIntervalMilliseconds);

    expect(api.getLatestPrices).toHaveBeenCalledOnce();
    expect(demoApi.heartbeat).not.toHaveBeenCalled();
  });

  /** Lets the page run for a while, with its clock and its reads. */
  const pass = (milliseconds: number) =>
    act(async () => {
      await vi.advanceTimersByTimeAsync(milliseconds);
    });

  it('waits for the first new price with a countdown, and says that the demo runs when it arrives', async () => {
    vi.useFakeTimers({ shouldAdvanceTime: true });
    const api = fakeApi();
    render(<App api={api} demoApi={runningDemoApi()} />);
    await startDemo();
    const firstSeconds = firstPriceMilliseconds / 1000;
    expect(screen.getByText(`First new price in about ${firstSeconds} s.`)).toBeDefined();

    await pass(2 * pricePollMilliseconds);
    expect(screen.queryByText('The live demo is running.')).toBeNull();

    api.getLatestPrices.mockResolvedValue(pricesAt(38.5, '2026-12-17T09:15:40.000Z'));
    await pass(pricePollMilliseconds);
    expect(screen.getByText('The live demo is running.')).toBeDefined();
    expect(logTexts()).toEqual([
      'You started the live demo.',
      expect.stringMatching(/^The first new price arrived after \d seconds\.$/),
    ]);

    // The arrow and the change count from the first new price
    api.getLatestPrices.mockResolvedValue(pricesAt(38.885, '2026-12-17T09:15:42.000Z'));
    await pass(pricePollMilliseconds);
    expect(screen.getByText('+1.00%')).toBeDefined();
    expect(screen.getByRole('img', { name: 'up' })).toBeDefined();
  });

  it('keeps the spinner without a number when the first price comes later than the estimate', async () => {
    vi.useFakeTimers({ shouldAdvanceTime: true });
    render(<App api={fakeApi()} demoApi={runningDemoApi()} />);
    await startDemo();

    await pass(firstPriceMilliseconds + 1000);

    expect(screen.getByText(/^This takes longer than usual\./)).toBeDefined();
    expect(screen.queryByText(/in about/)).toBeNull();
    expect(logTexts()).toEqual([
      'You started the live demo.',
      'The first price takes longer than usual. The page is still waiting.',
    ]);
  });

  it('makes no request for the countdown and the event log, also when a read is slow', async () => {
    vi.useFakeTimers({ shouldAdvanceTime: true });
    const api = fakeApi();
    const demoApi = runningDemoApi();
    render(<App api={api} demoApi={demoApi} />);
    await startDemo();
    const reads = api.getLatestPrices.mock.calls.length;
    // The slowest read measured on prod took 11 seconds
    const slowMilliseconds = 11 * 1000;
    api.getLatestPrices.mockImplementationOnce(
      () =>
        new Promise((resolve) => {
          setTimeout(() => {
            resolve(latestPricesSample);
          }, slowMilliseconds);
        }),
    );

    await pass(pricePollMilliseconds + pauseNoticeMilliseconds + 1000);
    expect(logTexts().at(-1)).toBe('The prices are slow to load. The page is still waiting.');
    expect(screen.getByText(/^First new price in about \d+ s\.$/)).toBeDefined();
    expect(api.getLatestPrices).toHaveBeenCalledTimes(reads + 1);

    await pass(slowMilliseconds - pauseNoticeMilliseconds);
    expect(logTexts().at(-1)).toBe('The prices loaded after 11 seconds.');
    expect(demoApi.getStatus).toHaveBeenCalledOnce();
    expect(demoApi.start).toHaveBeenCalledOnce();
    expect(demoApi.heartbeat).not.toHaveBeenCalled();
  });

  it('does not cancel a slow read of the bars when a new minute starts', async () => {
    vi.useFakeTimers({ shouldAdvanceTime: true });
    const api = fakeApi();
    render(<App api={api} demoApi={runningDemoApi()} />);
    await startDemo();
    let answer: (value: typeof barsSample) => void = () => undefined;
    api.getBars.mockImplementationOnce(
      () =>
        new Promise((resolve) => {
          answer = resolve;
        }),
    );
    fireEvent.click(screen.getByRole('button', { name: ttf }));
    const signal = api.getBars.mock.calls[0]?.[2];

    api.getLatestPrices.mockResolvedValue(pricesAt(38.6, '2026-12-17T09:16:10.000Z'));
    await pass(2 * pricePollMilliseconds);
    expect(api.getBars).toHaveBeenCalledOnce();
    expect(signal?.aborted).toBe(false);

    answer(barsSample);
    await pass(0);
    expect(screen.getByText('Chart of 3 bars')).toBeDefined();
    expect(api.getBars).toHaveBeenCalledTimes(2);
  });
});

describe('App when it opens', () => {
  afterEach(() => {
    vi.useRealTimers();
  });

  /** Opens the page with prices that arrive after a time, and lets it run for another one. */
  async function openFor(answerMilliseconds: number, milliseconds: number) {
    vi.useFakeTimers();
    const api = fakeApi();
    api.getLatestPrices.mockImplementation(
      () =>
        new Promise((resolve) => {
          setTimeout(() => {
            resolve(latestPricesSample);
          }, answerMilliseconds);
        }),
    );
    render(<App api={api} demoApi={fakeDemoApi()} />);
    await act(async () => {
      await vi.advanceTimersByTimeAsync(milliseconds);
    });
  }

  it('shows no wait for a fast answer', async () => {
    await openFor(waitNoticeMilliseconds / 2, waitNoticeMilliseconds / 4);
    expect(screen.queryByText('Waking up the service.')).toBeNull();

    await act(async () => {
      await vi.advanceTimersByTimeAsync(2 * waitNoticeMilliseconds);
    });
    expect(screen.queryByText('Waking up the service.')).toBeNull();
    expect(screen.getByRole('button', { name: ttf })).toBeDefined();
  });

  it('counts down to a slow answer', async () => {
    await openFor(firstAnswerMilliseconds / 2, 2 * waitNoticeMilliseconds);

    const secondsLeft = (firstAnswerMilliseconds - 2 * waitNoticeMilliseconds) / 1000;
    expect(screen.getByRole('status').textContent).toBe('Waking up the service.');
    expect(screen.getByText(`Answer in about ${secondsLeft} s.`)).toBeDefined();
  });

  it('says that it takes longer when the estimate runs out', async () => {
    await openFor(2 * firstAnswerMilliseconds, firstAnswerMilliseconds + 1000);

    expect(screen.getByRole('status').textContent).toMatch(/^This takes longer than usual\./);
    expect(screen.queryByText(/in about/)).toBeNull();
  });

  it('reads again by itself when the gateway gives up during the start of the API', async () => {
    vi.useFakeTimers({ shouldAdvanceTime: true });
    const api = fakeApi();
    api.getLatestPrices.mockRejectedValueOnce(new QueryApiError('/prices/latest', 504));
    const getStatus = vi
      .fn<DemoApi['getStatus']>()
      .mockRejectedValueOnce(new DemoApiError('/status', 504))
      .mockResolvedValue({ status: demoSpentSample, refused: false });

    render(<App api={api} demoApi={{ ...fakeDemoApi(), getStatus }} />);

    expect(await screen.findByText('The prices have not loaded yet. The page asks again by itself.')).toBeDefined();
    expect(screen.queryByRole('alert')).toBeNull();
    await vi.advanceTimersByTimeAsync(2 * firstReadPauseMilliseconds);
    expect(await screen.findByRole('button', { name: ttf })).toBeDefined();
    expect(screen.getByText(/^The prices loaded after \d seconds?\.$/)).toBeDefined();
    expect(getStatus).toHaveBeenCalledTimes(2);
  });

  it('hides an expired contract until the visitor asks for it', async () => {
    const api = fakeApi();
    const [brentPrice, ttfPrice] = latestPricesSample.prices;
    if (!brentPrice || !ttfPrice) throw new Error('The sample must hold two prices.');
    const expired = { ...ttfPrice, instrumentId: 'NDEX.TFM.2027-01', eventTimeUtc: '2026-12-10T09:15:00.000Z' };
    api.getLatestPrices.mockResolvedValue({ prices: [brentPrice, expired, ttfPrice] });
    render(<App api={api} demoApi={fakeDemoApi()} />);

    const button = await screen.findByRole('button', { name: 'Show expired' });
    expect(screen.queryByRole('button', { name: 'NDEX.TFM.2027-01' })).toBeNull();

    fireEvent.click(button);
    expect(screen.getByRole('button', { name: 'NDEX.TFM.2027-01' })).toBeDefined();
    fireEvent.click(screen.getByRole('button', { name: 'Hide expired' }));
    expect(screen.queryByRole('button', { name: 'NDEX.TFM.2027-01' })).toBeNull();
  });
});
