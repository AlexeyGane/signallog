import { cleanup, render } from '@testing-library/react';
import { afterEach, describe, expect, it } from 'vitest';
import { BarPrices } from './BarPrices';
import { barsSample } from './fixture';

afterEach(cleanup);

describe('BarPrices', () => {
  it('shows the prices of the bar with the decimals of the scale, the currency and the unit', () => {
    const bar = { ...barsSample.bars[0], open: 38.4, high: 38.42, low: 38.4, close: 38.415 };
    const { container } = render(<BarPrices bar={bar as (typeof barsSample.bars)[0]} precision={3} />);

    expect([...container.querySelectorAll('span')].map((part) => part.textContent)).toEqual([
      '2026-12-17 09:13 UTC',
      'Open 38.400',
      'High 38.420',
      'Low 38.400',
      'Close 38.415',
      'EUR/MWh',
    ]);
  });
});
