// Answers of the Query API for the tests: the samples of the contract, which the contract tests of the .NET projects
// validate against the schemas.
import bars from '../../../contracts/samples/query/bars/v1/valid-replay.json';
import latestPrices from '../../../contracts/samples/query/latest-prices/v1/valid-replay.json';
import type { SignallogQueryBarsV1 } from './contracts/bars-v1';
import type { SignallogQueryLatestPricesV1 } from './contracts/latest-prices-v1';

// A JSON import types "LAST" as string, not as the literal of the schema: the samples are valid by the tests above

/** The latest prices of TTF and Brent from the replay source. */
export const latestPricesSample = latestPrices as SignallogQueryLatestPricesV1;

/** Two one-minute bars of TTF from the replay source. */
export const barsSample = bars as SignallogQueryBarsV1;
