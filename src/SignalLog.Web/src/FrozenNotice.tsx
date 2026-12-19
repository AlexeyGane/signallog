import { toUtcParts } from './utcTime';

/**
 * The notice that the prices are frozen: no source has sent a tick for a while, so the page shows the last ones. The
 * page can't tell why (the replay adapter is off between demos, or a part of the chain is down), so the notice says only
 * what it sees. The prices are synthetic (ADR 0011), and the notice says so, so that nobody takes them for market prices.
 */
export function FrozenNotice({ newest }: { readonly newest: Date }) {
  const [date, time] = toUtcParts(newest);
  return (
    <aside className="notice" role="note">
      <strong>The prices are frozen.</strong> They are synthetic prices from the replay adapter, not market prices. No
      source has sent a price since {date} {time} UTC.
    </aside>
  );
}
