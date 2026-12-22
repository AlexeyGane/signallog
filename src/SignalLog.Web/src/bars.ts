import type { CandlestickData, UTCTimestamp } from 'lightweight-charts';
import type { PriceBar } from './contracts/bars-v1';
import type { InstrumentPrice } from './contracts/latest-prices-v1';
import type { BarInterval } from './contracts/query-parameters-v1';
import { formatTimeSpan } from './utcTime';

const millisecondsPerSecond = 1000;
const millisecondsPerMinute = 60 * millisecondsPerSecond;

// The order of the source kinds of a bar, as the Query API writes them: LIVE before REPLAY
const sourceKindOrder: readonly PriceBar['sourceKinds'][number][] = ['LIVE', 'REPLAY'];

/** The length of a bar of each interval of the Query API, in minutes. */
export const minutesPerBar: Readonly<Record<BarInterval, number>> = { '1m': 1, '5m': 5, '15m': 15 };

/**
 * The time of a bar on the chart: its start in whole seconds since 1970 in UTC, the form that Lightweight Charts takes
 * for a time with minutes.
 */
export function toTime(bar: PriceBar): UTCTimestamp {
  return (Date.parse(bar.startUtc) / millisecondsPerSecond) as UTCTimestamp;
}

/** The bars as candlesticks for Lightweight Charts, oldest first, as the Query API orders them. */
export function toCandles(bars: readonly PriceBar[]): CandlestickData<UTCTimestamp>[] {
  return bars.map((bar) => ({
    time: toTime(bar),
    open: bar.open,
    high: bar.high,
    low: bar.low,
    close: bar.close,
  }));
}

/**
 * The number of decimals that the price scale shows: the most that a price of the bars has, so that 38.415 is not
 * rounded to 38.42. A price is a JSON number, which JavaScript writes with the fewest digits that read back as the
 * same number; prices of SignalLog are never small enough for the exponent form.
 */
export function toPricePrecision(bars: readonly PriceBar[]): number {
  const prices = bars.flatMap((bar) => [bar.open, bar.high, bar.low, bar.close]);
  return Math.max(0, ...prices.map((price) => String(price).split('.')[1]?.length ?? 0));
}

/**
 * The caption of the chart: how many bars it shows, how long each is and the time they cover in UTC, for example
 * "Last 2 bars of 1 min with ticks, 2026-12-17 09:13 to 09:16 UTC"; the end has its date only when it is
 * another day. The Query API returns the newest bars that have
 * ticks, so the bars may be old, and minutes without ticks have no bar (ADR 0024).
 */
export function describeBars(bars: readonly PriceBar[], interval: BarInterval): string {
  const first = bars.at(0);
  const last = bars.at(-1);
  if (!first || !last) return 'No bars yet: the instrument has no ticks.';

  const minutes = minutesPerBar[interval];
  const end = new Date(Date.parse(last.startUtc) + minutes * millisecondsPerMinute);
  const count = bars.length === 1 ? '1 bar' : `${bars.length} bars`;
  return `Last ${count} of ${minutes} min with ticks, ${formatTimeSpan(new Date(first.startUtc), end)}`;
}

/**
 * The interval of the bar that holds a price: whole bars since 1970 in UTC, so a new number means a new bar. A bar
 * starts at a whole multiple of its length since midnight (ADR 0017), and a day is a whole number of bars.
 */
export function toBarNumber(eventTimeUtc: string, interval: BarInterval): number {
  return Math.floor(Date.parse(eventTimeUtc) / (minutesPerBar[interval] * millisecondsPerMinute));
}

/**
 * The bars with the latest last-trade price of their instrument, so the chart shows the price of the table without
 * reading the bars again. A price of the newest bar becomes its close and widens its high and low. A price of a newer
 * bar starts that bar, with the price as its open until the bars are read again (useMarketData.ts). A price of an older
 * bar changes nothing. The tick count of a bar that was read stays as the Query API counted it, since the price may be
 * one of the ticks counted. Returns the same array when nothing changes.
 */
