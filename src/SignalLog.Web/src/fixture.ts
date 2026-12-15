// Prices for the page until the Query API serves them: the samples of the contract, which the contract tests of
// the .NET projects validate against the schema.
import replayLast from '../../../contracts/samples/price-tick/v1/valid-ttf-last.json';
import unknownFields from '../../../contracts/samples/price-tick/v1/valid-unknown-fields.json';
import type { SignallogPriceTickV1 } from './contracts/price-tick-v1';

// A JSON import types "1.0" as string, not as the literal of the schema: the samples are valid by the tests above
export const fixtureEvents = [replayLast, unknownFields] as SignallogPriceTickV1[];
