// Generated from contracts/schemas by scripts/generate-contracts.mjs; do not edit.
// Run: npm run contracts

/**
 * One price tick in a CloudEvents 1.0 envelope, JSON structured mode (ADR 0012). Unknown attributes and data fields are allowed: additive changes keep the version, consumers ignore what they do not know.
 */
export interface SignallogPriceTickV1 {
  specversion: '1.0';
  /**
   * UUID version 7, canonical lowercase string (ADR 0012); the Service Bus MessageId and the Cosmos DB id.
   */
  id: string;
  /**
   * The adapter that produced the event.
   */
  source: string;
  type: 'signallog.price.tick.v1';
  /**
   * When the adapter produced the event, UTC; equal to the timestamp in the id.
   */
  time: string;
  datacontenttype?: 'application/json';
  dataschema: 'https://raw.githubusercontent.com/AlexeyGane/signallog/main/contracts/schemas/price-tick/v1.json';
  /**
   * W3C trace context, CloudEvents distributed tracing extension (ADR 0007).
   */
  traceparent: string;
  data: PriceTick;
  [k: string]: unknown;
}
export interface PriceTick {
  /**
   * {venueMic}.{productCode}.{deliveryPeriodId} (ADR 0014); never a relative tenor or a continuous series.
   */
  instrumentId: string;
  /**
   * Price in currency per unit; a decimal in .NET, never a double (ADR 0012).
   */
  price: number;
  currency: string;
  unit: string;
  priceType: 'LAST' | 'SETTLE' | 'BID' | 'ASK';
  /**
   * The venue's timestamp of the price, UTC (ADR 0017).
   */
  eventTimeUtc: string;
  /**
   * LIVE from a licensed source, REPLAY from the generator (BR-PRICE-03).
   */
  sourceKind: 'LIVE' | 'REPLAY';
  [k: string]: unknown;
}
