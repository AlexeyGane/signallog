import {
  CandlestickSeries,
  createChart,
  type CandlestickData,
  type IChartApi,
  type ISeriesApi,
  type UTCTimestamp,
} from 'lightweight-charts';
import { useEffect, useRef } from 'react';
import { changesOnlyLastCandle, toCandles, toPricePrecision } from './bars';
import type { PriceBar } from './contracts/bars-v1';

/**
 * The bars of one instrument as candlesticks, drawn by Lightweight Charts (ADR 0022). The chart is made once and
 * gets new data when the bars change; times on its scale are in UTC, as the chart shows a UTC timestamp. It fits all
 * bars into view only when it first shows them: the page makes a new chart for another instrument, another bar length
 * and Refresh, so the bars that the live demo changes keep the zoom and the scroll that the reader chose.
 */
export function PriceChart({ bars }: { readonly bars: readonly PriceBar[] }) {
  const container = useRef<HTMLDivElement>(null);
  const chart = useRef<IChartApi | null>(null);
  const series = useRef<ISeriesApi<'Candlestick'> | null>(null);
  const shown = useRef<CandlestickData<UTCTimestamp>[] | null>(null);

  useEffect(() => {
    if (!container.current) return;

    // autoSize follows the size of the container; timeVisible shows hours and minutes under one-minute bars;
    // lockVisibleTimeRangeOnResize keeps every bar in view when the container gets narrower, which otherwise pushes
    // the newest bars past the right edge and the price scale fits only the bars left in view
    const created = createChart(container.current, {
      autoSize: true,
      timeScale: { timeVisible: true, secondsVisible: false, lockVisibleTimeRangeOnResize: true },
    });
    chart.current = created;
    series.current = created.addSeries(CandlestickSeries);
    return () => {
      created.remove();
      chart.current = null;
      series.current = null;
      shown.current = null;
    };
  }, []);

  useEffect(() => {
    if (!chart.current || !series.current) return;

    // minMove is the step of the price scale: one unit of the last decimal shown
    const precision = toPricePrecision(bars);
    series.current.applyOptions({ priceFormat: { type: 'price', precision, minMove: 10 ** -precision } });
    const candles = toCandles(bars);
    const before = shown.current;
    shown.current = candles;
    const newest = candles.at(-1);
    if (before && newest && changesOnlyLastCandle(before, candles)) {
      series.current.update(newest);
      return;
    }

    const scale = chart.current.timeScale();
    const range = before ? scale.getVisibleRange() : null;
    const newestBefore = before?.at(-1)?.time;
    series.current.setData(candles);
    if (!before) {
      scale.fitContent();
    } else if (range && typeof range.to === 'number' && newestBefore !== undefined && range.to < newestBefore) {
      // The reader scrolled back from the newest bar: the same times stay in view
      scale.setVisibleRange(range);
    } else {
      // The newest bar was in view: it stays in view at the same zoom, also when a new bar starts
      scale.scrollToRealTime();
    }
  }, [bars]);

  return <div className="chart" ref={container} />;
}
