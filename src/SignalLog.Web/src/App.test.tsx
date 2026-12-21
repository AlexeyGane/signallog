import { cleanup, fireEvent, render, screen } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { App } from './App';
import type { PriceBar } from './contracts/bars-v1';
import type { DemoApi } from './demoApi';
import { barsSample, demoSpentSample, latestPricesSample } from './fixture';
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

afterEach(cleanup);

/** A Query API that answers with the samples of the contract. */
function fakeApi() {
  return {
    getLatestPrices: vi.fn<QueryApi['getLatestPrices']>(() => Promise.resolve(latestPricesSample)),
    getBars: vi.fn<QueryApi['getBars']>(() => Promise.resolve(barsSample)),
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
    expect(notice.textContent).toContain('The prices are frozen.');
    expect(notice.textContent).toContain('No source has sent a price since 2026-12-17 09:15 UTC.');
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

  it('reads the prices and the open chart again on Refresh', async () => {
    const api = fakeApi();
    render(<App api={api} demoApi={fakeDemoApi()} />);
    fireEvent.click(await screen.findByRole('button', { name: 'NDEX.TFM.2027-02' }));
    await screen.findByText('Chart of 2 bars');

    fireEvent.click(screen.getByRole('button', { name: 'Refresh' }));

    expect(await screen.findByText('Chart of 2 bars')).toBeDefined();
    expect(api.getLatestPrices).toHaveBeenCalledTimes(2);
    expect(api.getBars).toHaveBeenCalledTimes(2);
  });

  it('shows the HTTP status code when the Query API fails', async () => {
    const api = fakeApi();
    api.getLatestPrices.mockRejectedValue(new QueryApiError('/prices/latest', 503));

    render(<App api={api} demoApi={fakeDemoApi()} />);

    expect((await screen.findByRole('alert')).textContent).toBe('The Query API answered HTTP 503 to /prices/latest.');
  });

  it('says so when the Query API cannot be reached', async () => {
    const api = fakeApi();
    api.getLatestPrices.mockRejectedValue(new TypeError('Failed to fetch'));

    render(<App api={api} demoApi={fakeDemoApi()} />);

    expect((await screen.findByRole('alert')).textContent).toBe('The Query API could not be reached.');
  });

  it('says so when no adapter has sent a tick', async () => {
    const api = fakeApi();
    api.getLatestPrices.mockResolvedValue({ prices: [] });

    render(<App api={api} demoApi={fakeDemoApi()} />);

    expect(await screen.findByText('No prices yet: no adapter has sent a tick.')).toBeDefined();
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

  it('starts the demo, then polls the prices every 10 seconds and sends a heartbeat every minute', async () => {
    vi.useFakeTimers({ shouldAdvanceTime: true });
    const api = fakeApi();
    const demoApi = runningDemoApi();
    render(<App api={api} demoApi={demoApi} />);

    fireEvent.click(await screen.findByRole('button', { name: 'Start live demo' }));
    expect(await screen.findByText('The live demo is running.')).toBeDefined();
    expect(api.getLatestPrices).toHaveBeenCalledOnce();

    await vi.advanceTimersByTimeAsync(10 * 1000);
    await vi.waitFor(() => {
      expect(api.getLatestPrices).toHaveBeenCalledTimes(2);
    });
    expect(demoApi.heartbeat).not.toHaveBeenCalled();

    await vi.advanceTimersByTimeAsync(50 * 1000);
    await vi.waitFor(() => {
      expect(demoApi.heartbeat).toHaveBeenCalledOnce();
    });
    expect(demoApi.start).toHaveBeenCalledOnce();
  });

  it('puts the polled price into the newest bar and reads the bars again only when a new bar starts', async () => {
    vi.useFakeTimers({ shouldAdvanceTime: true });
    const api = fakeApi();
    // The newest bar of the sample is the minute from 09:15, and the sample price of TTF is its close
    const pricesAt = (price: number, eventTimeUtc: string) => ({
      prices: latestPricesSample.prices.map((row) =>
        row.instrumentId === 'NDEX.TFM.2027-02' ? { ...row, price, eventTimeUtc } : row,
      ),
    });
    render(<App api={api} demoApi={runningDemoApi()} />);
    fireEvent.click(await screen.findByRole('button', { name: 'NDEX.TFM.2027-02' }));
    expect(await screen.findByText('Close of the chart 38.415')).toBeDefined();
    fireEvent.click(screen.getByRole('button', { name: 'Start live demo' }));
    expect(await screen.findByText('The live demo is running.')).toBeDefined();

    api.getLatestPrices.mockResolvedValue(pricesAt(38.5, '2026-12-17T09:15:40.000Z'));
    await vi.advanceTimersByTimeAsync(10 * 1000);
    expect(await screen.findByText('Close of the chart 38.5')).toBeDefined();
    expect(api.getBars).toHaveBeenCalledOnce();

    api.getLatestPrices.mockResolvedValue(pricesAt(38.6, '2026-12-17T09:16:10.000Z'));
    await vi.advanceTimersByTimeAsync(10 * 1000);
    await vi.waitFor(() => {
      expect(api.getBars).toHaveBeenCalledTimes(2);
    });
    expect(screen.getByText('Chart of 2 bars')).toBeDefined();
  });

  it('offers to resume after the idle time that the status gives, and goes on when the visitor is back', async () => {
    vi.useFakeTimers({ shouldAdvanceTime: true });
    const demoApi = runningDemoApi(60);
    render(<App api={fakeApi()} demoApi={demoApi} />);
    fireEvent.click(await screen.findByRole('button', { name: 'Start live demo' }));
    expect(await screen.findByText('The live demo is running.')).toBeDefined();

    await vi.advanceTimersByTimeAsync(90 * 1000);
    expect(await screen.findByRole('button', { name: 'Resume live demo' })).toBeDefined();
    const heartbeats = demoApi.heartbeat.mock.calls.length;

    await vi.advanceTimersByTimeAsync(60 * 1000);
    expect(demoApi.heartbeat).toHaveBeenCalledTimes(heartbeats);

    fireEvent.pointerMove(window);
    expect(await screen.findByText('The live demo is running.')).toBeDefined();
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
    await vi.advanceTimersByTimeAsync(2 * 60 * 1000);

    expect(api.getLatestPrices).toHaveBeenCalledOnce();
    expect(demoApi.heartbeat).not.toHaveBeenCalled();
  });
});
