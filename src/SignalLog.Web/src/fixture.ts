// Answers of the Query API and the live demo API for the tests: the samples of the contract, which the contract tests of the .NET projects
// validate against the schemas.
import barSeries from '../../../contracts/samples/query/bar-series/v1/valid-replay.json';
import bars from '../../../contracts/samples/query/bars/v1/valid-replay.json';
import demoSpent from '../../../contracts/samples/demo/status/v1/valid-spent.json';
import latestPrices from '../../../contracts/samples/query/latest-prices/v1/valid-replay.json';
import type { SignallogQueryBarSeriesV1 } from './contracts/bar-series-v1';
import type { SignallogQueryBarsV1 } from './contracts/bars-v1';
import type { SignallogDemoStatusV1 } from './contracts/demo-status-v1';
import type { SignallogQueryLatestPricesV1 } from './contracts/latest-prices-v1';

// A JSON import types "LAST" as string, not as the literal of the schema: the samples are valid by the tests above

/** The latest prices of TTF and Brent from the replay source. */
export const latestPricesSample = latestPrices as SignallogQueryLatestPricesV1;

/** Two one-minute bars of TTF from the replay source. */
export const barsSample = bars as SignallogQueryBarsV1;

/** Two one-minute bars of TTF and of Brent from the replay source. */
export const barSeriesSample = barSeries as SignallogQueryBarSeriesV1;

/** The live demo after the quota of the day is spent. */
export const demoSpentSample = demoSpent as SignallogDemoStatusV1;
