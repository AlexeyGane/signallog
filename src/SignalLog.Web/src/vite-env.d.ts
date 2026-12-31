// The variables of import.meta.env: the build defines the first three (vite.config.ts), .env holds the others
interface ImportMetaEnv {
  /** The commit that the site was built from, or dev for a build on a developer machine. */
  readonly VITE_BUILD_COMMIT: string;

  /** The base URL of the Query API on API Management, ending in /query/v1: the output queryUrl of the stack. */
  readonly VITE_QUERY_URL: string;

  /** The base URL of the live demo API on API Management, ending in /demo/v1: the output demoUrl of the stack. */
  readonly VITE_DEMO_URL: string;

  /** Seconds between two reads of the latest prices while the demo runs (.env). */
  readonly VITE_PRICE_POLL_SECONDS: string;

  /** Seconds between two heartbeats of an active visitor (.env). */
  readonly VITE_HEARTBEAT_SECONDS: string;

  /** Seconds from the end of the demo to the last read of the prices (.env). */
  readonly VITE_LAST_READ_DELAY_SECONDS: string;

  /** Seconds that the first answer of the APIs is expected to take when the page opens (.env). */
  readonly VITE_FIRST_ANSWER_SECONDS: string;

  /** Seconds after which the page gives up a read of the Query API (.env). */
  readonly VITE_READ_TIMEOUT_SECONDS: string;

  /** Times that the page makes its first read before it shows a failure (.env). */
  readonly VITE_FIRST_READ_ATTEMPTS: string;

  /** Seconds before the page repeats its first read, at least (.env). */
  readonly VITE_FIRST_READ_PAUSE_SECONDS: string;

  /** Seconds that the first new price is expected to take after the start of the demo (.env). */
  readonly VITE_FIRST_PRICE_SECONDS: string;

  /** Seconds before the page shows that it waits for the first answer (.env). */
  readonly VITE_WAIT_NOTICE_SECONDS: string;

  /** Seconds without an answer or a new price after which the event log says so (.env). */
  readonly VITE_PAUSE_NOTICE_SECONDS: string;

  /** Lines that the event log shows (.env). */
  readonly VITE_LOG_LINES: string;
}
