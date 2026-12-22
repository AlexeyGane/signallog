import type { LineData, UTCTimestamp } from 'lightweight-charts';
import { minutesPerBar, toDataUpdates, toTime, type DataUpdate } from './bars';
import type { PriceBar } from './contracts/bars-v1';
import type { BarInterval } from './contracts/query-parameters-v1';
import { formatTimeSpan } from './utcTime';

const millisecondsPerSecond = 1000;
const millisecondsPerMinute = 60 * millisecondsPerSecond;

/** The colours of the lines by slot: distinct for colour-blind readers in this order. */
export const lineColors = ['#257de0', '#f47230', '#00b894', '#f2a600'] as const;

/** One line of the comparison. */
export interface ComparedLine {
  readonly instrumentId: string;
  readonly color: string;
  readonly bars: readonly PriceBar[];
}

/** A point of a line: the close of a bar at its start. */
export type LinePoint = LineData<UTCTimestamp>;

/** The closes of the bars as the points of a line, oldest first. */
export function toLinePoints(bars: readonly PriceBar[]): LinePoint[] {
  return bars.map((bar) => ({ time: toTime(bar), value: bar.close }));
}

/** The updates that turn the points shown into the next ones, or null when only new data can (toDataUpdates). */
export function toLineUpdates(
  shown: readonly LinePoint[],
  next: readonly LinePoint[],
): readonly DataUpdate<LinePoint>[] | null {
  return toDataUpdates(shown, next, (before, after) => before.value === after.value);
}

/**
 * The time range in which every line has points: from the latest first point to the newest point. The chart opens with
 * it, so all lines start at 0% at the same time. Null when the lines have no time in common, or no points.
 */
export function toCommonRange(
  lines: readonly (readonly LinePoint[])[],
): { readonly from: UTCTimestamp; readonly to: UTCTimestamp } | null {
  const drawn = lines.filter((points) => points.length > 0);
  const from = Math.max(...drawn.map((points) => points[0]?.time ?? 0));
  const ends = drawn.map((points) => points.at(-1)?.time ?? 0);
  if (drawn.length === 0 || from >= Math.min(...ends)) return null;
  return { from: from as UTCTimestamp, to: Math.max(...ends) as UTCTimestamp };
}

/** The times at the left and the right edge of the chart, in seconds since 1970 in UTC. */
export interface TimeRange {
  readonly from: number;
  readonly to: number;
}

/**
 * The change of a line in percent from its first to its last point in view, the number that the chart shows at the end
 * of the line on its percent scale. Without a range, of all its points; null without a point in view.
 */
export function toChangePercent(points: readonly LinePoint[], view: TimeRange | null): number | null {
  const inView = view ? points.filter(({ time }) => time >= view.from && time <= view.to) : points;
  const first = inView.at(0);
  const last = inView.at(-1);
  if (!first || !last || first.value === 0) return null;
  return (last.value / first.value - 1) * 100;
}

/** A change in percent with its sign and two decimals, as the scale of the chart shows them: "+0.42%". */
export function formatChange(percent: number): string {
  const text = percent.toFixed(2);
  if (text === '-0.00' || text === '0.00') return '0.00%';
  return percent > 0 ? `+${text}%` : `${text}%`;
}

/** The caption of the comparison: what the scale shows, the bar length and the time that the lines cover in UTC. */
export function describeLines(lines: readonly ComparedLine[], interval: BarInterval): string {
  const starts = lines.flatMap(({ bars }) => bars.map((bar) => Date.parse(bar.startUtc)));
  if (starts.length === 0) return 'No bars yet: the instruments have no ticks.';

  // A loop and not Math.min(...starts): the lines grow with each new bar, and a call takes only so many arguments
  const first = starts.reduce((oldest, start) => Math.min(oldest, start));
  const last = starts.reduce((newest, start) => Math.max(newest, start));
  const minutes = minutesPerBar[interval];
  const span = formatTimeSpan(new Date(first), new Date(last + minutes * millisecondsPerMinute));
  return `Change in percent since the left edge of the chart, from the closes of bars of ${minutes} min, ${span}`;
}
