import type { SignallogQueryBarsV1 } from './contracts/bars-v1';
import type { SignallogQueryLatestPricesV1 } from './contracts/latest-prices-v1';
import type { BarInterval } from './contracts/query-parameters-v1';

/** The reads of the public Query API that the page makes, through API Management (ADR 0024). */
export interface QueryApi {
  /** The latest price of every instrument and price type. */
  getLatestPrices(signal: AbortSignal): Promise<SignallogQueryLatestPricesV1>;

  /** The newest bars of an instrument that have ticks, oldest first; as many as the API gives by default. */
  getBars(instrumentId: string, interval: BarInterval, signal: AbortSignal): Promise<SignallogQueryBarsV1>;
}

/** The Query API answered, but not with HTTP 200. */
export class QueryApiError extends Error {
  /** The HTTP status code of the answer. */
  readonly status: number;

  constructor(path: string, status: number) {
    super(`The Query API answered HTTP ${status} to ${path}.`);
    this.name = 'QueryApiError';
    this.status = status;
  }
}

/**
 * The Query API at a base URL, which ends in /query/v1 (the output queryUrl of the stack). The browser calls API
 * Management directly; its CORS policy allows only the site and the local Vite server (ADR 0024). The request carries
 * no header of its own, so the browser sends no preflight request.
 */
export function createQueryApi(baseUrl: string, fetchResponse: typeof fetch): QueryApi {
  async function getJson(path: string, signal: AbortSignal): Promise<unknown> {
    const response = await fetchResponse(`${baseUrl}${path}`, { signal });
    if (!response.ok) throw new QueryApiError(path, response.status);

    return response.json();
  }

  return {
    // The bodies are described by contracts/schemas/query and are not checked again in the browser
    getLatestPrices: async (signal) => (await getJson('/prices/latest', signal)) as SignallogQueryLatestPricesV1,
    getBars: async (instrumentId, interval, signal) => {
      const path = `/instruments/${encodeURIComponent(instrumentId)}/bars?interval=${interval}`;
      return (await getJson(path, signal)) as SignallogQueryBarsV1;
    },
  };
}
