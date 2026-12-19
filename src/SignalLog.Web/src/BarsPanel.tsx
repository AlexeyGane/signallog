import { describeBars, minutesPerBar } from './bars';
import type { PriceBar } from './contracts/bars-v1';
import { barIntervals, type BarInterval } from './contracts/query-parameters-v1';
import type { Load } from './load';
import { PriceChart } from './PriceChart';

/** The props of the panel of bars. */
export interface BarsPanelProps {
  readonly instrumentId: string;
  readonly interval: BarInterval;
  readonly bars: Load<readonly PriceBar[]>;
  readonly onIntervalChange: (interval: BarInterval) => void;
}

/** The chart of the selected instrument, with the choice of the bar length and a caption of what it shows. */
export function BarsPanel({ instrumentId, interval, bars, onIntervalChange }: BarsPanelProps) {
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
      {bars.status === 'loading' && <p role="status">Loading the bars…</p>}
      {bars.status === 'failed' && <p role="alert">{bars.message}</p>}
      {bars.status === 'loaded' && (
        <>
          <p className="caption">{describeBars(bars.value, interval)}</p>
          {bars.value.length > 0 && <PriceChart bars={bars.value} />}
        </>
      )}
    </section>
  );
}
