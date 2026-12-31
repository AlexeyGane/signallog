import { describe, expect, it } from 'vitest';
import { DemoApiError } from './demoApi';
import { firstAnswerMilliseconds, firstPriceMilliseconds, logLines, pauseNoticeMilliseconds } from './liveDemo';
import { QueryApiError } from './queryApi';
import {
  describeOutcome,
  initialTimeline,
  reduceTimeline,
  type DemoTimeline,
  type TimelineEvent,
} from './demoTimeline';

const start = Date.parse('2026-12-27T13:20:05.000Z');
const second = 1000;

/** An event without its time. The condition is always true: it makes TypeScript take the events one by one. */
type WithoutTime<E> = E extends unknown ? Omit<E, 'at'> : never;

/** An event as a test writes it; tell adds its time. */
type UntimedEvent = WithoutTime<TimelineEvent>;

function tell(...events: [seconds: number, event: UntimedEvent][]): DemoTimeline {
  return events.reduce(
    (timeline, [seconds, event]) => reduceTimeline(timeline, { ...event, at: start + seconds * second }),
    initialTimeline,
  );
}

const texts = (timeline: DemoTimeline) => timeline.entries.map((entry) => entry.text).reverse();
const watch = (running: boolean, visible = true): UntimedEvent => ({ type: 'watchChanged', running, visible });
const reading: UntimedEvent = { type: 'priceReadStarted' };
const tick: UntimedEvent = { type: 'clockTicked' };
/** An answer whose newest price has an event time of so many seconds after the start. */
const prices = (seconds: number): UntimedEvent => ({ type: 'pricesRead', newest: start + seconds * second });

/** A demo that was started here and has sent its first new price after 4 seconds. */
const live: [number, UntimedEvent][] = [
  [0, { type: 'startRequested' }],
  [1, { type: 'startAnswered', running: true }],
  [1, watch(true)],
  [1, prices(-9000)],
  [4, prices(3)],
];

