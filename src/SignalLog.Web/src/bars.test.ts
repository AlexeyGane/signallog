import { describe, expect, it } from 'vitest';
import type { PriceBar } from './contracts/bars-v1';
import type { InstrumentPrice } from './contracts/latest-prices-v1';
import { changesOnlyLastCandle, describeBars, toBarNumber, toCandles, toPricePrecision, withLatestPrice } from './bars';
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

  it('keeps the bars for a price of another bar, of another type or for no price', () => {
    const older = { ...price, eventTimeUtc: '2026-12-17T09:14:59.000Z' };
    const newer = { ...price, eventTimeUtc: '2026-12-17T09:16:00.000Z' };

    expect(withLatestPrice(barsSample.bars, older, '1m')).toBe(barsSample.bars);
    expect(withLatestPrice(barsSample.bars, newer, '1m')).toBe(barsSample.bars);
    expect(withLatestPrice(barsSample.bars, { ...price, priceType: 'SETTLE' }, '1m')).toBe(barsSample.bars);
    expect(withLatestPrice(barsSample.bars, undefined, '1m')).toBe(barsSample.bars);
    expect(withLatestPrice([], price, '1m')).toEqual([]);
  });
});

describe('changesOnlyLastCandle', () => {
  const candles = toCandles(barsSample.bars);

  it('is true when only the newest candle changed', () => {
    const next = candles.map((candle, index) => (index === candles.length - 1 ? { ...candle, close: 39 } : candle));

    expect(changesOnlyLastCandle(candles, next)).toBe(true);
  });

  it('is false when a candle was added, dropped or changed before the newest one', () => {
    const [oldest, newest] = candles;
    if (!oldest || !newest) throw new Error('The sample of the bars must hold two bars.');

    expect(
      changesOnlyLastCandle(candles, [...candles, { ...newest, time: (newest.time + 60) as typeof newest.time }]),
    ).toBe(false);
    expect(changesOnlyLastCandle(candles, [newest])).toBe(false);
    expect(changesOnlyLastCandle(candles, [{ ...oldest, open: 1 }, newest])).toBe(false);
    expect(changesOnlyLastCandle([], [])).toBe(false);
  });
});
