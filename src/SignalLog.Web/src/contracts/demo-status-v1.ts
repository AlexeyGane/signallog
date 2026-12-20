// Generated from contracts/schemas by scripts/generate-contracts.mjs; do not edit.
// Run: npm run contracts

/**
 * RFC 3339 timestamp in UTC with a trailing Z (ADR 0017).
 */
export type UtcTimestamp = string;

/**
 * The answer of the live demo API (ADR 0024) to GET /v1/demo/status, POST /v1/demo/start and POST /v1/demo/heartbeat: whether the live demo runs, until when, and how much of the quota of the bare link is left today. The same body comes with HTTP 403 when the quota is spent or the demo is turned off, and with HTTP 409 when a heartbeat finds no running demo. Unknown fields are allowed: additive changes keep the version, clients ignore what they do not know.
 */
export interface SignallogDemoStatusV1 {
  /**
   * False when the owner has turned the live demo off (kill switch); nobody can start it then.
   */
  enabled: boolean;
  /**
   * True while a lease is active: the replay adapter sends ticks.
   */
  running: boolean;
  /**
   * When the running demo stops unless a heartbeat extends it; null when it does not run.
   */
  endsUtc: UtcTimestamp | null;
  /**
   * Seconds of the live demo that the bare link may still start or extend today (UTC day), within the global cap.
   */
  secondsLeftToday: number;
  /**
   * When the quota is spent: the start of the next UTC day, when it is available again; otherwise null.
   */
  availableAgainUtc: UtcTimestamp | null;
  /**
   * Seconds without the visitor's activity (pointer, keys, scroll, touch) after which the web UI stops sending heartbeats and offers to resume; a setting of the API.
   */
  idleAfterSeconds: number;
  [k: string]: unknown;
}
