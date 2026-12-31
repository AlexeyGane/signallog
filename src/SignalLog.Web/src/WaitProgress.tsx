const millisecondsPerSecond = 1000;

/** The props of a wait. */
export interface WaitProgressProps {
  /** When the wait started, in milliseconds since 1970 in UTC. */
  readonly since: number;
  readonly now: Date;
  readonly estimateMilliseconds: number;

  /** What the page waits for. */
  readonly text: string;

  /** The words before the seconds that are left, or null for a wait without a countdown. */
  readonly expected: string | null;

  /** What replaces the text when the wait takes longer than the estimate. */
  readonly lateText: string;
}

/**
 * A wait with a spinner and a countdown to the time when it is expected to end. When the estimate runs out, the spinner
 * stays and another text replaces the countdown, so it never stands at zero. A screen reader hears the text when the
 * wait starts and when it runs late, but not the seconds.
 */
export function WaitProgress({ since, now, estimateMilliseconds, text, expected, lateText }: WaitProgressProps) {
  // The clock of the page ticks once a second, so the wait may have started after its last tick
  const waited = Math.max(0, now.getTime() - since);
  const secondsLeft = Math.ceil((estimateMilliseconds - waited) / millisecondsPerSecond);
  const late = secondsLeft <= 0;
  return (
    <div className="wait">
      <span className="spinner" aria-hidden="true" />
      <p>
        <span role="status">{late ? lateText : text}</span>
        {!late && expected !== null && <span aria-hidden="true">{` ${expected} ${secondsLeft} s.`}</span>}
      </p>
    </div>
  );
}
