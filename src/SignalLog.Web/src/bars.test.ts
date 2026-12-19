import { describe, expect, it } from 'vitest';
import type { PriceBar } from './contracts/bars-v1';
import { describeBars, toCandles, toPricePrecision } from './bars';
import { barsSample } from './fixture';

const [first] = barsSample.bars;
if (!first) throw new Error('The sample of the bars must hold a bar.');

describe('toCandles', () => {
  it('gives each bar its start in seconds since 1970 and its prices', () => {
    expect(toCandles(barsSample.bars)).toEqual([
      { time: 1_797_498_780, open: 38.21, high: 38.44, low: 38.19, close: 38.4 },
      { time: 1_797_498_900, open: 38.4, high: 38.415, low: 38.37, close: 38.415 },
    ]);
  });
});

describe('toPricePrecision', () => {
  it('shows as many decimals as the longest price has', () => {
    expect(toPricePrecision(barsSample.bars)).toBe(3);
  });

  it('shows no decimals for whole prices and for no bars', () => {
    const whole: PriceBar = { ...first, open: 38, high: 39, low: 37, close: 38 };

    expect(toPricePrecision([whole])).toBe(0);
    expect(toPricePrecision([])).toBe(0);
  });
});

describe('describeBars', () => {
  it('names the number of bars, their length and the time they cover in UTC', () => {
    expect(describeBars(barsSample.bars, '1m')).toBe('Last 2 bars of 1 min with ticks, 2026-12-17 09:13 to 09:16 UTC');
  });

  it('ends at the end of the last bar of its length', () => {
    expect(describeBars([first], '15m')).toBe('Last 1 bar of 15 min with ticks, 2026-12-17 09:13 to 09:28 UTC');
  });

  it('names the date of the end when it is another day', () => {
    const lateBar: PriceBar = { ...first, startUtc: '2026-12-17T23:55:00.000Z' };

    expect(describeBars([lateBar], '5m')).toBe(
      'Last 1 bar of 5 min with ticks, 2026-12-17 23:55 to 2026-12-18 00:00 UTC',
    );
  });

  it('says so when there are no bars', () => {
    expect(describeBars([], '1m')).toBe('No bars yet: the instrument has no ticks.');
  });
});
