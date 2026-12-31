import { DemoApiError } from './demoApi';
import {
  firstAnswerMilliseconds,
  firstPriceMilliseconds,
  logLines,
  pauseNoticeMilliseconds,
  pricePollMilliseconds,
} from './liveDemo';
import { QueryApiError, readTimeoutMilliseconds } from './queryApi';

const millisecondsPerSecond = 1000;

/** One line of the event log. */
export interface LogEntry {
  readonly id: number;

  /** When it happened, in milliseconds since 1970 in UTC, by the clock of the visitor. */
  readonly at: number;

  /** What happened, for a visitor who is not an engineer. */
  readonly text: string;

  /** The same for an engineer, shown on request. */
  readonly detail: string;
}

/** The wait for the first new price of the demo. */
export interface PriceWait {
  readonly since: number;

  /** True when the demo ran before the visitor started it here: the page cannot say when it woke up. */
  readonly joined: boolean;

  /** True once the event log has said that the first price takes longer than usual. */
  readonly late: boolean;

  /** True when the tab was hidden during the wait: the page read nothing then, so its length means nothing. */
  readonly interrupted: boolean;
}

/** What the page has seen of the demo: the event log, and what it needs to write the next line. */
export interface DemoTimeline {
  /** The newest line first, at most logLines. */
  readonly entries: readonly LogEntry[];
  readonly nextId: number;
  readonly running: boolean;
  readonly visible: boolean;
  readonly wait: PriceWait | null;

  /** True from the first new price of the demo until the demo stops. */
  readonly live: boolean;

  /** The newest event time that the page has read since the demo started, or null before the first answer. */
  readonly newest: number | null;

  /** When a new price arrived last, by the clock of the visitor. */
  readonly newPriceAt: number;

  /** True once the event log has said that no new prices arrive. */
  readonly paused: boolean;

  /** When the read of the prices that is under way started, or null without one. */
  readonly readSince: number | null;

  /** True from the first answer with prices: only the first one may have to wait for the start of the service. */
  readonly answered: boolean;

  /** True once the event log has said that this read is slow. */
  readonly slow: boolean;

  /** True while the last read of the prices has failed. */
  readonly failing: boolean;
}

/** What the page reports to the event log. Each event carries its time, so the reducer stays a pure function. */
export type TimelineEvent = { readonly at: number } & (
  | { readonly type: 'startRequested' }
  | { readonly type: 'startAnswered'; readonly running: boolean }
  | { readonly type: 'startFailed'; readonly outcome: string }
  | { readonly type: 'watchChanged'; readonly running: boolean; readonly visible: boolean }
  | { readonly type: 'priceReadStarted' }
  | { readonly type: 'pricesRead'; readonly newest: number | null }
  | { readonly type: 'priceReadRepeated'; readonly outcome: string }
  | { readonly type: 'priceReadFailed'; readonly outcome: string }
  | { readonly type: 'clockTicked' }
);

/** Reports an event to the event log. */
export type ReportEvent = (event: TimelineEvent) => void;

/** The timeline of the page before anything has happened. */
export const initialTimeline: DemoTimeline = {
  entries: [],
  nextId: 0,
  running: false,
  visible: true,
  wait: null,
  live: false,
  newest: null,
  newPriceAt: 0,
  paused: false,
  readSince: null,
  answered: false,
  slow: false,
  failing: false,
};

const priceRead = 'Query API: GET /prices/latest';
const demoStart = 'Live demo API: POST /start';

/** How a request ended, for the details of the event log: its HTTP status code, or that no answer came. */
export function describeOutcome(error: unknown): string {
  return error instanceof QueryApiError || error instanceof DemoApiError ? `HTTP ${error.status}` : 'no answer';
}

/**
 * The timeline after an event. The page writes the event log from what it sees anyway: the answers to its reads, their
 * times and its own clock. It makes no request for the log, and it says only what it sees: it can't tell why an answer
 * is slow or why no new price arrives.
 */
export function reduceTimeline(timeline: DemoTimeline, event: TimelineEvent): DemoTimeline {
  const { at } = event;
  switch (event.type) {
    case 'startRequested':
      // The button also resumes a demo that runs
      if (timeline.running) return timeline;
      return withEntry(
        { ...timeline, wait: { since: at, joined: false, late: false, interrupted: false } },
        at,
        'You started the live demo.',
        demoStart,
      );
    case 'startAnswered':
      if (event.running) return timeline;
      return withEntry({ ...timeline, wait: null }, at, 'The live demo did not start.', `${demoStart}: refused`);
    case 'startFailed':
      return withEntry(
        { ...timeline, wait: null },
        at,
        'The live demo could not be started.',
        `${demoStart}: ${event.outcome}`,
      );
    case 'watchChanged':
      return withWatch(timeline, at, event.running, event.visible);
    case 'priceReadStarted':
      return { ...timeline, readSince: at, slow: false };
    case 'pricesRead':
      return withPrices(timeline, at, event.newest);
    case 'priceReadRepeated':
      // The wait of the visitor goes on, so it counts from the first try, and the answer gets a line of its own
      return withEntry(
        { ...timeline, slow: true },
        at,
        'The prices have not loaded yet. The page asks again by itself.',
        `${priceRead}: ${event.outcome}, ${millisecondsSince(timeline.readSince, at)} after the first try`,
      );
    case 'priceReadFailed': {
      const next = { ...timeline, readSince: null, slow: false, failing: true };
      if (timeline.failing) return next;

      const text = timeline.running
        ? 'The prices could not be loaded. The page tries again by itself.'
        : 'The prices could not be loaded.';
      return withEntry(
        next,
        at,
        text,
        `${priceRead}: ${event.outcome} after ${millisecondsSince(timeline.readSince, at)}`,
      );
    }
    case 'clockTicked':
      return withOverdue(timeline, at);
  }
}

