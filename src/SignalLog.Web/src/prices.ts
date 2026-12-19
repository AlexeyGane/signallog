import type { InstrumentPrice } from './contracts/latest-prices-v1';

/** One line of the price table: a key unique in the table and the price. */
export interface PriceRow {
  readonly key: string;
  readonly price: InstrumentPrice;
}

const secondsPerMinute = 60;
const secondsPerHour = 60 * secondsPerMinute;
const secondsPerDay = 24 * secondsPerHour;

/**
 * The rows to show: for each product, the prices of the instrument with the newest price, in the order of the Query
 * API (by instrument, then price type). The replay source writes only the contract that trades today, so a contract
 * that stopped trading keeps its last price in latest-prices but has an older price than the next one and drops out
 * (ADR 0025). This needs no calendar, and it works on frozen data too.
 */
export function toLatestRows(prices: readonly InstrumentPrice[]): PriceRow[] {
  const newestByProduct = new Map<string, InstrumentPrice>();
  for (const price of prices) {
    const product = toProductId(price.instrumentId);
    const newest = newestByProduct.get(product);
    if (!newest || Date.parse(price.eventTimeUtc) > Date.parse(newest.eventTimeUtc)) {
      newestByProduct.set(product, price);
    }
  }

  const shown = new Set([...newestByProduct.values()].map((price) => price.instrumentId));
  return prices
    .filter((price) => shown.has(price.instrumentId))
    .map((price) => ({ key: `${price.instrumentId} ${price.priceType}`, price }));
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
export function formatPrice({ price, currency, unit }: Pick<InstrumentPrice, 'price' | 'currency' | 'unit'>): string {
  return `${price} ${currency}/${unit}`;
}

/** The product of an instrument, {venueMic}.{productCode}: the instrument ID without its delivery period (ADR 0014). */
function toProductId(instrumentId: string): string {
  return instrumentId.split('.', 2).join('.');
}
