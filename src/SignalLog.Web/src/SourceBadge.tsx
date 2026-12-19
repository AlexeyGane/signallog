import type { SourceKind } from './sourceKind';

/** LIVE for a licensed source, REPLAY for the generator: every price shows where it comes from (ADR 0015). */
export function SourceBadge({ kind }: { readonly kind: SourceKind }) {
  return <span className={`badge badge-${kind.toLowerCase()}`}>{kind}</span>;
}