describe('reduceTimeline', () => {
  it('tells a warm start in two lines, with their times', () => {
    const timeline = tell(...live);

    expect(texts(timeline)).toEqual(['You started the live demo.', 'The first new price arrived after 4 seconds.']);
    expect(timeline.entries.map((entry) => entry.at)).toEqual([start + 4 * second, start]);
    expect(timeline.live).toBe(true);
    expect(timeline.wait).toBeNull();
  });

  it('says once that the first price is late', () => {
    const estimate = firstPriceMilliseconds / second;
    const timeline = tell(
      ...live.slice(0, 4),
      [estimate - 1, tick],
      [estimate, tick],
      [estimate + 1, tick],
      [41, prices(40)],
    );

    expect(texts(timeline)).toEqual([
      'You started the live demo.',
      'The first price takes longer than usual. The page is still waiting.',
      'The first new price arrived after 41 seconds.',
    ]);
  });

  it('does not take the prices of an earlier demo for the first new price', () => {
    // Another visitor ran the demo after this page had opened: the first answer is newer than the page, but not new
    const timeline = tell(...live.slice(0, 3), [1, prices(-60)], [3, prices(-60)]);

    expect(timeline.live).toBe(false);
  });

  it('needs no right clock of the visitor', () => {
    const hour = 3600;
    const timeline = tell(...live.slice(0, 3), [1, prices(-2 * hour)], [4, prices(-hour)]);

    expect(texts(timeline).at(-1)).toBe('The first new price arrived after 4 seconds.');
  });

  it('tells a slow read with its length and no pause besides', () => {
    const timeline = tell(...live, [6, reading], [13, tick], [14, tick], [15, tick], [17, prices(5)]);

    expect(texts(timeline).slice(2)).toEqual([
      'The prices are slow to load. The page is still waiting.',
      'The prices loaded after 11 seconds.',
    ]);
  });

  it('does not call the first answer slow before the time that the page announces for it', () => {
    const estimate = firstAnswerMilliseconds / second;
    const waiting = tell([0, reading], [estimate - 1, tick]);
    const late = tell([0, reading], [estimate, tick], [estimate + 1, prices(0)]);

    expect(texts(waiting)).toEqual([]);
    expect(texts(late)).toEqual([
      'The prices are slow to load. The page is still waiting.',
      `The prices loaded after ${estimate + 1} seconds.`,
    ]);
  });

  it('tells a pause of the prices and its end', () => {
    const before = 4 + pauseNoticeMilliseconds / second - 1;
    const timeline = tell(
      ...live,
      [before, prices(3)],
      [before + 1, prices(3)],
      [before + 3, prices(3)],
      [21, prices(20)],
    );

    expect(texts(timeline).slice(2)).toEqual([
      'No new prices for 8 seconds. The demo is still on.',
      'New prices again, after a pause of 17 seconds.',
    ]);
  });

  it('tells a failure once, however many reads fail, and that the prices load again', () => {
    const failed: UntimedEvent = { type: 'priceReadFailed', outcome: 'HTTP 503' };
    const timeline = tell(...live, [6, reading], [6.412, failed], [8, reading], [8.5, failed], [10, prices(9)]);

    expect(texts(timeline).slice(2)).toEqual([
      'The prices could not be loaded. The page tries again by itself.',
      'The prices load again.',
    ]);
    expect(timeline.entries.at(1)?.detail).toBe('Query API: GET /prices/latest: HTTP 503 after 412 ms');
  });

  it('gives no length of a wait during which the tab was hidden', () => {
    const timeline = tell(
      ...live.slice(0, 4),
      [2, watch(true, false)],
      [300, watch(true)],
      [300, tick],
      [301, prices(300)],
    );

    expect(texts(timeline)).toEqual(['You started the live demo.', 'The first new price arrived.']);
  });

  it('counts no pause from before the tab was visible again', () => {
    const timeline = tell(...live, [5, watch(true, false)], [300, watch(true)], [300.5, prices(3)]);

    expect(texts(timeline)).toHaveLength(2);
  });

  it('says that a visitor joined a demo that runs', () => {
    const timeline = tell([0, watch(true)], [1, prices(0)], [3, prices(2)]);

    expect(texts(timeline)).toEqual([
      'You joined a live demo that is already running.',
      'The first new price arrived.',
    ]);
  });

  it('writes nothing when a running demo is resumed', () => {
    const timeline = tell(...live);

    expect(reduceTimeline(timeline, { type: 'startRequested', at: start })).toBe(timeline);
  });

  it.each<[string, UntimedEvent]>([
    ['The live demo did not start.', { type: 'startAnswered', running: false }],
    ['The live demo could not be started.', { type: 'startFailed', outcome: 'no answer' }],
  ])('ends the wait with "%s"', (text, event) => {
    const timeline = tell([0, { type: 'startRequested' }], [1, event]);

    expect(timeline.wait).toBeNull();
    expect(texts(timeline).at(-1)).toBe(text);
  });

  it('tells the end of the demo', () => {
    expect(texts(tell(...live, [60, watch(false)])).at(-1)).toBe('The live demo stopped.');
    expect(texts(tell(...live.slice(0, 4), [60, watch(false)])).at(-1)).toBe(
      'The live demo stopped before a new price arrived.',
    );
  });

  it('keeps only the newest lines', () => {
    const events = Array.from({ length: logLines + 3 }, (_, index): [number, UntimedEvent] => [
      index,
      watch(index % 2 === 0),
    ]);

    expect(tell(...events).entries).toHaveLength(logLines);
  });
});

describe('describeOutcome', () => {
  it('gives the HTTP status code, or says that no answer came', () => {
    expect(describeOutcome(new QueryApiError('/prices/latest', 503))).toBe('HTTP 503');
    expect(describeOutcome(new DemoApiError('/start', 500))).toBe('HTTP 500');
    expect(describeOutcome(new TypeError('Failed to fetch'))).toBe('no answer');
  });
});
