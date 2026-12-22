import { minutesPerBar } from './bars';
import { barIntervals, type BarInterval } from './contracts/query-parameters-v1';

/** The props of the choice of the bar length. */
export interface IntervalSelectProps {
  readonly interval: BarInterval;
  readonly onChange: (interval: BarInterval) => void;
}

/** The choice of the bar length of a chart. */
export function IntervalSelect({ interval, onChange }: IntervalSelectProps) {
  return (
    <label>
      Bar length{' '}
      <select
        value={interval}
        onChange={(event) => {
          // The options are the intervals of the Query API, so the value is one of them
          onChange(event.target.value as BarInterval);
        }}
      >
        {barIntervals.map((option) => (
          <option key={option} value={option}>
            {minutesPerBar[option]} min
          </option>
        ))}
      </select>
    </label>
  );
}
