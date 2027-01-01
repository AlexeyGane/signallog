import { describe, expect, it } from 'vitest';
import { latestPricesSample } from './fixture';
import { followPrices, toChangeSinceStart, type PriceMoves } from './priceMoves';
import { toLatestRows } from './prices';

const [row] = toLatestRows(latestPricesSample.prices);
if (!row) throw new Error('The sample must hold a price.');
const { key, price: sample } = row;

/** The move of one instrument after answers with these prices, each a second later than the one before. */
function follow(...prices: number[]) {
  const moves = prices.reduce<PriceMoves>((known, price, index) => {
    const eventTimeUtc = new Date(Date.parse(sample.eventTimeUtc) + index * 1000).toISOString();
    return followPrices(known, [{ ...row, key, expired: false, price: { ...sample, price, eventTimeUtc } }]);
  }, {});
  return moves[key];
}

describe('followPrices', () => {
  it('takes the first new price as the base, without an arrow from the price of an earlier demo', () => {
    expect(follow(90)).toMatchObject({ base: null, direction: null });
    expect(follow(90, 100)).toMatchObject({ base: { price: 100 }, direction: null });
  });

  it('gives the way from the previous price, and keeps it while the price repeats', () => {
    expect(follow(90, 100, 101)?.direction).toBe('up');
    expect(follow(90, 100, 101, 101)?.direction).toBe('up');
    expect(follow(90, 100, 101, 100.5)?.direction).toBe('down');
  });

  it('changes nothing when the same tick is read again', () => {
    const rows = [{ ...row, key, expired: false, price: sample }];
    const moves = followPrices({}, rows);

    expect(followPrices(moves, rows)).toEqual(moves);
  });
});

describe('toChangeSinceStart', () => {
  it('counts from the first new price and not from the previous one', () => {
    expect(toChangeSinceStart(follow(90, 100, 103, 102))).toBeCloseTo(2);
  });

  it('is null before the first new price', () => {
    expect(toChangeSinceStart(undefined)).toBeNull();
    expect(toChangeSinceStart(follow(90))).toBeNull();
  });
});
