/** The date and the time to the minute of a moment in UTC: ["2026-12-17", "09:13"]. */
export function toUtcParts(time: Date): [date: string, time: string] {
  // toISOString gives "2026-12-17T09:13:00.000Z": characters 0 to 9 are the date, 11 to 15 the hours and minutes
  const iso = time.toISOString();
  return [iso.slice(0, 10), iso.slice(11, 16)];
}

/** The time of day to the second of a moment in UTC: "09:13:27". */
export function formatUtcTime(time: Date): string {
  // toISOString gives "2026-12-17T09:13:27.000Z": characters 11 to 18 are the hours, minutes and seconds
  return time.toISOString().slice(11, 19);
}

/** A time span in UTC: "2026-12-17 09:13 to 09:16 UTC"; the end has its date only when it is another day. */
export function formatTimeSpan(start: Date, end: Date): string {
  const [startDate, startTime] = toUtcParts(start);
  const [endDate, endTime] = toUtcParts(end);
  const until = endDate === startDate ? endTime : `${endDate} ${endTime}`;
  return `${startDate} ${startTime} to ${until} UTC`;
}
