/** The date and the time to the minute of a moment in UTC: ["2026-12-17", "09:13"]. */
export function toUtcParts(time: Date): [date: string, time: string] {
  // toISOString gives "2026-12-17T09:13:00.000Z": characters 0 to 9 are the date, 11 to 15 the hours and minutes
  const iso = time.toISOString();
  return [iso.slice(0, 10), iso.slice(11, 16)];
}
