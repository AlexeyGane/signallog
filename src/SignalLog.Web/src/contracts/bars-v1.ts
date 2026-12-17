// Generated from contracts/schemas by scripts/generate-contracts.mjs; do not edit.
// Run: npm run contracts

/**
 * The answer of GET /v1/instruments/{instrumentId}/bars of the Query API: OHLC bars of the last-trade prices of one instrument, the newest intervals that have ticks, oldest first (ADR 0024). An instrument without ticks has no bars. Unknown fields are allowed: additive changes keep the version, clients ignore what they do not know.
 */
export interface SignallogQueryBarsV1 {
  /**
   * {venueMic}.{productCode}.{deliveryPeriodId} (ADR 0014).
   */
  instrumentId: string;
  /**
   * The kind of price the bars are made of: the last trade.
   */
  priceType: 'LAST';
  /**
   * The length of a bar: one, five or fifteen minutes.
   */
  interval: '1m' | '5m' | '15m';
  bars: PriceBar[];
  [k: string]: unknown;
}
export interface PriceBar {
  /**
   * The start of the interval in UTC, a whole multiple of its length since midnight (ADR 0017); the bar holds the ticks from this time up to the start of the next.
   */
  startUtc: string;
  /**
   * The price of the first tick by venue time and event id (ADR 0008); prices are in currency per unit, a decimal in .NET, never a double (ADR 0012).
   */
  open: number;
  high: number;
  low: number;
  /**
   * The price of the last tick by venue time and event id (ADR 0008).
   */
  close: number;
  tickCount: number;
  currency: string;
  unit: string;
  /**
   * The sources of the ticks of the bar, LIVE and REPLAY in this order (BR-PRICE-03).
   *
   * @minItems 1
   */
  sourceKinds: ['LIVE' | 'REPLAY', ...('LIVE' | 'REPLAY')[]];
  [k: string]: unknown;
}
