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

    render(
      <PriceTable
        rows={toLatestRows([live])}
        now={now}
        chartInstrumentIds={[]}
        onSelect={vi.fn()}
        onToggle={vi.fn()}
      />,
    );

    expect(screen.getByText('LIVE')).toBeDefined();
    expect(screen.getByText('64.37 USD/bbl')).toBeDefined();
    expect(screen.getByText('1 min')).toBeDefined();
  });

  it('selects the instrument of a row that is clicked', () => {
    const onSelect = vi.fn();
    render(<PriceTable rows={rows} now={new Date()} chartInstrumentIds={[]} onSelect={onSelect} onToggle={vi.fn()} />);

    fireEvent.click(screen.getByRole('button', { name: 'NDEX.TFM.2027-02' }));

    expect(onSelect).toHaveBeenCalledExactlyOnceWith('NDEX.TFM.2027-02');
  });

  it('toggles an instrument with its checkbox without opening its chart alone', () => {
    const onSelect = vi.fn();
    const onToggle = vi.fn();
    render(<PriceTable rows={rows} now={new Date()} chartInstrumentIds={[]} onSelect={onSelect} onToggle={onToggle} />);

    fireEvent.click(screen.getByRole('checkbox', { name: 'Compare NDEX.TFM.2027-02' }));

    expect(onToggle).toHaveBeenCalledExactlyOnceWith('NDEX.TFM.2027-02');
    expect(onSelect).not.toHaveBeenCalled();
  });

  it('offers no more instruments than a request may name, and only for last trades', () => {
    const settle = { ...brent, priceType: 'SETTLE' as const };
    const four = ['A', 'B', 'C', 'NDEX.TFM.2027-02'];
    render(
      <PriceTable
        rows={[...rows, { key: 'settle', price: settle }]}
        now={new Date()}
        chartInstrumentIds={four}
        onSelect={vi.fn()}
        onToggle={vi.fn()}
      />,
    );

    expect(screen.getAllByRole('checkbox')).toHaveLength(2);
    expect(screen.getByRole<HTMLInputElement>('checkbox', { name: 'Compare IFEU.BRN.2027-03' }).disabled).toBe(true);
    expect(screen.getByRole<HTMLInputElement>('checkbox', { name: 'Compare NDEX.TFM.2027-02' }).disabled).toBe(false);
  });

  it('marks the instrument whose chart is open', () => {
    render(
      <PriceTable
        rows={rows}
        now={new Date()}
        chartInstrumentIds={['NDEX.TFM.2027-02']}
        onSelect={vi.fn()}
        onToggle={vi.fn()}
      />,
    );

    expect(screen.getByRole('button', { name: 'NDEX.TFM.2027-02' }).getAttribute('aria-pressed')).toBe('true');
    expect(screen.getByRole('button', { name: 'IFEU.BRN.2027-03' }).getAttribute('aria-pressed')).toBe('false');
  });
});
