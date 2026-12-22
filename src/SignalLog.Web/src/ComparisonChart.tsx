import {
  createChart,
  LineSeries,
  PriceScaleMode,
  type IChartApi,
  type ISeriesApi,
  type Time,
  type UTCTimestamp,
} from 'lightweight-charts';
import { useEffect, useRef, useState } from 'react';
import { replaceData } from './chartView';
import {
  formatChange,
  toChangePercent,
  toCommonRange,
  toLinePoints,
  toLineUpdates,
  type ComparedLine,
  type LinePoint,
  type TimeRange,
} from './lines';

/** A line on the chart and the points that it shows. */
interface DrawnLine {
  readonly series: ISeriesApi<'Line'>;
  points: readonly LinePoint[];
}

/**
 * The closes of several instruments as lines in percent, drawn by Lightweight Charts (ADR 0022). The scale of the
 * library in the mode Percentage takes the first point of each line in view as 0%, so prices in different currencies
 * and units share one scale, and the base follows the zoom and the scroll. IndexedTo100 has the same base and shows
 * 100.42 where this mode shows 0.42%, the change itself. The lines are updated in place, as the candles are
 * (PriceChart.tsx); the view is set only when an instrument is added or removed.
 */
export function ComparisonChart({ lines }: { readonly lines: readonly ComparedLine[] }) {
  const container = useRef<HTMLDivElement>(null);
  const chart = useRef<IChartApi | null>(null);
  const drawn = useRef(new Map<string, DrawnLine>());
  const [view, setView] = useState<TimeRange | null>(null);

  useEffect(() => {
    if (!container.current) return;

    // The options of the time scale are those of the candles (PriceChart.tsx)
    const created = createChart(container.current, {
      autoSize: true,
      rightPriceScale: { mode: PriceScaleMode.Percentage },
      timeScale: { timeVisible: true, secondsVisible: false, lockVisibleTimeRangeOnResize: true },
    });
    const lineByInstrument = drawn.current;
    const followView = (range: { readonly from: Time; readonly to: Time } | null) => {
      // The times of the chart are numbers, as toLinePoints gives them
      const isNumeric = typeof range?.from === 'number' && typeof range.to === 'number';
      setView(isNumeric ? { from: range.from, to: range.to } : null);
    };
    created.timeScale().subscribeVisibleTimeRangeChange(followView);
    chart.current = created;
    return () => {
      created.timeScale().unsubscribeVisibleTimeRangeChange(followView);
      created.remove();
      chart.current = null;
      lineByInstrument.clear();
    };
  }, []);

  useEffect(() => {
    const current = chart.current;
    if (!current) return;

    const lineByInstrument = drawn.current;
    let instrumentsChanged = false;
    for (const [instrumentId, { series }] of lineByInstrument) {
      if (lines.some((line) => line.instrumentId === instrumentId)) continue;
      current.removeSeries(series);
      lineByInstrument.delete(instrumentId);
      instrumentsChanged = true;
    }

    const times = [...lineByInstrument.values()].flatMap(({ points }) => points.slice(-1).map((point) => point.time));
    const newestBefore = Math.max(...times) as UTCTimestamp;
    const replaced: (() => void)[] = [];
    for (const { instrumentId, color, bars } of lines) {
      const points = toLinePoints(bars);
      const line = lineByInstrument.get(instrumentId);
      if (!line) {
        // The dashed line of the last price would add a horizontal line for each instrument; its label stays
        const series = current.addSeries(LineSeries, { color, lineWidth: 2, priceLineVisible: false });
        series.setData(points);
        lineByInstrument.set(instrumentId, { series, points });
        instrumentsChanged = true;
        continue;
      }
      if (line.points.length === 0 && points.length > 0) {
        // The first points of an instrument that had no ticks when it was added
        line.series.setData(points);
        line.points = points;
        instrumentsChanged = true;
        continue;
      }

      const updates = toLineUpdates(line.points, points);
      line.points = points;
      if (updates) for (const { item, historical } of updates) line.series.update(item, historical);
      else {
        replaced.push(() => {
          line.series.setData(points);
        });
      }
    }

    if (replaced.length > 0) {
      replaceData(current, newestBefore, () => {
        for (const setData of replaced) setData();
      });
    }
    if (instrumentsChanged) {
      const common = toCommonRange([...lineByInstrument.values()].map(({ points }) => points));
      if (common) current.timeScale().setVisibleRange(common);
      else current.timeScale().fitContent();
    }
  }, [lines]);

  return (
    <>
      <ul className="legend" aria-label="Lines of the chart">
        {lines.map(({ instrumentId, color, bars }) => {
          const change = toChangePercent(toLinePoints(bars), view);
          return (
            <li key={instrumentId}>
              <span className="swatch" style={{ background: color }} aria-hidden="true" />
              {instrumentId} <span className="number">{change === null ? 'no bars' : formatChange(change)}</span>
            </li>
          );
        })}
      </ul>
      <div className="chart" ref={container} />
    </>
  );
}
