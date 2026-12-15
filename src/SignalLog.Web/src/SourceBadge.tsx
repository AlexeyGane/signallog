import type { PriceTick } from './contracts/price-tick-v1';

/** LIVE for a licensed source, REPLAY for the generator: every price shows where it comes from (ADR 0015). */
export function SourceBadge({ kind }: { readonly kind: PriceTick['sourceKind'] }) {
  return <span className={`badge badge-${kind.toLowerCase()}`}>{kind}</span>;
}
