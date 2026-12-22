import { describe, expect, it } from 'vitest';
import type { PriceBar } from './contracts/bars-v1';
import type { InstrumentPrice } from './contracts/latest-prices-v1';
import {
  describeBars,
  mergeBars,
  toBarNumber,
  toCandles,
  toCandleUpdates,
  toPricePrecision,
  withLatestPrice,
} from './bars';
import { barsSample } from './fixture';

const [first] = barsSample.bars;
if (!first) throw new Error('The sample of the bars must hold a bar.');
const sampleBar: PriceBar = first;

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

describe('toBarNumber', () => {
  it('gives the times of one bar the same number and the next bar the next one', () => {
    expect(toBarNumber('2026-12-17T09:15:00.000Z', '5m')).toBe(toBarNumber('2026-12-17T09:19:59.999Z', '5m'));
    expect(toBarNumber('2026-12-17T09:20:00.000Z', '5m')).toBe(toBarNumber('2026-12-17T09:15:00.000Z', '5m') + 1);
  });
});

describe('withLatestPrice', () => {
  // The newest bar of the sample is the minute from 09:15
  const price: InstrumentPrice = {
    instrumentId: 'NDEX.TFM.2027-02',
    priceType: 'LAST',
    price: 38.5,
    currency: 'EUR',
    unit: 'MWh',
    eventTimeUtc: '2026-12-17T09:15:40.000Z',
    sourceKind: 'REPLAY',
  };

  it('makes a price of the newest bar its close and widens its high and low', () => {
    const higher = withLatestPrice(barsSample.bars, price, '1m');
    const lower = withLatestPrice(barsSample.bars, { ...price, price: 38.1 }, '1m');

    expect(higher.at(-1)).toMatchObject({ open: 38.4, high: 38.5, low: 38.37, close: 38.5, tickCount: 6 });
    expect(lower.at(-1)).toMatchObject({ open: 38.4, high: 38.415, low: 38.1, close: 38.1 });
    expect(higher.at(0)).toBe(barsSample.bars.at(0));
  });

  it('adds the source kind of the price in the order of the Query API', () => {
    const merged = withLatestPrice(barsSample.bars, { ...price, sourceKind: 'LIVE' }, '1m');

    expect(merged.at(-1)?.sourceKinds).toEqual(['LIVE', 'REPLAY']);
  });

  it('starts a new bar with a price of a newer bar, also after minutes without a price', () => {
    const next = withLatestPrice(barsSample.bars, { ...price, eventTimeUtc: '2026-12-17T09:18:10.000Z' }, '1m');

    expect(next.slice(0, -1)).toEqual(barsSample.bars);
    expect(next.at(-1)).toEqual({
      startUtc: '2026-12-17T09:18:00.000Z',
      open: 38.5,
      high: 38.5,
      low: 38.5,
      close: 38.5,
      tickCount: 1,
      currency: 'EUR',
      unit: 'MWh',
      sourceKinds: ['REPLAY'],
    });
  });

  it('keeps the bars for a price that is already in them, of an older bar, of another type or for no price', () => {
    const older = { ...price, eventTimeUtc: '2026-12-17T09:14:59.000Z' };

    expect(withLatestPrice(barsSample.bars, { ...price, price: 38.415 }, '1m')).toBe(barsSample.bars);
    expect(withLatestPrice(barsSample.bars, older, '1m')).toBe(barsSample.bars);
    expect(withLatestPrice(barsSample.bars, { ...price, priceType: 'SETTLE' }, '1m')).toBe(barsSample.bars);
    expect(withLatestPrice(barsSample.bars, undefined, '1m')).toBe(barsSample.bars);
    expect(withLatestPrice([], price, '1m')).toEqual([]);
  });
});

/** A bar of the minute after 09:00, with its close. */
function barAt(minute: number, close: number): PriceBar {
  return { ...sampleBar, startUtc: new Date(Date.UTC(2026, 11, 17, 9, minute)).toISOString(), close };
}

describe('mergeBars', () => {
  it('keeps older bars, replaces the bars read again and keeps a newer bar', () => {
    const held = [barAt(1, 38.2), barAt(2, 38.2), barAt(3, 38.2), barAt(4, 38.2)];
    const read = [barAt(2, 38.3), barAt(3, 38.3)];

    expect(mergeBars(held, read)).toEqual([barAt(1, 38.2), barAt(2, 38.3), barAt(3, 38.3), barAt(4, 38.2)]);
  });

  it('keeps only the bars read when bars may be missing between them and the bars held', () => {
    const read = [barAt(8, 38.3), barAt(9, 38.3)];

    expect(mergeBars([barAt(1, 38.2), barAt(2, 38.2)], read)).toBe(read);
  });

  it('takes the only side that has bars', () => {
    const bars = [barAt(1, 38.2)];

    expect(mergeBars([], bars)).toBe(bars);
    expect(mergeBars(bars, [])).toBe(bars);
  });
});

describe('toCandleUpdates', () => {
  const candles = toCandles([barAt(1, 38.2), barAt(2, 38.2)]);

  it('updates the newest candle in place', () => {
    const next = toCandles([barAt(1, 38.2), barAt(2, 38.3)]);

    expect(toCandleUpdates(candles, next)).toEqual([{ candle: next[1], historical: false }]);
  });

  it('corrects an older candle and adds the new ones', () => {
    const next = toCandles([barAt(1, 38.3), barAt(2, 38.3), barAt(3, 38.3)]);

    expect(toCandleUpdates(candles, next)).toEqual([
      { candle: next[0], historical: true },
      { candle: next[1], historical: false },
      { candle: next[2], historical: false },
    ]);
  });

  it('has nothing to do when nothing changed', () => {
    expect(toCandleUpdates(candles, [...candles])).toEqual([]);
  });

  it('is null when a candle was added or dropped before the newest one, and for the first candles', () => {
    expect(toCandleUpdates(candles, toCandles([barAt(0, 38.2), barAt(1, 38.2), barAt(2, 38.2)]))).toBeNull();
    expect(toCandleUpdates(candles, toCandles([barAt(2, 38.2), barAt(3, 38.2)]))).toBeNull();
    expect(toCandleUpdates(candles, toCandles([barAt(1, 38.2)]))).toBeNull();
    expect(toCandleUpdates([], candles)).toBeNull();
  });
});
