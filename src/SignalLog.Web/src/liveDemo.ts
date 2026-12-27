import type { SignallogDemoStatusV1 } from './contracts/demo-status-v1';
import { DemoApiError } from './demoApi';

const millisecondsPerSecond = 1000;

/** The milliseconds of a setting in seconds; a value that is not a positive number stops the page at once. */
export function readSeconds(name: string, value: string): number {
  const seconds = Number(value);
  if (!(seconds > 0 && Number.isFinite(seconds))) {
    throw new Error(`${name} must be a positive number of seconds, but it is '${value}'.`);
  }

  return seconds * millisecondsPerSecond;
}

/**
 * How often a visible tab whose visitor is active sends a heartbeat: VITE_HEARTBEAT_SECONDS in .env.
 * See https://alexeygane.github.io/signallog/adr/0024-public-demo-and-cost-guard/#demo-numbers.
 */
export const heartbeatIntervalMilliseconds = readSeconds(
  'VITE_HEARTBEAT_SECONDS',
  import.meta.env.VITE_HEARTBEAT_SECONDS,
);

/**
 * How often the page reads the prices while the demo runs and the tab is visible: VITE_PRICE_POLL_SECONDS in .env. This
 * is the one setting of how often the table and the chart update. When the demo does not run, the page does not poll.
 * See https://alexeygane.github.io/signallog/adr/0024-public-demo-and-cost-guard/#demo-numbers.
 */
export const pricePollMilliseconds = readSeconds('VITE_PRICE_POLL_SECONDS', import.meta.env.VITE_PRICE_POLL_SECONDS);

/**
 * How long after the end of the demo the page reads the prices for the last time: VITE_LAST_READ_DELAY_SECONDS in .env.
 * The replay adapter sends no tick after the end, so the last ones have been stored by then.
 * See https://alexeygane.github.io/signallog/adr/0024-public-demo-and-cost-guard/#demo-numbers.
 */
export const lastReadDelayMilliseconds = readSeconds(
  'VITE_LAST_READ_DELAY_SECONDS',
  import.meta.env.VITE_LAST_READ_DELAY_SECONDS,
);

/**
 * How long the first answer of the APIs is expected to take when the page opens: VITE_FIRST_ANSWER_SECONDS in .env.
 * See https://alexeygane.github.io/signallog/adr/0024-public-demo-and-cost-guard/#demo-numbers.
 */
export const firstAnswerMilliseconds = readSeconds(
  'VITE_FIRST_ANSWER_SECONDS',
  import.meta.env.VITE_FIRST_ANSWER_SECONDS,
);

/**
 * How long the first new price is expected to take after "Start live demo": VITE_FIRST_PRICE_SECONDS in .env.
 * See https://alexeygane.github.io/signallog/adr/0024-public-demo-and-cost-guard/#demo-numbers.
 */
export const firstPriceMilliseconds = readSeconds('VITE_FIRST_PRICE_SECONDS', import.meta.env.VITE_FIRST_PRICE_SECONDS);

/**
 * How long the page waits for the first answer before it shows the wait: VITE_WAIT_NOTICE_SECONDS in .env.
 * See https://alexeygane.github.io/signallog/adr/0024-public-demo-and-cost-guard/#demo-numbers.
 */
export const waitNoticeMilliseconds = readSeconds('VITE_WAIT_NOTICE_SECONDS', import.meta.env.VITE_WAIT_NOTICE_SECONDS);

/**
 * After how long without an answer, or without a new price while the demo runs, the event log says so:
 * VITE_PAUSE_NOTICE_SECONDS in .env.
 * See https://alexeygane.github.io/signallog/adr/0024-public-demo-and-cost-guard/#demo-numbers.
 */
export const pauseNoticeMilliseconds = readSeconds(
  'VITE_PAUSE_NOTICE_SECONDS',
  import.meta.env.VITE_PAUSE_NOTICE_SECONDS,
);

/** The whole number of a setting; a value that is not a positive whole number stops the page at once. */
export function readCount(name: string, value: string): number {
  const count = Number(value);
  if (!(Number.isInteger(count) && count > 0)) {
    throw new Error(`${name} must be a positive whole number, but it is '${value}'.`);
  }

  return count;
}

/**
 * How many lines the event log shows: VITE_LOG_LINES in .env.
 * See https://alexeygane.github.io/signallog/adr/0024-public-demo-and-cost-guard/#demo-numbers.
 */
export const logLines = readCount('VITE_LOG_LINES', import.meta.env.VITE_LOG_LINES);

/** The events that count as the visitor being active. */
export const activityEvents = ['pointermove', 'pointerdown', 'keydown', 'scroll', 'touchstart', 'wheel'] as const;

/** True while the demo runs at the moment now: the server says so and its lease has not ended yet. */
export function isRunning(status: SignallogDemoStatusV1, now: Date): boolean {
  return status.running && status.endsUtc !== null && Date.parse(status.endsUtc) > now.getTime();
}

/**
 * True when the visitor's last activity is longer ago than the idle time that the status gives: a visible tab whose
 * visitor has not moved the pointer, typed, scrolled or touched the page for so long stops sending heartbeats and
 * offers to resume (ADR 0024), so a forgotten tab does not keep the demo running. The idle time is a setting of the
 * API (Demo__IdleMinutes), so it changes without a build of the site.
 */
export function isIdle(lastActivity: Date, now: Date, idleAfterSeconds: number): boolean {
  return now.getTime() - lastActivity.getTime() > idleAfterSeconds * millisecondsPerSecond;
}

const secondsPerMinute = 60;

/** Whole minutes in a number of seconds, rounded down, for the quota left today. */
export function wholeMinutes(seconds: number): number {
  return Math.floor(seconds / secondsPerMinute);
}

/** The message that the page shows when a request of the live demo fails. */
export function describeDemoFailure(error: unknown): string {
  return error instanceof DemoApiError ? error.message : 'The live demo API could not be reached.';
}
