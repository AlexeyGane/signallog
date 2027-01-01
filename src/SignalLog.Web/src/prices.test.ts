import { describe, expect, it } from 'vitest';
import type { InstrumentPrice } from './contracts/latest-prices-v1';
import { latestPricesSample } from './fixture';
import { formatAge, formatPrice, toLatestRows } from './prices';

const [brent, ttf] = latestPricesSample.prices;
if (!brent || !ttf) throw new Error('The sample of the latest prices must hold Brent and TTF.');

/** A price of another contract of the same product, older or newer than the given one by some minutes. */
function otherContract(price: InstrumentPrice, instrumentId: string, minutes: number): InstrumentPrice {
  const eventTime = new Date(Date.parse(price.eventTimeUtc) + minutes * 60_000);
  return { ...price, instrumentId, eventTimeUtc: eventTime.toISOString() };
}

describe('toLatestRows', () => {
  it('keeps the order of the Query API', () => {
    expect(toLatestRows(latestPricesSample.prices).map((row) => [row.key, row.expired])).toEqual([
      ['IFEU.BRN.2027-03 LAST', false],
      ['NDEX.TFM.2027-02 LAST', false],
    ]);
  });

  it('marks the earlier delivery month of a product as expired', () => {
    const expired = otherContract(ttf, 'NDEX.TFM.2027-01', -3 * 24 * 60);

    const rows = toLatestRows([brent, expired, ttf]);

    expect(rows.map((row) => [row.price.instrumentId, row.expired])).toEqual([
      ['IFEU.BRN.2027-03', false],
      ['NDEX.TFM.2027-01', true],
      ['NDEX.TFM.2027-02', false],
    ]);
  });

  it('keeps the latest delivery month when a test tick gives an expired contract the newest price', () => {
    const expired = otherContract(ttf, 'NDEX.TFM.2026-12', 60);

    expect(toLatestRows([brent, expired, ttf]).map((row) => [row.price.instrumentId, row.expired])).toEqual([
      ['IFEU.BRN.2027-03', false],
      ['NDEX.TFM.2026-12', true],
      ['NDEX.TFM.2027-02', false],
    ]);
  });

  it('does not compare a quarter with the months of its product', () => {
    const quarter = otherContract(ttf, 'NDEX.TFM.2027-Q1', 0);

    expect(toLatestRows([ttf, quarter]).map((row) => row.expired)).toEqual([false, false]);
  });

  it('marks no price type of the contract that trades', () => {
    const settle: InstrumentPrice = { ...ttf, priceType: 'SETTLE', eventTimeUtc: '2026-12-16T16:30:00.000Z' };

    expect(toLatestRows([ttf, settle]).map((row) => [row.key, row.expired])).toEqual([
      ['NDEX.TFM.2027-02 LAST', false],
      ['NDEX.TFM.2027-02 SETTLE', false],
    ]);
  });

  it('gives no rows for no prices', () => {
    expect(toLatestRows([])).toEqual([]);
  });
});

describe('formatAge', () => {
  const eventTime = '2026-12-13T10:00:00.000Z';

  it.each([
    ['2026-12-13T10:00:12.000Z', '12 s'],
    ['2026-12-13T10:05:59.000Z', '5 min'],
    ['2026-12-13T13:00:00.000Z', '3 h'],
    ['2027-01-18T10:00:00.000Z', '36 d'],
  ])('at %s gives %s', (now, expected) => {
    expect(formatAge(eventTime, new Date(now))).toBe(expected);
  });

  it('gives 0 s for a price from the future, as a clock skew would make it', () => {
    expect(formatAge(eventTime, new Date('2026-12-13T09:59:00.000Z'))).toBe('0 s');
  });
});

describe('formatPrice', () => {
  it('writes the price with its currency per unit', () => {
    expect(formatPrice(ttf)).toBe('38.415 EUR/MWh');
  });

  it('always gives a price the decimals of the tick size of its product', () => {
    expect(formatPrice({ ...ttf, price: 84.76 })).toBe('84.760 EUR/MWh');
    expect(formatPrice({ ...ttf, price: 85 })).toBe('85.000 EUR/MWh');
    expect(formatPrice({ ...brent, price: 89.4 })).toBe('89.40 USD/bbl');
  });

  it('keeps the decimals of a price whose product has no tick size on the page', () => {
    expect(formatPrice({ ...ttf, instrumentId: 'IFEU.JKM.2027-02', price: 12.3 })).toBe('12.3 EUR/MWh');
  });
});
