import { cleanup, fireEvent, render, screen } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { App } from './App';
import type { PriceBar } from './contracts/bars-v1';
import { barsSample, latestPricesSample } from './fixture';
import { QueryApiError, type QueryApi } from './queryApi';

// Lightweight Charts draws on a canvas, which jsdom does not have; the chart has its own tests of its data (bars.ts)
vi.mock('./PriceChart', () => ({
  PriceChart: ({ bars }: { readonly bars: readonly PriceBar[] }) => <p>Chart of {bars.length} bars</p>,
}));

afterEach(cleanup);

/** A Query API that answers with the samples of the contract. */
function fakeApi() {
  return {
    getLatestPrices: vi.fn<QueryApi['getLatestPrices']>(() => Promise.resolve(latestPricesSample)),
    getBars: vi.fn<QueryApi['getBars']>(() => Promise.resolve(barsSample)),
  };
}

describe('App', () => {
  it('shows the latest prices when it opens', async () => {
    const api = fakeApi();

    render(<App api={api} />);

    expect(await screen.findByRole('button', { name: 'NDEX.TFM.2027-02' })).toBeDefined();
    expect(screen.getByRole('button', { name: 'IFEU.BRN.2027-03' })).toBeDefined();
    expect(api.getLatestPrices).toHaveBeenCalledOnce();
    expect(api.getBars).not.toHaveBeenCalled();
  });

  it('shows the bars of the instrument that is clicked, with a caption', async () => {
    const api = fakeApi();
    render(<App api={api} />);

    fireEvent.click(await screen.findByRole('button', { name: 'NDEX.TFM.2027-02' }));

    expect(await screen.findByText('Chart of 2 bars')).toBeDefined();
    expect(screen.getByText('Last 2 bars of 1 min with ticks, 2026-12-17 09:13 to 09:16 UTC')).toBeDefined();
    expect(api.getBars).toHaveBeenCalledExactlyOnceWith('NDEX.TFM.2027-02', '1m', expect.any(AbortSignal));
  });

  it('reads the bars again with the bar length that is chosen', async () => {
    const api = fakeApi();
    render(<App api={api} />);
    fireEvent.click(await screen.findByRole('button', { name: 'NDEX.TFM.2027-02' }));
    await screen.findByText('Chart of 2 bars');

    fireEvent.change(screen.getByLabelText('Bar length'), { target: { value: '5m' } });

    expect(await screen.findByText('Last 2 bars of 5 min with ticks, 2026-12-17 09:13 to 09:20 UTC')).toBeDefined();
    expect(api.getBars).toHaveBeenLastCalledWith('NDEX.TFM.2027-02', '5m', expect.any(AbortSignal));
  });

  it('reads the prices and the open chart again on Refresh', async () => {
    const api = fakeApi();
    render(<App api={api} />);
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

    render(<App api={api} />);

    expect((await screen.findByRole('alert')).textContent).toBe('The Query API answered HTTP 503 to /prices/latest.');
  });

  it('says so when the Query API cannot be reached', async () => {
    const api = fakeApi();
    api.getLatestPrices.mockRejectedValue(new TypeError('Failed to fetch'));

    render(<App api={api} />);

    expect((await screen.findByRole('alert')).textContent).toBe('The Query API could not be reached.');
  });

  it('says so when no adapter has sent a tick', async () => {
    const api = fakeApi();
    api.getLatestPrices.mockResolvedValue({ prices: [] });

    render(<App api={api} />);

    expect(await screen.findByText('No prices yet: no adapter has sent a tick.')).toBeDefined();
  });
});
