import { mergeBars, toBarNumber, withLatestPrice } from './bars';
import type { PriceBar } from './contracts/bars-v1';
import type { InstrumentPrice } from './contracts/latest-prices-v1';
import { defaultBarInterval, type BarInterval } from './contracts/query-parameters-v1';
import type { Reading } from './load';
import { toLatestRows, type PriceRow } from './prices';

/** The instrument and the bar length whose chart is open. */
export interface BarSelection {
  readonly instrumentId: string;
  readonly interval: BarInterval;
}

/** What the page holds of the Query API: the latest prices, the open chart and its bars. */
export interface MarketData {
  readonly prices: Reading<readonly PriceRow[]>;
  readonly interval: BarInterval;
  /** The open chart, or null. A new object means another chart, whose bars start empty. */
  readonly selection: BarSelection | null;
  readonly bars: Reading<readonly PriceBar[]>;
  /** Goes up when a failed read of the bars should be made again. */
  readonly barsAttempt: number;
  /** True from a failed read of the bars until its retry starts, so the prices that arrive meanwhile start only one. */
  readonly barsRetryDue: boolean;
}

/** What changes the data of the page: an answer of the Query API or a choice of the visitor. */
export type MarketDataAction =
  | { readonly type: 'pricesRead'; readonly prices: readonly InstrumentPrice[] }
  | { readonly type: 'pricesFailed'; readonly message: string }
  | { readonly type: 'pricesRetried' }
  | { readonly type: 'instrumentSelected'; readonly instrumentId: string }
  | { readonly type: 'intervalSelected'; readonly interval: BarInterval }
  | { readonly type: 'barsRead'; readonly bars: readonly PriceBar[] }
  | { readonly type: 'barsFailed'; readonly message: string }
  | { readonly type: 'barsRetried' };

const unread: Reading<never> = { value: null, failure: null };

/** The data of the page before the first answer. */
export const initialMarketData: MarketData = {
  prices: unread,
  interval: defaultBarInterval,
  selection: null,
  bars: unread,
  barsAttempt: 0,
  barsRetryDue: false,
};

/**
 * The data of the page after an action. A failed read keeps the values that were read before it. Every answer with the
 * latest prices moves the newest bar of the open chart, so the table and the chart show the same price; the prices add
 * up in the bar, so a high or a low between two reads of the bars stays.
 */
export function reduceMarketData(data: MarketData, action: MarketDataAction): MarketData {
  switch (action.type) {
    case 'pricesRead': {
      const next = { ...data, prices: { value: toLatestRows(action.prices), failure: null } };
      // The poll that works again also makes a failed read of the bars again, once per failure: another retry would
      // cancel the one that is under way, and an answer slower than the timer would never arrive
      return withPriceInBars(data.barsRetryDue ? withBarsRetry(next) : next);
    }
    case 'pricesFailed':
      return { ...data, prices: { value: data.prices.value, failure: action.message } };
    case 'pricesRetried':
      return { ...data, prices: { value: data.prices.value, failure: null } };
    case 'instrumentSelected':
      if (data.selection?.instrumentId === action.instrumentId) return data;
      return {
        ...data,
        selection: { instrumentId: action.instrumentId, interval: data.interval },
        bars: unread,
        barsRetryDue: false,
      };
    case 'intervalSelected':
      return {
        ...data,
        interval: action.interval,
        selection: data.selection && { ...data.selection, interval: action.interval },
        bars: unread,
        barsRetryDue: false,
      };
    case 'barsRead':
      return withPriceInBars({
        ...data,
        bars: { value: mergeBars(data.bars.value ?? [], action.bars), failure: null },
        barsRetryDue: false,
      });
    case 'barsFailed':
      return { ...data, bars: { value: data.bars.value, failure: action.message }, barsRetryDue: true };
    case 'barsRetried':
      return withBarsRetry({ ...data, bars: { value: data.bars.value, failure: null } });
  }
}

/**
 * The number of the bar that holds the latest price of the open chart, or null without one. The bars are read again
 * when it changes: a new bar has started, so the one before it is closed.
 */
export function currentBarNumber(data: MarketData): number | null {
  const price = selectedPrice(data);
  return price && data.selection ? toBarNumber(price.eventTimeUtc, data.selection.interval) : null;
}

/** The latest last-trade price of the instrument whose chart is open; its bars are made of that price type. */
function selectedPrice({ prices, selection }: MarketData): InstrumentPrice | undefined {
  return prices.value
    ?.map((row) => row.price)
    .find((price) => price.instrumentId === selection?.instrumentId && price.priceType === 'LAST');
}

/** The data with a new attempt to read the bars, which starts the read (useMarketData.ts). */
function withBarsRetry(data: MarketData): MarketData {
  return { ...data, barsAttempt: data.barsAttempt + 1, barsRetryDue: false };
}

function withPriceInBars(data: MarketData): MarketData {
  if (!data.selection || !data.bars.value) return data;

  const bars = withLatestPrice(data.bars.value, selectedPrice(data), data.selection.interval);
  return bars === data.bars.value ? data : { ...data, bars: { ...data.bars, value: bars } };
}
