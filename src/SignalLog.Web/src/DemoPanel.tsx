import type { DemoTimeline } from './demoTimeline';
import { firstPriceMilliseconds, wholeMinutes } from './liveDemo';
import type { LiveDemo } from './useLiveDemo';
import { toUtcParts } from './utcTime';
import { WaitProgress } from './WaitProgress';

/** The props of the panel of the live demo. */
export interface DemoPanelProps {
  readonly demo: LiveDemo;
  readonly now: Date;

  /** What the page has seen of the demo: whether it still waits for the first new price. */
  readonly timeline: Pick<DemoTimeline, 'live' | 'wait'>;
}

/**
 * The live demo (ADR 0024): a button that starts the replay adapter, the demo time left today, and what happens while
 * it runs. The panel says that the demo runs when the first new price has arrived, not when the API has answered; until
 * then it shows the wait. Everyone with the link shares the demo and its time, so a visitor who starts it while it runs
 * joins it.
 */
export function DemoPanel({ demo, now, timeline }: DemoPanelProps) {
  const { answer, running, idle, starting, start } = demo;
  const startButton = (label: string) => (
    <button type="button" onClick={start} disabled={starting}>
      {label}
    </button>
  );

  // The page shows the wait for its first answers in one place (App.tsx)
  if (answer.status === 'loading') return null;

  if (timeline.wait && (starting || (running && !idle))) {
    const { since, joined } = timeline.wait;
    return (
      <section className="demo" aria-label="Live demo">
        <WaitProgress
          since={since}
          now={now}
          estimateMilliseconds={firstPriceMilliseconds}
          text={joined ? 'The live demo is on. Waiting for the next new price.' : 'Waking up the live demo.'}
          expected={joined ? null : 'First new price in about'}
          lateText="This takes longer than usual. New prices appear here as soon as they arrive."
        />
      </section>
    );
  }

  if (answer.status === 'failed') {
    return (
      <section className="demo" aria-label="Live demo">
        <p role="alert">{answer.message}</p>
        {startButton('Start live demo')}
      </section>
    );
  }

  const status = answer.value.status;
  const minutes = wholeMinutes(status.secondsLeftToday);
  const minutesLeft =
    minutes === 1 ? '1 minute of demo time is left today.' : `${minutes} minutes of demo time are left today.`;

  if (!status.enabled) {
    return (
      <section className="demo" aria-label="Live demo">
        <p>The live demo is turned off for now. The prices below are the last ones that it sent.</p>
      </section>
    );
  }

  if (running && idle) {
    return (
      <section className="demo" aria-label="Live demo">
        <p>
          The live demo is about to stop because this page seems to be unattended. It stops within 3 minutes unless you
          resume it.
        </p>
        {startButton('Resume live demo')}
      </section>
    );
  }

  if (running) {
    return (
      <section className="demo demo-running" aria-label="Live demo">
        <p>
          <strong>The live demo is running.</strong> New prices arrive every few seconds while this page is open.{' '}
          {minutesLeft}
        </p>
      </section>
    );
  }

  if (status.availableAgainUtc !== null) {
    const [date, time] = toUtcParts(new Date(status.availableAgainUtc));
    return (
      <section className="demo" aria-label="Live demo">
        <p>
          The demo time for today is used up. The live demo is available again on {date} at {time} UTC.
        </p>
      </section>
    );
  }

  return (
    <section className="demo" aria-label="Live demo">
      {startButton('Start live demo')}{' '}
      <span>New prices arrive every few seconds while this page is open. {minutesLeft}</span>
    </section>
  );
}
