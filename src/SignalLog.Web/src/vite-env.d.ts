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
}
