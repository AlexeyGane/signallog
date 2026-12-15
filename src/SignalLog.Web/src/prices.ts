import type { PriceTick, SignallogPriceTickV1 } from './contracts/price-tick-v1';

/** One line of the price table: the tick data and when the event reached the UI. */
export interface PriceRow {
  readonly id: string;
  readonly tick: PriceTick;
}

const secondsPerMinute = 60;
const secondsPerHour = 60 * secondsPerMinute;
const secondsPerDay = 24 * secondsPerHour;

/** The rows to show: one per event, newest price first. */
export function toRows(events: readonly SignallogPriceTickV1[]): PriceRow[] {
  return events
    .map((event) => ({ id: event.id, tick: event.data }))
    .sort((left, right) => Date.parse(right.tick.eventTimeUtc) - Date.parse(left.tick.eventTimeUtc));
}

/** The age of a price at the moment now, in its largest whole unit: "12 s", "5 min", "3 h", "36 d" (ADR 0015). */
export function formatAge(eventTimeUtc: string, now: Date): string {
  const seconds = Math.max(0, Math.floor((now.getTime() - Date.parse(eventTimeUtc)) / 1000));
  if (seconds < secondsPerMinute) return `${seconds} s`;
  if (seconds < secondsPerHour) return `${Math.floor(seconds / secondsPerMinute)} min`;
  if (seconds < secondsPerDay) return `${Math.floor(seconds / secondsPerHour)} h`;
  return `${Math.floor(seconds / secondsPerDay)} d`;
}

/** The price with its currency and unit, for example "38.415 EUR/MWh". */
export function formatPrice(tick: PriceTick): string {
  return `${tick.price} ${tick.currency}/${tick.unit}`;
}
