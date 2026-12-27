import { describe, expect, it } from 'vitest';
import {
  startComparison,
  toComparedInstrument,
  toggleInstrument,
  withPricesInSeries,
  withSeries,
  type ComparedInstrument,
} from './comparison';
import type { BarSeries } from './contracts/bar-series-v1';
import { barSeriesSample, latestPricesSample } from './fixture';
import { toLatestRows } from './prices';

const ttf = 'NDEX.TFM.2027-02';
const brent = 'IFEU.BRN.2027-03';
const rows = toLatestRows(latestPricesSample.prices);
const at = (time: string) => Date.parse(`2026-12-17T${time}Z`);

/** The rows with another price of TTF. */
function rowsAt(price: number, time: string) {
  return rows.map((row) =>
    row.price.instrumentId === ttf
      ? { ...row, price: { ...row.price, price, eventTimeUtc: `2026-12-17T${time}.000Z` } }
      : row,
  );
}

function add(...instrumentIds: string[]) {
  return instrumentIds.reduce<readonly ComparedInstrument[]>(toggleInstrument, []);
}

/** TTF and Brent with the bars of the sample, 09:14 and 09:15. */
const compared = withSeries(startComparison(add(ttf, brent), '1m', rows), barSeriesSample.series, rows);

/** The sample series of an instrument with other bars. */
function seriesWith(instrumentId: string, change: Partial<BarSeries>): BarSeries {
  const series = barSeriesSample.series.find((candidate) => candidate.instrumentId === instrumentId);
  if (!series) throw new Error(`The sample has no series of ${instrumentId}.`);
  return { ...series, ...change };
}

const barsOf = (comparison: typeof compared, instrumentId: string) =>
  comparison.instruments.find((instrument) => instrument.instrumentId === instrumentId)?.bars ?? [];

describe('toggleInstrument', () => {
  it('keeps the colours of the others and gives a new instrument the lowest free one', () => {
    const slots = toggleInstrument(toggleInstrument(add('A', 'B', 'C'), 'A'), 'D').map((i) => [i.instrumentId, i.slot]);

    expect(slots).toEqual([
      ['B', 1],
      ['C', 2],
      ['D', 0],
    ]);
  });

  it('adds no more instruments than a request may name', () => {
    expect(add('A', 'B', 'C', 'D', 'E')).toHaveLength(4);
  });
});

describe('the request of a comparison', () => {
  it('reads from scratch only the instruments without bars', () => {
    const known = toComparedInstrument(ttf, barSeriesSample.series[0].bars);
    const { request } = startComparison(toggleInstrument([known], brent), '1m', rows);

    expect(request).toEqual({ instrumentIds: [brent], interval: '1m', since: null });
  });

  it('stays the same while the prices are in the same bar', () => {
    expect(withPricesInSeries(compared, rowsAt(38.5, '09:15:59')).request).toBe(compared.request);
  });

  it('asks for all instruments from one bar before the newest bar read when a new bar starts', () => {
    const next = withPricesInSeries(compared, rowsAt(38.5, '09:16:00'));

    expect(next.request).toEqual({ instrumentIds: [ttf, brent], interval: '1m', since: at('09:14:00') });
    expect(withPricesInSeries(next, rowsAt(38.6, '09:16:10')).request).toBe(next.request);
  });

  it('is not replaced when a new bar starts during the read, and follows once after the answer', () => {
    const reading = withPricesInSeries(compared, rowsAt(38.5, '09:16:00'));
    const nextMinute = withPricesInSeries(reading, rowsAt(38.6, '09:17:00'));
    const answered = withSeries(nextMinute, barSeriesSample.series, rowsAt(38.6, '09:17:00'));
    const answeredAgain = withSeries(answered, barSeriesSample.series, rowsAt(38.6, '09:17:00'));

    expect(nextMinute.request).toBe(reading.request);
    expect(answered.request).not.toBe(reading.request);
    expect(answered.request.since).toBe(at('09:14:00'));
    expect(answeredAgain.request).toBe(answered.request);
  });

  it('is made again once with the first prices after a failed read', () => {
    const failed = { ...compared, failure: 'HTTP 503' };
    const retried = withPricesInSeries(failed, rows);

    expect(retried.request).not.toBe(failed.request);
    expect(retried.failure).toBeNull();
    expect(withPricesInSeries(retried, rows).request).toBe(retried.request);
  });
});

describe('withSeries', () => {
  it('replaces the bars since the time of the request, and keeps the older ones and a newer price', () => {
    const waiting = withPricesInSeries(compared, rowsAt(38.6, '09:16:10'));
    const [, last] = barsOf(compared, ttf);
    if (!last) throw new Error('The sample must hold two bars of TTF.');
    const corrected = { ...last, close: 38.45 };

    const next = withSeries(
      { ...waiting, request: { ...waiting.request, since: at('09:15:00') } },
      [seriesWith(ttf, { bars: [corrected] }), seriesWith(brent, { bars: [] })],
      rowsAt(38.6, '09:16:10'),
    );

    expect(barsOf(next, ttf).map((bar) => bar.close)).toEqual([38.4, 38.45, 38.6]);
    // Brent had no tick in the bar any more, says the API; its latest price is of 09:15:00
    expect(barsOf(next, brent).map((bar) => bar.close)).toEqual([64.5, 64.37]);
  });

  it('keeps the bars of an instrument without ticks for a while when new ones arrive', () => {
    const late = { ...barSeriesSample.series[0].bars[0], startUtc: '2026-12-17T10:30:00.000Z' };
    const quiet = {
      ...compared,
      request: { ...compared.request, since: at('10:29:00') },
    };

    const next = withSeries(
      quiet,
      [seriesWith(ttf, { bars: [late as (typeof barSeriesSample.series)[0]['bars'][0]] })],
      rows,
    );

    expect(barsOf(next, ttf)).toHaveLength(3);
  });

  it('drops the bars before a gap when the answer is not complete', () => {
    const late = { ...barSeriesSample.series[0].bars[0], startUtc: '2026-12-17T10:30:00.000Z' };
    const waiting = { ...compared, request: { ...compared.request, since: at('09:14:00') } };

    const next = withSeries(
      waiting,
      [seriesWith(ttf, { isComplete: false, bars: [late as (typeof barSeriesSample.series)[0]['bars'][0]] })],
      rows,
    );

    expect(barsOf(next, ttf)).toHaveLength(1);
  });
});
