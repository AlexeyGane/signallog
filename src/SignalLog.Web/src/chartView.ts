import type { IChartApi, UTCTimestamp } from 'lightweight-charts';

/**
 * Gives the chart new data for whole series and keeps what the reader sees: the same times when he scrolled back from
 * the newest bar, newestBefore, and otherwise the same distance of the newest bar from the right edge.
 */
export function replaceData(chart: IChartApi, newestBefore: UTCTimestamp, setData: () => void) {
  const scale = chart.timeScale();
  const range = scale.getVisibleRange();
  const position = scale.scrollPosition();
  setData();
  if (range && typeof range.to === 'number' && range.to < newestBefore) scale.setVisibleRange(range);
  else scale.scrollToPosition(position, false);
}
