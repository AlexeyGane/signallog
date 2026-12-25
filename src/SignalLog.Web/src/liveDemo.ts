import type { SignallogDemoStatusV1 } from './contracts/demo-status-v1';
import { DemoApiError } from './demoApi';

/**
 * How often a visible tab whose visitor is active sends a heartbeat: once a minute (ADR 0024), well inside the
 * heartbeat window of 3 minutes after which the server ends the lease.
 * See https://alexeygane.github.io/signallog/adr/0024-public-demo-and-cost-guard/.
 */
export const heartbeatIntervalMilliseconds = 60 * 1000;

/**
 * How often the page reads the prices while the demo runs and the tab is visible: every 2 seconds. This is the one
 * setting of how often the table and the chart update. The replay adapter sends several ticks a second, so a price
 * waits 1 second on average for the next read. When the demo does not run, the page does not poll (ADR 0024).
 */
export const pricePollMilliseconds = 2 * 1000;

/**
 * How long after the end of the demo the page reads the prices for the last time: 10 seconds. The replay adapter sends
 * no tick after the end, so the last ones have been stored by then.
 */
export const lastReadDelayMilliseconds = 10 * 1000;

/** The events that count as the visitor being active. */
export const activityEvents = ['pointermove', 'pointerdown', 'keydown', 'scroll', 'touchstart', 'wheel'] as const;

/** True while the demo runs at the moment now: the server says so and its lease has not ended yet. */
export function isRunning(status: SignallogDemoStatusV1, now: Date): boolean {
  return status.running && status.endsUtc !== null && Date.parse(status.endsUtc) > now.getTime();
}

const millisecondsPerSecond = 1000;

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
