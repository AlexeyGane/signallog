import { CandlestickSeries, createChart, type IChartApi, type ISeriesApi } from 'lightweight-charts';
import { useEffect, useRef } from 'react';
import { toCandles, toPricePrecision } from './bars';
import type { PriceBar } from './contracts/bars-v1';

/**
 * The bars of one instrument as candlesticks, drawn by Lightweight Charts (ADR 0022). The chart is made once and
 * gets new data when the bars change; times on its scale are in UTC, as the chart shows a UTC timestamp.
 */
export function PriceChart({ bars }: { readonly bars: readonly PriceBar[] }) {
  const container = useRef<HTMLDivElement>(null);
  const chart = useRef<IChartApi | null>(null);
  const series = useRef<ISeriesApi<'Candlestick'> | null>(null);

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
    };
  }, []);

  useEffect(() => {
    if (!series.current) return;

    // minMove is the step of the price scale: one unit of the last decimal shown
    const precision = toPricePrecision(bars);
    series.current.applyOptions({ priceFormat: { type: 'price', precision, minMove: 10 ** -precision } });
    series.current.setData(toCandles(bars));
    chart.current?.timeScale().fitContent();
  }, [bars]);

  return <div className="chart" ref={container} />;
}
