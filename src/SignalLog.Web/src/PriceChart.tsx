import {
  CandlestickSeries,
  createChart,
  type CandlestickData,
  type IChartApi,
  type ISeriesApi,
  type UTCTimestamp,
} from 'lightweight-charts';
import { useEffect, useRef } from 'react';
import { toCandles, toCandleUpdates, toPricePrecision } from './bars';
import type { PriceBar } from './contracts/bars-v1';

/**
 * The bars of one instrument as candlesticks, drawn by Lightweight Charts (ADR 0022). The chart is made once, and its
 * candles are updated in place when the bars change, so it keeps the zoom and the scroll that the reader chose; the
 * chart itself moves on by one bar when a new bar starts and the newest one is in view. Times on its scale are in UTC,
 * as the chart shows a UTC timestamp. It fits all bars into view only when it first shows them: the page makes a new
 * chart for another instrument and another bar length.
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
    const updates = before && toCandleUpdates(before, candles);
    if (updates) {
      for (const { candle, historical } of updates) series.current.update(candle, historical);
      return;
    }

    // The first bars, or bars that can't be drawn in place, for example after the tab was hidden for a long time
    const scale = chart.current.timeScale();
    const range = before ? scale.getVisibleRange() : null;
    const position = scale.scrollPosition();
    const newestBefore = before?.at(-1)?.time;
    series.current.setData(candles);
    if (!before) {
      scale.fitContent();
    } else if (range && typeof range.to === 'number' && newestBefore !== undefined && range.to < newestBefore) {
      // The reader scrolled back from the newest bar: the same times stay in view
      scale.setVisibleRange(range);
    } else {
      // The newest bar was in view: it stays at the same distance from the right edge
      scale.scrollToPosition(position, false);
    }
  }, [bars]);

  return <div className="chart" ref={container} />;
}
