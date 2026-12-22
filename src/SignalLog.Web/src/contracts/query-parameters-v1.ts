// Generated from contracts/openapi/query-v1.json by scripts/generate-contracts.mjs; do not edit.
// Run: npm run contracts

/** The bar lengths that the bars of the Query API accept in the query parameter interval. */
export const barIntervals = ['1m', '5m', '15m'] as const;

/** One of the bar lengths of the Query API. */
export type BarInterval = (typeof barIntervals)[number];

/** The bar length when the request names none. */
export const defaultBarInterval: BarInterval = '1m';

/** The number of bars when the request names none. */
export const defaultBarLimit = 120;

/** The fewest bars one request may ask for. */
export const minBarLimit = 1;

/** The most bars one request may ask for. */
export const maxBarLimit = 500;

/** The most instruments one request for the bars of several instruments may name. */
export const maxBarInstruments = 4;
