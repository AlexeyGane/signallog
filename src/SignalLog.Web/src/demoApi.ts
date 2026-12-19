import type { SignallogDemoStatusV1 } from './contracts/demo-status-v1';

/** The live demo API of the public demo, through API Management (ADR 0024). */
export interface DemoApi {
  /** Whether the live demo runs and how much of the quota is left today. */
  getStatus(signal: AbortSignal): Promise<DemoAnswer>;

  /** Starts the live demo, or joins the one that runs. */
  start(signal: AbortSignal): Promise<DemoAnswer>;

  /** Keeps the running live demo running for the heartbeat window. */
  heartbeat(signal: AbortSignal): Promise<DemoAnswer>;
}

/**
 * An answer of the live demo API: the status, and whether the API refused the request. HTTP 403 means that the quota is
 * spent or the demo is turned off; HTTP 409 that a heartbeat found no running demo. Every answer carries the status.
 */
export interface DemoAnswer {
  readonly status: SignallogDemoStatusV1;
  readonly refused: boolean;
}

/** The live demo API answered with an HTTP status code that carries no status of the demo. */
export class DemoApiError extends Error {
  /** The HTTP status code of the answer. */
  readonly status: number;

  constructor(path: string, status: number) {
    super(`The live demo API answered HTTP ${status} to ${path}.`);
    this.name = 'DemoApiError';
    this.status = status;
  }
}

// HTTP status codes whose answer still carries the status of the demo (contracts/openapi/demo-v1.json)
const okStatus = 200;
const refusedStatuses: readonly number[] = [403, 409];

/**
 * The live demo API at a base URL, which ends in /demo/v1 (the output demoUrl of the stack). A POST carries no body
 * and no header of its own, so it is a simple request and the browser sends no preflight request.
 */
export function createDemoApi(baseUrl: string, fetchResponse: typeof fetch): DemoApi {
  async function call(path: string, method: 'GET' | 'POST', signal: AbortSignal): Promise<DemoAnswer> {
    const response = await fetchResponse(`${baseUrl}${path}`, { method, signal });
    const refused = refusedStatuses.includes(response.status);
    if (response.status !== okStatus && !refused) throw new DemoApiError(path, response.status);

    // The body is described by contracts/schemas/demo/status/v1.json and is not checked again in the browser
    return { status: (await response.json()) as SignallogDemoStatusV1, refused };
  }

  return {
    getStatus: (signal) => call('/status', 'GET', signal),
    start: (signal) => call('/start', 'POST', signal),
    heartbeat: (signal) => call('/heartbeat', 'POST', signal),
  };
}
