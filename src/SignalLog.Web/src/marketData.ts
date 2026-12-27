import { mergeBars, toBarNumber, withLatestPrice } from './bars';
import {
  startComparison,
  toComparedInstrument,
  toggleInstrument,
  withNewRequest,
  withPricesInSeries,
  withSeries,
  type ComparedInstrument,
  type Comparison,
  type SeriesRequest,
} from './comparison';
import type { BarSeries } from './contracts/bar-series-v1';
import type { PriceBar } from './contracts/bars-v1';
import type { InstrumentPrice } from './contracts/latest-prices-v1';
import { defaultBarInterval, type BarInterval } from './contracts/query-parameters-v1';
import type { Reading } from './load';
import { followPrices, type PriceMoves } from './priceMoves';
import { toLatestRows, type PriceRow } from './prices';

/** The instrument and the bar length of the chart of candles. */
export interface BarSelection {
  readonly instrumentId: string;
  readonly interval: BarInterval;
}

/** A read of the bars of the chart of candles; a new object starts it and cancels the one before. */
export interface BarsRequest extends BarSelection {
  /** The number of the bar of the latest price when the request was made, or null without a price. */
  readonly barNumber: number | null;
}

/**
 * What the page holds of the Query API: the latest prices and the open chart, which is the candles of one instrument
 * (selection) or the comparison of several, never both.
 */
export interface MarketData {
  readonly prices: Reading<readonly PriceRow[]>;
  /** How the prices have moved since the demo started on this page, or null before the first demo. */
  readonly moves: PriceMoves | null;
  readonly interval: BarInterval;
  /** The chart of candles, or null. A new object means another chart. */
  readonly selection: BarSelection | null;
  readonly bars: Reading<readonly PriceBar[]>;
  /** The read of the bars that the page makes or has made last, or null without a chart of candles. */
  readonly barsRequest: BarsRequest | null;
  /** True until the answer to the request arrives: a new bar that starts meanwhile is read after it. */
  readonly barsReading: boolean;
  /** The comparison of two or more instruments, or null. */
  readonly comparison: Comparison | null;
}

/** What changes the data of the page: an answer of the Query API or a choice of the visitor. */
export type MarketDataAction =
  | { readonly type: 'pricesRead'; readonly prices: readonly InstrumentPrice[] }
  | { readonly type: 'pricesFailed'; readonly message: string }
  | { readonly type: 'pricesRetried' }
  | { readonly type: 'demoStarted' }
  | { readonly type: 'instrumentSelected'; readonly instrumentId: string }
  | { readonly type: 'instrumentToggled'; readonly instrumentId: string }
  | { readonly type: 'intervalSelected'; readonly interval: BarInterval }
  | { readonly type: 'barsRead'; readonly bars: readonly PriceBar[] }
  | { readonly type: 'barsFailed'; readonly message: string }
  | { readonly type: 'barsRetried' }
  | { readonly type: 'seriesRead'; readonly request: SeriesRequest; readonly series: readonly BarSeries[] }
  | { readonly type: 'seriesFailed'; readonly request: SeriesRequest; readonly message: string };

const unread: Reading<never> = { value: null, failure: null };

/** The data of the page before the first answer. */
export const initialMarketData: MarketData = {
  prices: unread,
  moves: null,
  interval: defaultBarInterval,
  selection: null,
  bars: unread,
  barsRequest: null,
  barsReading: false,
  comparison: null,
};

/**
 * The data of the page after an action. A failed read keeps the values that were read before it. Every answer with the
 * latest prices moves the newest bar of the open chart, so the table and the chart show the same price; the prices add
 * up in the bar, so a high or a low between two reads of the bars stays.
 */
