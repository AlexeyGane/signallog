import { describeBars, minutesPerBar } from './bars';
import type { PriceBar } from './contracts/bars-v1';
import { barIntervals, type BarInterval } from './contracts/query-parameters-v1';
import type { Reading } from './load';
import { PriceChart } from './PriceChart';
import { ReadFailure } from './ReadFailure';

/** The props of the panel of bars. */
export interface BarsPanelProps {
  readonly instrumentId: string;
  readonly interval: BarInterval;
  readonly bars: Reading<readonly PriceBar[]>;
  readonly onIntervalChange: (interval: BarInterval) => void;

  /** Reads the bars again after a failed read, or null while the page does so by itself. */
  readonly onRetry: (() => void) | null;
}

/** The chart of the selected instrument, with the choice of the bar length and a caption of what it shows. */
export function BarsPanel({ instrumentId, interval, bars, onIntervalChange, onRetry }: BarsPanelProps) {
  return (
    <section className="bars" aria-label={`Bars of ${instrumentId}`}>
      <h2>{instrumentId}</h2>
      <label>
        Bar length{' '}
        <select
          value={interval}
          onChange={(event) => {
            // The options are the intervals of the Query API, so the value is one of them
            onIntervalChange(event.target.value as BarInterval);
          }}
        >
          {barIntervals.map((option) => (
            <option key={option} value={option}>
              {minutesPerBar[option]} min
            </option>
          ))}
        </select>
      </label>
      {bars.value === null && bars.failure === null && <p role="status">Loading the bars…</p>}
      {bars.failure !== null && <ReadFailure message={bars.failure} onRetry={onRetry} />}
      {bars.value !== null && (
        <>
          <p className="caption">{describeBars(bars.value, interval)}</p>
          {bars.value.length > 0 && <PriceChart key={`${instrumentId} ${interval}`} bars={bars.value} />}
        </>
      )}
    </section>
  );
}
