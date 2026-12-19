import { describe, expectTypeOf, it } from 'vitest';
import type { PriceBar } from './contracts/bars-v1';
import type { PriceTick } from './contracts/price-tick-v1';
import type { SourceKind } from './sourceKind';

// The checks run in the type check (npm run typecheck); at run time they do nothing
describe('SourceKind', () => {
  it('is the source kind of a price tick', () => {
    expectTypeOf<PriceTick['sourceKind']>().toEqualTypeOf<SourceKind>();
  });

  it('is the source kind of a bar', () => {
    expectTypeOf<PriceBar['sourceKinds'][number]>().toEqualTypeOf<SourceKind>();
  });
});
