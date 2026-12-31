import { cleanup, fireEvent, render, screen } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import type { SignallogDemoStatusV1 } from './contracts/demo-status-v1';
import { DemoPanel } from './DemoPanel';
import { demoSpentSample } from './fixture';
import { firstPriceMilliseconds } from './liveDemo';
import type { LiveDemo } from './useLiveDemo';

afterEach(cleanup);

const stopped: SignallogDemoStatusV1 = {
  enabled: true,
  running: false,
  endsUtc: null,
  secondsLeftToday: 1260,
  availableAgainUtc: null,
  idleAfterSeconds: 300,
};

/** The page when the first new price has arrived, or before any start. */
const page = { now: new Date('2026-12-19T15:00:00.000Z'), timeline: { live: true, wait: null } };

function demo(status: SignallogDemoStatusV1, overrides: Partial<LiveDemo> = {}): LiveDemo {
  return {
    answer: { status: 'loaded', value: { status, refused: false } },
    running: status.running,
    idle: false,
    visible: true,
    starting: false,
    start: vi.fn(),
    ...overrides,
  };
}

describe('DemoPanel', () => {
  it('offers to start the demo with the minutes left today', () => {
    const live = demo(stopped);
    render(<DemoPanel {...page} demo={live} />);

    fireEvent.click(screen.getByRole('button', { name: 'Start live demo' }));

    expect(live.start).toHaveBeenCalledOnce();
    expect(screen.getByText(/21 minutes of demo time are left today\./)).toBeDefined();
  });

  it('does not offer a second start while one is under way', () => {
    render(<DemoPanel {...page} demo={demo(stopped, { starting: true })} />);

    expect(screen.getByRole('button', { name: 'Start live demo' })).toHaveProperty('disabled', true);
  });

  it('says that the demo runs, with no button', () => {
    const running = { ...stopped, running: true, endsUtc: '2026-12-19T15:03:00.000Z', secondsLeftToday: 60 };
    render(<DemoPanel {...page} demo={demo(running)} />);

    expect(screen.getByText('The live demo is running.')).toBeDefined();
    expect(screen.getByText(/1 minute of demo time is left today\./)).toBeDefined();
    expect(screen.queryByRole('button')).toBeNull();
  });

  it('offers to resume when the visitor is away', () => {
    const running = { ...stopped, running: true, endsUtc: '2026-12-19T15:03:00.000Z' };
    render(<DemoPanel {...page} demo={demo(running, { idle: true })} />);

    expect(screen.getByRole('button', { name: 'Resume live demo' })).toBeDefined();
  });

  it('says when a spent quota is available again', () => {
    render(<DemoPanel {...page} demo={demo(demoSpentSample)} />);

    expect(screen.getByText(/available again on 2026-12-20 at 00:00 UTC\./)).toBeDefined();
    expect(screen.queryByRole('button')).toBeNull();
  });

  it('says that the demo is turned off', () => {
    render(<DemoPanel {...page} demo={demo({ ...stopped, enabled: false })} />);

    expect(screen.getByText(/The live demo is turned off for now\./)).toBeDefined();
    expect(screen.queryByRole('button')).toBeNull();
  });

  it('shows a failure and still offers the start', () => {
    render(<DemoPanel {...page} demo={{ ...demo(stopped), answer: { status: 'failed', message: 'Down.' } }} />);

    expect(screen.getByRole('alert').textContent).toBe('Down.');
    expect(screen.getByRole('button', { name: 'Start live demo' })).toBeDefined();
  });

  it('counts down to the first new price while the demo starts and runs without one', () => {
    const wait = { since: page.now.getTime() - 4000, joined: false, late: false, interrupted: false };
    const running = { ...stopped, running: true, endsUtc: '2026-12-19T15:03:00.000Z' };
    render(<DemoPanel {...page} timeline={{ live: false, wait }} demo={demo(running)} />);

    expect(screen.getByRole('status').textContent).toBe('Waking up the live demo.');
    expect(screen.getByText(`First new price in about ${firstPriceMilliseconds / 1000 - 4} s.`)).toBeDefined();
    expect(screen.queryByText('The live demo is running.')).toBeNull();
  });

  it('shows no countdown to a visitor who joined, because the demo may have been running for long', () => {
    const wait = { since: page.now.getTime(), joined: true, late: false, interrupted: false };
    const running = { ...stopped, running: true, endsUtc: '2026-12-19T15:03:00.000Z' };
    render(<DemoPanel {...page} timeline={{ live: false, wait }} demo={demo(running)} />);

    expect(screen.getByText('The live demo is on. Waiting for the next new price.')).toBeDefined();
    expect(screen.queryByText(/in about/)).toBeNull();
  });
});
