import { useState } from 'react';
import type { LogEntry } from './demoTimeline';
import { formatUtcTime } from './utcTime';

/**
 * The event log: what has happened on the page, the newest line first, in words for a visitor who is not an engineer.
 * The button adds the technical details. The page writes the lines itself (demoTimeline.ts).
 */
export function EventLog({ entries }: { readonly entries: readonly LogEntry[] }) {
  const [detailed, setDetailed] = useState(false);
  return (
    <section className="event-log" aria-labelledby="event-log-title">
      <h2 id="event-log-title">What is happening (times in UTC)</h2>
      <div role="log">
        {entries.length === 0 ? (
          <p>Nothing yet. The events of the live demo appear here.</p>
        ) : (
          <ol>
            {entries.map(({ id, at, text, detail }) => (
              <li key={id}>
                <time dateTime={new Date(at).toISOString()}>{formatUtcTime(new Date(at))}</time>
                {text}
                {detailed && <span className="detail">{detail}</span>}
              </li>
            ))}
          </ol>
        )}
      </div>
      {entries.length > 0 && (
        <button
          type="button"
          aria-expanded={detailed}
          onClick={() => {
            setDetailed((shown) => !shown);
          }}
        >
          {detailed ? 'Hide details' : 'Show details'}
        </button>
      )}
    </section>
  );
}
