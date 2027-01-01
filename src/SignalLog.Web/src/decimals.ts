/**
 * The number of decimals of a price or of a tick size: 3 for 38.415 and 0.005. JavaScript writes a JSON number with the
 * fewest digits that read back as the same number; prices and tick sizes of SignalLog are never small enough for the
 * exponent form.
 */
export function countDecimals(value: number): number {
  return String(value).split('.')[1]?.length ?? 0;
}
