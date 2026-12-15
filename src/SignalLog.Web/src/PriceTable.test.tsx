import { cleanup, render, screen } from '@testing-library/react';
import { afterEach, describe, expect, it } from 'vitest';
import { fixtureEvents } from './fixture';
import { PriceTable } from './PriceTable';
import { toRows } from './prices';

afterEach(cleanup);

describe('PriceTable', () => {
  it('shows each price with its source badge and age', () => {
    const sample = fixtureEvents[0]!;
    const live = { ...sample, id: 'live', data: { ...sample.data, sourceKind: 'LIVE' as const } };
    const now = new Date(Date.parse(sample.data.eventTimeUtc) + 90_000);

    render(<PriceTable rows={toRows([sample, live])} now={now} />);

    expect(screen.getByText('LIVE')).toBeDefined();
    expect(screen.getByText('REPLAY')).toBeDefined();
    expect(screen.getAllByText('1 min')).toHaveLength(2);
    expect(screen.getAllByText('NDEX.TFM.2026-12')).toHaveLength(2);
  });
});
