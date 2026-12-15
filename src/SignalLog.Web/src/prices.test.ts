import { describe, expect, it } from 'vitest';
import type { SignallogPriceTickV1 } from './contracts/price-tick-v1';
import { fixtureEvents, replayLastEvent } from './fixture';
import { formatAge, formatPrice, toRows } from './prices';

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
    expect(formatPrice(replayLastEvent.data)).toBe('38.415 EUR/MWh');
  });
});

describe('toRows', () => {
  it('puts the newest price first', () => {
    const older = { ...replayLastEvent, id: 'older' };
    const newer: SignallogPriceTickV1 = {
      ...replayLastEvent,
      id: 'newer',
      data: { ...replayLastEvent.data, eventTimeUtc: '2027-01-01T00:00:00.000Z' },
    };
    expect(toRows([older, newer]).map((row) => row.id)).toEqual(['newer', 'older']);
  });

  it('keeps every sample of the contract', () => {
    expect(toRows(fixtureEvents)).toHaveLength(fixtureEvents.length);
  });
});
