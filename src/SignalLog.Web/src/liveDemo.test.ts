import { describe, expect, it } from 'vitest';
import type { SignallogDemoStatusV1 } from './contracts/demo-status-v1';
import { DemoApiError } from './demoApi';
import { describeDemoFailure, isIdle, isRunning, readCount, readSeconds, wholeMinutes } from './liveDemo';

const now = new Date('2026-12-19T15:00:00.000Z');

function status(running: boolean, endsUtc: string | null): SignallogDemoStatusV1 {
  return { enabled: true, running, endsUtc, secondsLeftToday: 600, availableAgainUtc: null, idleAfterSeconds: 300 };
}

describe('readSeconds', () => {
  it('gives the setting in milliseconds', () => {
    expect(readSeconds('VITE_ANY', '1.5')).toBe(1500);
  });

  it.each(['', '0', '-1', 'two', 'Infinity'])('refuses %j', (value) => {
    expect(() => readSeconds('VITE_ANY', value)).toThrow('VITE_ANY must be a positive number of seconds');
  });
});

describe('readCount', () => {
  it('gives a whole number', () => {
    expect(readCount('VITE_ANY', '6')).toBe(6);
  });

  it.each(['', '0', '-1', '1.5', 'two'])('refuses %j', (value) => {
    expect(() => readCount('VITE_ANY', value)).toThrow('VITE_ANY must be a positive whole number');
  });
});

describe('isRunning', () => {
  it('is true while the server says so and the lease has not ended', () => {
    expect(isRunning(status(true, '2026-12-19T15:02:00.000Z'), now)).toBe(true);
  });

  it('is false once the end has passed, without asking the server', () => {
    expect(isRunning(status(true, '2026-12-19T14:59:59.000Z'), now)).toBe(false);
  });

  it('is false when the server says that the demo does not run', () => {
    expect(isRunning(status(false, null), now)).toBe(false);
  });
});

describe('isIdle', () => {
  it('is false up to the idle time of the status and true after it', () => {
    const fiveMinutes = 5 * 60 * 1000;

    expect(isIdle(new Date(now.getTime() - fiveMinutes), now, 300)).toBe(false);
    expect(isIdle(new Date(now.getTime() - fiveMinutes - 1), now, 300)).toBe(true);
    expect(isIdle(new Date(now.getTime() - fiveMinutes), now, 60)).toBe(true);
  });
});

describe('wholeMinutes', () => {
  it.each([
    [0, 0],
    [59, 0],
    [60, 1],
    [1799, 29],
  ])('gives %i seconds as %i minutes', (seconds, minutes) => {
    expect(wholeMinutes(seconds)).toBe(minutes);
  });
});

describe('describeDemoFailure', () => {
  it('shows the status code of an answer and a plain message for anything else', () => {
    expect(describeDemoFailure(new DemoApiError('/start', 500))).toBe('The live demo API answered HTTP 500 to /start.');
    expect(describeDemoFailure(new TypeError('Failed to fetch'))).toBe('The live demo API could not be reached.');
  });
});
