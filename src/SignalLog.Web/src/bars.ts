import type { CandlestickData, UTCTimestamp } from 'lightweight-charts';
import type { PriceBar } from './contracts/bars-v1';
import type { BarInterval } from './contracts/query-parameters-v1';

const millisecondsPerSecond = 1000;
const millisecondsPerMinute = 60 * millisecondsPerSecond;

/** The length of a bar of each interval of the Query API, in minutes. */
export const minutesPerBar: Readonly<Record<BarInterval, number>> = { '1m': 1, '5m': 5, '15m': 15 };

/**
 * The bars as candlesticks for Lightweight Charts, oldest first, as the Query API orders them. The time of a candle
 * is the start of its bar in whole seconds since 1970 in UTC, the form that the chart takes for a time with minutes.
 */
export function toCandles(bars: readonly PriceBar[]): CandlestickData<UTCTimestamp>[] {
  return bars.map((bar) => ({
    time: (Date.parse(bar.startUtc) / millisecondsPerSecond) as UTCTimestamp,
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
  const [startDate, startTime] = toUtcParts(new Date(first.startUtc));
  const [endDate, endTime] = toUtcParts(end);
  const until = endDate === startDate ? endTime : `${endDate} ${endTime}`;
  return `Last ${count} of ${minutes} min with ticks, ${startDate} ${startTime} to ${until} UTC`;
}

/** The date and the time to the minute of a moment in UTC: ["2026-12-17", "09:13"]. */
function toUtcParts(time: Date): [date: string, time: string] {
  // toISOString gives "2026-12-17T09:13:00.000Z": characters 0 to 9 are the date, 11 to 15 the hours and minutes
  const iso = time.toISOString();
  return [iso.slice(0, 10), iso.slice(11, 16)];
}
