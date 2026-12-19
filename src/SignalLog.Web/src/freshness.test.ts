import { describe, expect, it } from 'vitest';
import type { InstrumentPrice } from './contracts/latest-prices-v1';
import { latestPricesSample } from './fixture';
import { freshForMilliseconds, isFrozen, newestEventTime } from './freshness';

/** A sample price with another event time. */
function priceAt(eventTimeUtc: string): InstrumentPrice {
  const sample = latestPricesSample.prices[0];
  if (!sample) throw new Error('The sample of latest prices has no price.');
  return { ...sample, eventTimeUtc };
}

describe('newestEventTime', () => {
  it('is null when there are no prices', () => {
    expect(newestEventTime([])).toBeNull();
  });

  it('is the time of the newest price, in any order', () => {
    const prices = [
      priceAt('2026-12-18T19:48:10.000Z'),
      priceAt('2026-12-19T08:00:00.000Z'),
      priceAt('2026-12-12T14:17:30.004Z'),
    ];

    expect(newestEventTime(prices)?.toISOString()).toBe('2026-12-19T08:00:00.000Z');
  });
});

describe('isFrozen', () => {
  const newest = new Date('2026-12-18T19:48:10.000Z');

  it('is false while the newest price is within the threshold', () => {
    expect(isFrozen(newest, new Date(newest.getTime() + freshForMilliseconds))).toBe(false);
  });

  it('is true once the newest price is older than the threshold', () => {
    expect(isFrozen(newest, new Date(newest.getTime() + freshForMilliseconds + 1))).toBe(true);
  });
});
