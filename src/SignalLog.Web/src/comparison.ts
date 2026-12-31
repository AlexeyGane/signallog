import { mergeNewBars, minutesPerBar, toBarNumber, withLatestPrice } from './bars';
import type { BarSeries } from './contracts/bar-series-v1';
import type { PriceBar } from './contracts/bars-v1';
import type { InstrumentPrice } from './contracts/latest-prices-v1';
import { maxBarInstruments, type BarInterval } from './contracts/query-parameters-v1';
import type { PriceRow } from './prices';

const millisecondsPerMinute = 60 * 1000;

/** One instrument of the comparison. */
export interface ComparedInstrument {
  readonly instrumentId: string;

  /**
   * The number of its colour, from 0: the lowest one that was free when the instrument was added. It stays while other
   * instruments come and go, so a line never changes its colour.
   */
  readonly slot: number;

  /** Its bars, oldest first, or null before they were read. */
  readonly bars: readonly PriceBar[] | null;

  /**
   * The start of the newest bar of any instrument in the last answer that covered this one, in milliseconds since 1970
   * in UTC: up to there, the bars are those of the Query API. Null when the next read must start from scratch.
   */
  readonly readUntil: number | null;
}

/** A read of the bars of several instruments. */
export interface SeriesRequest {
  readonly instrumentIds: readonly string[];
  readonly interval: BarInterval;

  /** Only the bar that contains this time and newer bars, in milliseconds since 1970 in UTC; null for the newest bars. */
  readonly since: number | null;
}

/** Two or more instruments on one chart. */
export interface Comparison {
  readonly interval: BarInterval;
  readonly instruments: readonly ComparedInstrument[];

  /** The read that the page makes or has made last; a new object starts it and cancels the one before. */
  readonly request: SeriesRequest;

  /** True until the answer to the request arrives. A new bar that starts meanwhile is read after it. */
  readonly reading: boolean;

  /** The number of the newest bar of the instruments when the request was made, or null without a price. */
  readonly barNumber: number | null;

  /** The message of the last read when it failed, or null. */
  readonly failure: string | null;
}

/**
 * The instruments with one more, or without it when it was among them. An instrument over the most that a request may
 * name is not added.
 */
export function toggleInstrument(
  instruments: readonly ComparedInstrument[],
  instrumentId: string,
): readonly ComparedInstrument[] {
  if (instruments.some((instrument) => instrument.instrumentId === instrumentId)) {
    return instruments.filter((instrument) => instrument.instrumentId !== instrumentId);
  }
  if (instruments.length >= maxBarInstruments) return instruments;

  const taken = new Set(instruments.map((instrument) => instrument.slot));
  let slot = 0;
  while (taken.has(slot)) slot++;
  return [...instruments, { instrumentId, slot, bars: null, readUntil: null }];
}

/** The instrument of the chart of candles as the first one of a comparison, with the bars that were read for it. */
export function toComparedInstrument(instrumentId: string, bars: readonly PriceBar[] | null): ComparedInstrument {
  const newest = bars?.at(-1);
  return { instrumentId, slot: 0, bars, readUntil: newest ? Date.parse(newest.startUtc) : null };
}

/** A comparison of the instruments, which starts with a read of the bars that are missing. */
export function startComparison(
  instruments: readonly ComparedInstrument[],
  interval: BarInterval,
  rows: readonly PriceRow[] | null,
): Comparison {
  return {
    interval,
    instruments,
    request: toRequest(instruments, interval),
    reading: true,
    barNumber: newestBarNumber(instruments, interval, rows),
    failure: null,
  };
}

/** The comparison with a new read, for example after a failed one. */
export function withNewRequest(comparison: Comparison, rows: readonly PriceRow[] | null): Comparison {
  return startComparison(comparison.instruments, comparison.interval, rows);
}

/**
 * The comparison after an answer with the latest prices: each price moves the end of its line. A price that starts a
 * new bar makes the page read the bars again, once for all instruments, because the bars before it are closed; so does
 * the first answer after a failed read. A read that is under way is never replaced: an answer that takes longer than
 * the rest of the minute would be cancelled again and again.
 */
