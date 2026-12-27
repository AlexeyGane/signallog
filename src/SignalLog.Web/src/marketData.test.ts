import { describe, expect, it } from 'vitest';
import { barsSample, latestPricesSample } from './fixture';
import { currentBarNumber, initialMarketData, reduceMarketData, type MarketDataAction } from './marketData';

const ttf = 'NDEX.TFM.2027-02';

/** The data of the page after the actions, from the start. */
function reduce(...actions: MarketDataAction[]) {
  return actions.reduce(reduceMarketData, initialMarketData);
}

/** An answer with the latest prices in which TTF has another price. */
function pricesRead(price: number, eventTimeUtc: string): MarketDataAction {
  return {
    type: 'pricesRead',
    prices: latestPricesSample.prices.map((row) => (row.instrumentId === ttf ? { ...row, price, eventTimeUtc } : row)),
  };
}

const opened: MarketDataAction[] = [
  { type: 'pricesRead', prices: latestPricesSample.prices },
  { type: 'instrumentSelected', instrumentId: ttf },
  { type: 'barsRead', bars: barsSample.bars },
];

describe('reduceMarketData', () => {
  it('keeps the high and the low of the prices between two reads of the bars', () => {
    const data = reduce(
      ...opened,
      pricesRead(38.9, '2026-12-17T09:15:30.000Z'),
      pricesRead(38.1, '2026-12-17T09:15:40.000Z'),
      pricesRead(38.4, '2026-12-17T09:15:50.000Z'),
    );

    expect(data.bars.value?.at(-1)).toMatchObject({ open: 38.4, high: 38.9, low: 38.1, close: 38.4 });
  });

  it('puts the latest price into bars that were read before it', () => {
    const data = reduce(...opened.slice(0, 2), pricesRead(38.6, '2026-12-17T09:16:10.000Z'), {
      type: 'barsRead',
      bars: barsSample.bars,
    });

    expect(data.bars.value).toHaveLength(3);
    expect(data.bars.value?.at(-1)?.close).toBe(38.6);
  });

  it('keeps the bars of an instrument that is selected again, and drops them for another bar length', () => {
    const data = reduce(...opened);

    expect(reduceMarketData(data, { type: 'instrumentSelected', instrumentId: ttf })).toBe(data);
    expect(reduceMarketData(data, { type: 'intervalSelected', interval: '5m' })).toMatchObject({
      selection: { instrumentId: ttf, interval: '5m' },
      bars: { value: null, failure: null },
    });
  });

  it('keeps the values of a failed read, and asks for the bars again once with the next prices', () => {
    const failed = reduce(...opened, { type: 'pricesFailed', message: 'a' }, { type: 'barsFailed', message: 'b' });
    const next = reduceMarketData(failed, { type: 'pricesRead', prices: latestPricesSample.prices });
    const later = reduceMarketData(next, { type: 'pricesRead', prices: latestPricesSample.prices });
    const failedAgain = reduceMarketData(later, { type: 'barsFailed', message: 'c' });

    expect(failed.prices).toMatchObject({ failure: 'a' });
    expect(failed.prices.value).not.toBeNull();
    expect(failed.bars).toEqual({ value: barsSample.bars, failure: 'b' });
    expect(next.barsRequest).not.toBe(failed.barsRequest);
    expect(later.barsRequest).toBe(next.barsRequest);
    expect(
      reduceMarketData(failedAgain, { type: 'pricesRead', prices: latestPricesSample.prices }).barsRequest,
    ).not.toBe(next.barsRequest);
  });
});

describe('the request of the bars', () => {
  it('stays while the prices are in the same bar', () => {
    const data = reduce(...opened);

    expect(reduceMarketData(data, pricesRead(38.5, '2026-12-17T09:15:59.000Z')).barsRequest).toBe(data.barsRequest);
  });

  it('is not replaced when a new bar starts during the read, and follows once after the answer', () => {
    const reading = reduce(...opened.slice(0, 2));
    const nextMinute = reduceMarketData(reading, pricesRead(38.6, '2026-12-17T09:16:01.000Z'));
    const answered = reduceMarketData(nextMinute, { type: 'barsRead', bars: barsSample.bars });
    const answeredAgain = reduceMarketData(answered, { type: 'barsRead', bars: barsSample.bars });

    expect(nextMinute.barsRequest).toBe(reading.barsRequest);
    expect(answered.barsRequest).not.toBe(reading.barsRequest);
    expect(answered.barsReading).toBe(true);
    expect(answeredAgain.barsRequest).toBe(answered.barsRequest);
    expect(answeredAgain.barsReading).toBe(false);
  });
});

describe('currentBarNumber', () => {
  it('changes only when the price is in a new bar', () => {
    const before = currentBarNumber(reduce(...opened, pricesRead(38.5, '2026-12-17T09:15:10.000Z')));
    const same = currentBarNumber(reduce(...opened, pricesRead(38.6, '2026-12-17T09:15:59.999Z')));
    const next = currentBarNumber(reduce(...opened, pricesRead(38.6, '2026-12-17T09:16:00.000Z')));

    expect(before).not.toBeNull();
    expect(same).toBe(before);
    expect(next).toBe((before ?? 0) + 1);
  });

  it('is null without an open chart', () => {
    expect(currentBarNumber(reduce({ type: 'pricesRead', prices: latestPricesSample.prices }))).toBeNull();
  });
});
