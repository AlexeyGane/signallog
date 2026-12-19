import type { InstrumentPrice } from './contracts/latest-prices-v1';

/**
 * Where a price comes from: LIVE from a licensed source, REPLAY from the generator (ADR 0015, BR-PRICE-03). One type
 * for the table, the source badge and the chart; sourceKind.test.ts checks that every contract names the same values.
 */
export type SourceKind = InstrumentPrice['sourceKind'];
