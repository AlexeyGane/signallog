import type { InstrumentPrice } from './contracts/latest-prices-v1';
import { countDecimals } from './decimals';
import tickSizesByProduct from './tickSizes.json';

/** One line of the price table: a key unique in the table and the price. */
export interface PriceRow {
  readonly key: string;
  readonly price: InstrumentPrice;

  /** True for a contract that stopped trading: the table shows it only when the visitor asks for it. */
  readonly expired: boolean;
}

/**
 * The tick size of each product, in the currency and unit of its prices: the price steps of the contracts [ice-tfm]
 * [ice-brn], the same as in the replay source. ReplayOptionsTests.cs fails when the two lists differ.
 * [ice-tfm] https://www.ice.com/products/27996665/Dutch-TTF-Gas-Futures
 * [ice-brn] https://www.ice.com/products/219/Brent-Crude-Futures
 */
const tickSizes: Readonly<Record<string, number>> = tickSizesByProduct;

const secondsPerMinute = 60;
const secondsPerHour = 60 * secondsPerMinute;
const secondsPerDay = 24 * secondsPerHour;

/**
 * The rows of the table, in the order of the Query API (by instrument, then price type). The replay source writes only
 * the front month, so the latest delivery month of a product is the contract that trades today, and the earlier months
 * are marked as expired (ADR 0025). The time of a price takes no part: a test tick can give a contract that stopped
 * trading the newest price of its product. This needs no calendar, and it works on frozen data too. A source that
 * writes several months at once needs another rule.
 */
export function toLatestRows(prices: readonly InstrumentPrice[]): PriceRow[] {
  const latestMonths = new Map<string, string>();
  for (const { instrumentId } of prices) {
    const { product, month } = toProductAndMonth(instrumentId);
    // The form YYYY-MM sorts as text in the order of time
    if (month && month > (latestMonths.get(product) ?? '')) {
      latestMonths.set(product, month);
    }
  }

  return prices.map((price) => {
    const { product, month } = toProductAndMonth(price.instrumentId);
    return {
      key: `${price.instrumentId} ${price.priceType}`,
      price,
      expired: month !== undefined && month !== latestMonths.get(product),
    };
  });
}

/** The age of a price at the moment now, in its largest whole unit: "12 s", "5 min", "3 h", "36 d" (ADR 0015). */
export function formatAge(eventTimeUtc: string, now: Date): string {
  const seconds = Math.max(0, Math.floor((now.getTime() - Date.parse(eventTimeUtc)) / 1000));
  if (seconds < secondsPerMinute) return `${seconds} s`;
  if (seconds < secondsPerHour) return `${Math.floor(seconds / secondsPerMinute)} min`;
  if (seconds < secondsPerDay) return `${Math.floor(seconds / secondsPerHour)} h`;
  return `${Math.floor(seconds / secondsPerDay)} d`;
}

/**
 * The price with its currency and unit, for example "38.410 EUR/MWh". It always has the decimals of the tick size of
 * its product, so its length does not change from tick to tick. A product without a tick size here keeps the decimals
 * that the price came with.
 */
export function formatPrice({ instrumentId, price, currency, unit }: InstrumentPrice): string {
  const tickSize = tickSizes[toProductAndMonth(instrumentId).product];
  const text = tickSize === undefined ? String(price) : price.toFixed(countDecimals(tickSize));
  return `${text} ${currency}/${unit}`;
}

/**
 * The parts of an instrument ID, {venueMic}.{productCode}.{deliveryPeriodId} (ADR 0014): the product, and the delivery
 * month if the period is a month. Other periods, such as a quarter, are not compared, so they are never marked.
 */
function toProductAndMonth(instrumentId: string): { readonly product: string; readonly month: string | undefined } {
  const [venue = '', code = '', period = ''] = instrumentId.split('.');
  return { product: `${venue}.${code}`, month: /^\d{4}-\d{2}$/.test(period) ? period : undefined };
}
