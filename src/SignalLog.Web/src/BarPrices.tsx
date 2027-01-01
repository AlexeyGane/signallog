import type { PriceBar } from './contracts/bars-v1';
import { toUtcParts } from './utcTime';

/** The props of the line with the prices of a bar. */
export interface BarPricesProps {
  readonly bar: PriceBar;

  /** The number of decimals, the same as on the price scale of the chart. */
  readonly precision: number;
}

/** The time and the prices of one bar in a line above the chart, with their currency and unit. */
export function BarPrices({ bar, precision }: BarPricesProps) {
  const [date, time] = toUtcParts(new Date(bar.startUtc));
  return (
    <p className="bar-prices">
      <span>
        {date} {time} UTC
      </span>
      <span>Open {bar.open.toFixed(precision)}</span>
      <span>High {bar.high.toFixed(precision)}</span>
      <span>Low {bar.low.toFixed(precision)}</span>
      <span>Close {bar.close.toFixed(precision)}</span>
      <span>
        {bar.currency}/{bar.unit}
      </span>
    </p>
  );
}
