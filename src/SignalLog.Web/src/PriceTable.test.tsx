import { cleanup, fireEvent, render, screen } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { latestPricesSample } from './fixture';
import { PriceTable } from './PriceTable';
import { toLatestRows } from './prices';

afterEach(cleanup);

const rows = toLatestRows(latestPricesSample.prices);
const [brent] = latestPricesSample.prices;
if (!brent) throw new Error('The sample of the latest prices must hold Brent.');

describe('PriceTable', () => {
  it('shows each price with its source badge and age', () => {
    const live = { ...brent, sourceKind: 'LIVE' as const };
    const now = new Date(Date.parse(brent.eventTimeUtc) + 90_000);

    render(<PriceTable rows={toLatestRows([live])} now={now} selectedInstrumentId={null} onSelect={vi.fn()} />);

    expect(screen.getByText('LIVE')).toBeDefined();
    expect(screen.getByText('64.37 USD/bbl')).toBeDefined();
    expect(screen.getByText('1 min')).toBeDefined();
  });

  it('selects the instrument of a row that is clicked', () => {
    const onSelect = vi.fn();
    render(<PriceTable rows={rows} now={new Date()} selectedInstrumentId={null} onSelect={onSelect} />);

    fireEvent.click(screen.getByRole('button', { name: 'NDEX.TFM.2027-02' }));

    expect(onSelect).toHaveBeenCalledExactlyOnceWith('NDEX.TFM.2027-02');
  });

  it('marks the instrument whose chart is open', () => {
    render(<PriceTable rows={rows} now={new Date()} selectedInstrumentId="NDEX.TFM.2027-02" onSelect={vi.fn()} />);

    expect(screen.getByRole('button', { name: 'NDEX.TFM.2027-02' }).getAttribute('aria-pressed')).toBe('true');
    expect(screen.getByRole('button', { name: 'IFEU.BRN.2027-03' }).getAttribute('aria-pressed')).toBe('false');
  });
});
