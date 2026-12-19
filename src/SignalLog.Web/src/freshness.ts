import type { InstrumentPrice } from './contracts/latest-prices-v1';

/**
 * How long a price stays fresh: 5 minutes, the provisional staleness threshold OPS-02 of ADR 0018. When even the
 * newest price is older, no source is sending ticks, and the page says that the prices are frozen.
 * See https://alexeygane.github.io/signallog/adr/0018-latency-and-freshness-targets/.
 */
export const freshForMilliseconds = 5 * 60 * 1000;

/** The time of the newest price, or null when there are no prices. */
export function newestEventTime(prices: readonly InstrumentPrice[]): Date | null {
  let newest: number | null = null;
  for (const price of prices) {
    const time = Date.parse(price.eventTimeUtc);
    if (newest === null || time > newest) newest = time;
  }

  return newest === null ? null : new Date(newest);
}

/** True when the newest price is older than the threshold of freshness at the moment now. */
export function isFrozen(newest: Date, now: Date): boolean {
  return now.getTime() - newest.getTime() > freshForMilliseconds;
}
