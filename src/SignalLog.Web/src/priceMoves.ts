import type { PriceRow } from './prices';

/** The first new price of the demo on this page: the change in percent counts from it. */
export interface BasePrice {
  readonly price: number;
  readonly eventTimeUtc: string;
}

/** How one price of the table has moved since the demo started on this page. */
export interface PriceMove {
  readonly price: number;
  readonly eventTimeUtc: string;

  /** Null until the first new price of the demo arrives. */
  readonly base: BasePrice | null;

  /** The way from the last different price on the page, or null before the price has changed. */
  readonly direction: 'up' | 'down' | null;
}

/** The moves of the prices by the key of their row. */
export type PriceMoves = Readonly<Record<string, PriceMove>>;

/**
 * The moves after an answer with the latest prices. The first answer after the start still holds prices of an earlier
 * demo, so it only says from when on a price is new: the first one with a later event time becomes the base, without a
 * direction, because the price before it belongs to another demo. The clock of the visitor plays no part. The page sees
 * the prices that it reads and not every tick, so the direction is the one from the previous price on the page; a price
 * that repeats keeps it.
 */
export function followPrices(moves: PriceMoves, rows: readonly PriceRow[]): PriceMoves {
  const next: Record<string, PriceMove> = { ...moves };
  for (const { key, price } of rows) {
    next[key] = toMove(moves[key], { price: price.price, eventTimeUtc: price.eventTimeUtc });
  }

  return next;
}

/** The change in percent since the first new price of the demo, or null before there is one. */
export function toChangeSinceStart(move: PriceMove | undefined): number | null {
  if (!move?.base || move.base.price === 0) return null;
  return (move.price / move.base.price - 1) * 100;
}

function toMove(known: PriceMove | undefined, price: BasePrice): PriceMove {
  if (!known) return { ...price, base: null, direction: null };
  if (Date.parse(price.eventTimeUtc) <= Date.parse(known.eventTimeUtc)) return known;
  if (!known.base) return { ...price, base: price, direction: null };
  if (price.price === known.price) return { ...known, eventTimeUtc: price.eventTimeUtc };
  return { ...price, base: known.base, direction: price.price > known.price ? 'up' : 'down' };
}