export function reduceMarketData(data: MarketData, action: MarketDataAction): MarketData {
  switch (action.type) {
    case 'pricesRead': {
      const rows = toLatestRows(action.prices);
      const comparison = data.comparison && withPricesInSeries(data.comparison, rows);
      const moves = data.moves && followPrices(data.moves, rows);
      const next = withPriceInBars({ ...data, prices: { value: rows, failure: null }, moves, comparison });
      // The poll that works again also makes a failed read of the bars again
      return next.bars.failure !== null && !next.barsReading ? withBarsRequest(next) : withDueBars(next);
    }
    case 'pricesFailed':
      return { ...data, prices: { value: data.prices.value, failure: action.message } };
    case 'pricesRetried':
      return { ...data, prices: { value: data.prices.value, failure: null } };
    case 'demoStarted':
      return { ...data, moves: {} };
    case 'instrumentSelected':
      if (data.selection?.instrumentId === action.instrumentId) return data;
      return withBarsRequest({
        ...data,
        selection: { instrumentId: action.instrumentId, interval: data.interval },
        bars: unread,
        comparison: null,
      });
    case 'instrumentToggled':
      return withInstruments(data, toggleInstrument(chartInstruments(data), action.instrumentId));
    case 'intervalSelected':
      return withBarsRequest({
        ...data,
        interval: action.interval,
        selection: data.selection && { ...data.selection, interval: action.interval },
        bars: unread,
        comparison:
          data.comparison &&
          startComparison(
            data.comparison.instruments.map((instrument) => ({ ...instrument, bars: null, readUntil: null })),
            action.interval,
            data.prices.value,
          ),
      });
    case 'barsRead':
      return withDueBars(
        withPriceInBars({
          ...data,
          bars: { value: mergeBars(data.bars.value ?? [], action.bars), failure: null },
          barsReading: false,
        }),
      );
    case 'barsFailed':
      return { ...data, bars: { value: data.bars.value, failure: action.message }, barsReading: false };
    case 'seriesRead':
      // An answer to a request that another one has replaced says nothing about the lines of now
      if (data.comparison?.request !== action.request) return data;
      return { ...data, comparison: withSeries(data.comparison, action.series, data.prices.value) };
    case 'seriesFailed':
      if (data.comparison?.request !== action.request) return data;
      return { ...data, comparison: { ...data.comparison, reading: false, failure: action.message } };
    case 'barsRetried':
      if (data.comparison) return { ...data, comparison: withNewRequest(data.comparison, data.prices.value) };
      return withBarsRequest({ ...data, bars: { value: data.bars.value, failure: null } });
  }
}

/**
 * The number of the bar that holds the latest price of the open chart, or null without one. The bars are read again
 * when it goes up: a new bar has started, so the one before it is closed.
 */
export function currentBarNumber(data: MarketData): number | null {
  const price = selectedPrice(data);
  return price && data.selection ? toBarNumber(price.eventTimeUtc, data.selection.interval) : null;
}

/** The instruments on the open chart, in the order in which they were added; none without a chart. */
export function chartInstrumentIds(data: MarketData): readonly string[] {
  return chartInstruments(data).map((instrument) => instrument.instrumentId);
}

function chartInstruments({ selection, bars, comparison }: MarketData): readonly ComparedInstrument[] {
  if (comparison) return comparison.instruments;
  if (!selection) return [];

  // After a failed read the newest bars are made of prices only, so a comparison reads them from scratch
  return [toComparedInstrument(selection.instrumentId, bars.failure === null ? bars.value : null)];
}

/** The data with a chart of the instruments: none, the candles of one, or the comparison of more. */
function withInstruments(data: MarketData, instruments: readonly ComparedInstrument[]): MarketData {
  const [first, second] = instruments;
  if (first && second) {
    if (data.comparison && instruments.length < data.comparison.instruments.length) {
      // One line less needs no read; one that is under way still serves the lines that stay
      return { ...data, comparison: { ...data.comparison, instruments } };
    }
    if (data.comparison?.instruments === instruments) return data;
    return {
      ...data,
      selection: null,
      bars: unread,
      barsRequest: null,
      barsReading: false,
      comparison: startComparison(instruments, data.interval, data.prices.value),
    };
  }
  return withBarsRequest({
    ...data,
    selection: first ? { instrumentId: first.instrumentId, interval: data.interval } : null,
    bars: { value: first?.bars ?? null, failure: null },
    comparison: null,
  });
}

/** The latest last-trade price of the instrument whose chart is open; its bars are made of that price type. */
function selectedPrice({ prices, selection }: MarketData): InstrumentPrice | undefined {
  return prices.value
    ?.map((row) => row.price)
    .find((price) => price.instrumentId === selection?.instrumentId && price.priceType === 'LAST');
}

/** The data with a new read of the bars of the chart of candles (useMarketData.ts), or with none without that chart. */
function withBarsRequest(data: MarketData): MarketData {
  if (!data.selection) return { ...data, barsRequest: null, barsReading: false };
  return { ...data, barsRequest: { ...data.selection, barNumber: currentBarNumber(data) }, barsReading: true };
}

/**
 * The data with a new read of the bars when a new bar has started since the last one was asked for. A read that is
 * under way is never replaced: an answer that takes longer than the rest of the minute would be cancelled again and
 * again. The new read follows after the answer.
 */
function withDueBars(data: MarketData): MarketData {
  if (!data.barsRequest || data.barsReading) return data;

  const barNumber = currentBarNumber(data);
  const known = data.barsRequest.barNumber;
  return barNumber !== null && (known === null || barNumber > known) ? withBarsRequest(data) : data;
}

function withPriceInBars(data: MarketData): MarketData {
  if (!data.selection || !data.bars.value) return data;

  const bars = withLatestPrice(data.bars.value, selectedPrice(data), data.selection.interval);
  return bars === data.bars.value ? data : { ...data, bars: { ...data.bars, value: bars } };
}