export function withLatestPrice(
  bars: readonly PriceBar[],
  price: InstrumentPrice | undefined,
  interval: BarInterval,
): readonly PriceBar[] {
  const last = bars.at(-1);
  if (!last || price?.priceType !== 'LAST') return bars;

  const barNumber = toBarNumber(price.eventTimeUtc, interval);
  const lastNumber = toBarNumber(last.startUtc, interval);
  if (barNumber < lastNumber) return bars;
  if (barNumber > lastNumber) return [...bars, startBar(price, barNumber, interval)];

  const knownKind = last.sourceKinds.includes(price.sourceKind);
  if (knownKind && last.close === price.price && last.low <= price.price && price.price <= last.high) return bars;

  const merged: PriceBar = {
    ...last,
    high: Math.max(last.high, price.price),
    low: Math.min(last.low, price.price),
    close: price.price,
    sourceKinds: knownKind
      ? last.sourceKinds
      : // never empty: the kind of the price is one of the kinds kept
        (sourceKindOrder.filter(
          (kind) => kind === price.sourceKind || last.sourceKinds.includes(kind),
        ) as PriceBar['sourceKinds']),
  };
  return [...bars.slice(0, -1), merged];
}

/** The bar that one price starts. */
function startBar(price: InstrumentPrice, barNumber: number, interval: BarInterval): PriceBar {
  return {
    startUtc: new Date(barNumber * minutesPerBar[interval] * millisecondsPerMinute).toISOString(),
    open: price.price,
    high: price.price,
    low: price.price,
    close: price.price,
    tickCount: 1,
    currency: price.currency,
    unit: price.unit,
    sourceKinds: [price.sourceKind],
  };
}

/**
 * The bars that the chart holds together with the bars that were just read. The Query API is right about the time that
 * its bars cover, so they replace the bars held there. Older bars stay, so the chart doesn't lose its oldest bar each
 * time a new one starts, and so does a newer bar that a price started after the read. When the bars held end before the
 * ones read begin, bars may be missing between them, and only the bars read are kept.
 */
export function mergeBars(held: readonly PriceBar[], read: readonly PriceBar[]): readonly PriceBar[] {
  const firstRead = read.at(0);
  const lastRead = read.at(-1);
  const lastHeld = held.at(-1);
  if (!lastHeld) return read;
  if (!firstRead || !lastRead) return held;

  const readFrom = Date.parse(firstRead.startUtc);
  const readTo = Date.parse(lastRead.startUtc);
  if (Date.parse(lastHeld.startUtc) < readFrom) return read;

  return [
    ...held.filter((bar) => Date.parse(bar.startUtc) < readFrom),
    ...read,
    ...held.filter((bar) => Date.parse(bar.startUtc) > readTo),
  ];
}

/**
 * The bars that the chart holds together with the bars that a read since a time returned. The read holds every bar from
 * that time on, so all bars held before it stay, also when no bar lies between them and the read: an instrument that had
 * no ticks for a while has no bars there. Without a time, when the read may have left older bars out, this is mergeBars.
 */
export function mergeNewBars(
  held: readonly PriceBar[],
  read: readonly PriceBar[],
  since: number | null,
): readonly PriceBar[] {
  if (since === null) return mergeBars(held, read);

  const lastRead = read.at(-1);
  return [
    ...held.filter((bar) => Date.parse(bar.startUtc) < since),
    ...read,
    ...held.filter((bar) => Date.parse(bar.startUtc) > (lastRead ? Date.parse(lastRead.startUtc) : since)),
  ];
}

/** An item to draw in place, a candle or a point, and whether it is older than the newest one on the chart. */
export interface DataUpdate<T> {
  readonly item: T;
  readonly historical: boolean;
}

/**
 * The updates that turn the items shown into the next ones: items that changed, then items added at the end. The chart
 * keeps its zoom and scroll through them. Null when an item was added or dropped before the newest one shown, which
 * only new data for the whole series can draw.
 */
export function toDataUpdates<T extends { readonly time: UTCTimestamp }>(
  shown: readonly T[],
  next: readonly T[],
  isSame: (before: T, after: T) => boolean,
): readonly DataUpdate<T>[] | null {
  if (shown.length === 0 || next.length < shown.length) return null;
  if (shown.some((item, index) => next[index]?.time !== item.time)) return null;

  return next.flatMap((item, index) => {
    const before = shown[index];
    return before && isSame(before, item) ? [] : [{ item, historical: index < shown.length - 1 }];
  });
}

/** The updates that turn the candles shown into the next ones, or null when only new data can (toDataUpdates). */
export function toCandleUpdates(
  shown: readonly CandlestickData<UTCTimestamp>[],
  next: readonly CandlestickData<UTCTimestamp>[],
): readonly DataUpdate<CandlestickData<UTCTimestamp>>[] | null {
  return toDataUpdates(
    shown,
    next,
    (before, after) =>
      before.open === after.open &&
      before.high === after.high &&
      before.low === after.low &&
      before.close === after.close,
  );
}
