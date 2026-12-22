import { ComparisonChart } from './ComparisonChart';
import type { Comparison } from './comparison';
import type { BarInterval } from './contracts/query-parameters-v1';
import { IntervalSelect } from './IntervalSelect';
import { describeLines, lineColors, type ComparedLine } from './lines';
import { ReadFailure } from './ReadFailure';

/** The props of the panel that compares instruments. */
export interface ComparisonPanelProps {
  readonly comparison: Comparison;
  readonly onIntervalChange: (interval: BarInterval) => void;

  /** Reads the bars again after a failed read, or null while the page does so by itself. */
  readonly onRetry: (() => void) | null;
}

/** The chart of two or more instruments, with the choice of the bar length and a caption of what it shows. */
export function ComparisonPanel({ comparison, onIntervalChange, onRetry }: ComparisonPanelProps) {
  const { instruments, interval, failure } = comparison;
  const lines: ComparedLine[] = instruments.flatMap(({ instrumentId, slot, bars }) =>
    bars ? [{ instrumentId, color: lineColors[slot] ?? lineColors[0], bars }] : [],
  );
  const loading = lines.length < instruments.length && failure === null;
  return (
    <section className="bars" aria-label="Comparison of instruments">
      <h2>Comparison</h2>
      <IntervalSelect interval={interval} onChange={onIntervalChange} />
      {loading && <p role="status">Loading the bars…</p>}
      {failure !== null && <ReadFailure message={failure} onRetry={onRetry} />}
      {lines.length > 0 && (
        <>
          <p className="caption">{describeLines(lines, interval)}</p>
          <ComparisonChart key={interval} lines={lines} />
        </>
      )}
    </section>
  );
}
