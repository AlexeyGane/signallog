// Generated from contracts/schemas by scripts/generate-contracts.mjs; do not edit.
// Run: npm run contracts

/**
 * The answer of GET /v1/prices/latest of the Query API: the newest price of each type of each instrument, ordered by instrument and price type (ADR 0024). Unknown fields are allowed: additive changes keep the version, clients ignore what they do not know.
 */
export interface SignallogQueryLatestPricesV1 {
  prices: InstrumentPrice[];
  [k: string]: unknown;
}
export interface InstrumentPrice {
  /**
   * {venueMic}.{productCode}.{deliveryPeriodId} (ADR 0014).
   */
  instrumentId: string;
  priceType: 'LAST' | 'SETTLE' | 'BID' | 'ASK';
  /**
   * Price in currency per unit; a decimal in .NET, never a double (ADR 0012).
   */
  price: number;
  currency: string;
  unit: string;
  /**
   * The venue's timestamp of the price, UTC (ADR 0017); the age of the price counts from it (BR-PRICE-03).
   */
  eventTimeUtc: string;
  /**
   * LIVE from a licensed source, REPLAY from the generator (BR-PRICE-03).
   */
  sourceKind: 'LIVE' | 'REPLAY';
  [k: string]: unknown;
}