function withEntry(timeline: DemoTimeline, at: number, text: string, detail: string): DemoTimeline {
  const entry = { id: timeline.nextId, at, text, detail };
  return { ...timeline, entries: [entry, ...timeline.entries].slice(0, logLines), nextId: timeline.nextId + 1 };
}

/** The timeline after the demo has started or stopped, or the tab was shown or hidden. */
function withWatch(timeline: DemoTimeline, at: number, running: boolean, visible: boolean): DemoTimeline {
  let next: DemoTimeline = { ...timeline, running, visible };
  if (visible && !timeline.visible) next = { ...next, newPriceAt: at };
  if (!visible && next.wait) next = { ...next, wait: { ...next.wait, interrupted: true } };

  if (running && !timeline.running) {
    next = { ...next, live: false, newest: null, newPriceAt: at, paused: false };
    if (next.wait) return next;

    const wait = { since: at, joined: true, late: false, interrupted: !visible };
    return withEntry(
      { ...next, wait },
      at,
      'You joined a live demo that is already running.',
      'Live demo API: GET /status',
    );
  }
  if (!running && timeline.running) {
    const text = timeline.live ? 'The live demo stopped.' : 'The live demo stopped before a new price arrived.';
    return withEntry({ ...next, wait: null, live: false, paused: false }, at, text, 'The lease of the demo has ended');
  }
  return next;
}

/** The timeline after an answer with the latest prices, whose newest event time is newest. */
function withPrices(timeline: DemoTimeline, at: number, newest: number | null): DemoTimeline {
  let next: DemoTimeline = { ...timeline, readSince: null, answered: true, slow: false, failing: false };
  const took = `${priceRead}: HTTP 200 after ${millisecondsSince(timeline.readSince, at)}`;
  if (timeline.failing) next = withEntry(next, at, 'The prices load again.', took);
  else if (timeline.slow) {
    next = withEntry(next, at, `The prices loaded after ${secondsSince(timeline.readSince ?? at, at)}.`, took);
  }
  if (!timeline.running || newest === null) return next;

  next = { ...next, newest: Math.max(newest, timeline.newest ?? newest) };
  const newestTime = `Newest event time: ${new Date(newest).toISOString()}`;
  // The first answer after the start may hold prices of an earlier demo, so only a later event time means a new price.
  // The clock of the visitor plays no part
  if (timeline.newest !== null && newest > timeline.newest) {
    next = { ...next, live: true, wait: null, newPriceAt: at, paused: false };
    if (!timeline.live) return withEntry(next, at, describeFirstPrice(timeline.wait, at), newestTime);
    if (!timeline.paused) return next;
    return withEntry(
      next,
      at,
      `New prices again, after a pause of ${secondsSince(timeline.newPriceAt, at)}.`,
      newestTime,
    );
  }

  // A read that failed or was slow has its own lines, so the pause counts from its answer
  if (timeline.failing || timeline.slow) return { ...next, newPriceAt: at };
  if (!timeline.live || timeline.paused || at - timeline.newPriceAt < pauseNoticeMilliseconds) return next;
  return withEntry(
    { ...next, paused: true },
    at,
    `No new prices for ${secondsSince(timeline.newPriceAt, at)}. The demo is still on.`,
    `${newestTime}; the page reads the prices every ${pricePollMilliseconds / millisecondsPerSecond} s`,
  );
}

function describeFirstPrice(wait: PriceWait | null, at: number): string {
  if (!wait || wait.joined || wait.interrupted) return 'The first new price arrived.';
  return `The first new price arrived after ${secondsSince(wait.since, at)}.`;
}

/** The timeline after a tick of the clock of the page, which finds what takes too long. */
function withOverdue(timeline: DemoTimeline, at: number): DemoTimeline {
  // A browser slows the clock of a hidden tab down, so its waits say nothing
  if (!timeline.visible) return timeline;

  let next = timeline;
  const { wait, readSince } = timeline;
  if (wait && !wait.late && !wait.interrupted && at - wait.since >= firstPriceMilliseconds) {
    next = withEntry(
      { ...next, wait: { ...wait, late: true } },
      at,
      'The first price takes longer than usual. The page is still waiting.',
      `Expected within ${firstPriceMilliseconds / millisecondsPerSecond} s of the start`,
    );
  }
  // The page announces how long the first answer is expected to take, so it is not slow before that
  const slowAfter = timeline.answered ? pauseNoticeMilliseconds : firstAnswerMilliseconds;
  if (readSince !== null && !timeline.slow && at - readSince >= slowAfter) {
    next = withEntry(
      { ...next, slow: true },
      at,
      'The prices are slow to load. The page is still waiting.',
      `${priceRead}: no answer after ${millisecondsSince(readSince, at)}; ` +
        `one read may take ${readTimeoutMilliseconds / millisecondsPerSecond} s`,
    );
  }
  return next;
}

/** A time span in whole seconds, rounded: "1 second", "29 seconds". */
function secondsSince(since: number, at: number): string {
  const seconds = Math.round((at - since) / millisecondsPerSecond);
  return seconds === 1 ? '1 second' : `${seconds} seconds`;
}

function millisecondsSince(since: number | null, at: number): string {
  return `${at - (since ?? at)} ms`;
}
