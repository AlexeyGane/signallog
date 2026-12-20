import { wholeMinutes } from './liveDemo';
import type { LiveDemo } from './useLiveDemo';
import { toUtcParts } from './utcTime';

/**
 * The live demo (ADR 0024): a button that starts the replay adapter, the demo time left today, and what happens while
 * it runs. Everyone with the link shares the demo and its time, so a visitor who starts it while it runs joins it.
 */
export function DemoPanel({ demo }: { readonly demo: LiveDemo }) {
  const { answer, running, idle, starting, start } = demo;
  const startButton = (label: string) => (
    <button type="button" onClick={start} disabled={starting}>
      {label}
    </button>
  );

  if (answer.status === 'loading') {
    return (
      <section className="demo" aria-label="Live demo">
        <p role="status">Reading the status of the live demo…</p>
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
        <p>The live demo is turned off for now. The prices below are the last ones that the replay adapter sent.</p>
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
          <strong>The live demo is running.</strong> The replay adapter sends new prices every 10 seconds, and this page
          reads them while it is open. {minutesLeft}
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
      <span>
        Starts the replay adapter, which sends new synthetic prices every 10 seconds while this page is open.{' '}
        {minutesLeft}
      </span>
    </section>
  );
}