export function withPricesInSeries(comparison: Comparison, rows: readonly PriceRow[]): Comparison {
  const instruments = comparison.instruments.map((instrument) => {
    const price = lastPriceOf(instrument.instrumentId, rows);
    const bars = instrument.bars && withLatestPrice(instrument.bars, price, comparison.interval);
    return bars === instrument.bars ? instrument : { ...instrument, bars };
  });
  const moved = instruments.some((instrument, index) => instrument !== comparison.instruments[index]);
  const next = moved ? { ...comparison, instruments } : comparison;
  if (comparison.reading) return next;
  return comparison.failure !== null || startsBar(next, rows) ? withNewRequest(next, rows) : next;
}

/** True when the newest price belongs to a newer bar than the one that the last request knew. */
function startsBar(comparison: Comparison, rows: readonly PriceRow[] | null): boolean {
  const barNumber = newestBarNumber(comparison.instruments, comparison.interval, rows);
  return barNumber !== null && (comparison.barNumber === null || barNumber > comparison.barNumber);
}

/**
 * The comparison with the answer to its request. Prices that arrived after the read stay at the end of the lines. When
 * a new bar has started during the read, the next read follows at once.
 */
export function withSeries(
  comparison: Comparison,
  series: readonly BarSeries[],
  rows: readonly PriceRow[] | null,
): Comparison {
  const { since } = comparison.request;
  const starts = series.flatMap(({ bars }) => bars.slice(-1).map((bar) => Date.parse(bar.startUtc)));
  const newest = starts.length > 0 ? Math.max(...starts) : null;
  const instruments = comparison.instruments.map((instrument) => {
    const read = series.find((candidate) => candidate.instrumentId === instrument.instrumentId);
    if (!read) return instrument;

    const merged = mergeNewBars(instrument.bars ?? [], read.bars, read.isComplete ? since : null);
    const price = rows ? lastPriceOf(instrument.instrumentId, rows) : undefined;
    return {
      ...instrument,
      bars: withLatestPrice(merged, price, comparison.interval),
      readUntil: newest ?? instrument.readUntil,
    };
  });
  const read = { ...comparison, instruments, reading: false, failure: null };
  return startsBar(read, rows) ? withNewRequest(read, rows) : read;
}

/**
 * The next read: the newest bars of the instruments that have none yet, or else what is new for all of them. It goes
 * one bar further back than the newest bar read, because a tick can reach the store a moment after the bar has closed.
 */
function toRequest(instruments: readonly ComparedInstrument[], interval: BarInterval): SeriesRequest {
  const missing = instruments.filter((instrument) => instrument.readUntil === null);
  if (missing.length > 0) {
    return { instrumentIds: missing.map((instrument) => instrument.instrumentId), interval, since: null };
  }

  const oldest = Math.min(...instruments.map((instrument) => instrument.readUntil ?? 0));
  return {
    instrumentIds: instruments.map((instrument) => instrument.instrumentId),
    interval,
    since: oldest - minutesPerBar[interval] * millisecondsPerMinute,
  };
}

/** The latest last-trade price of an instrument; bars are made of that price type. */
function lastPriceOf(instrumentId: string, rows: readonly PriceRow[]): InstrumentPrice | undefined {
  return rows.find(({ price }) => price.instrumentId === instrumentId && price.priceType === 'LAST')?.price;
}

function newestBarNumber(
  instruments: readonly ComparedInstrument[],
  interval: BarInterval,
  rows: readonly PriceRow[] | null,
): number | null {
  const numbers = instruments.flatMap(({ instrumentId }) => {
    const price = rows ? lastPriceOf(instrumentId, rows) : undefined;
    return price ? [toBarNumber(price.eventTimeUtc, interval)] : [];
  });
  return numbers.length > 0 ? Math.max(...numbers) : null;
}
