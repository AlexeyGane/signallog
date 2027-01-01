import { DemoApiError } from './demoApi';
import { readCount, readSeconds } from './liveDemo';
import { QueryApiError } from './queryApi';

/**
 * How often the page makes its first read before it shows a failure: VITE_FIRST_READ_ATTEMPTS in .env.
 * See https://alexeygane.github.io/signallog/adr/0024-public-demo-and-cost-guard/#demo-numbers.
 */
export const firstReadAttempts = readCount('VITE_FIRST_READ_ATTEMPTS', import.meta.env.VITE_FIRST_READ_ATTEMPTS);

/**
 * The shortest pause before the page repeats its first read: VITE_FIRST_READ_PAUSE_SECONDS in .env.
 * See https://alexeygane.github.io/signallog/adr/0024-public-demo-and-cost-guard/#demo-numbers.
 */
export const firstReadPauseMilliseconds = readSeconds(
  'VITE_FIRST_READ_PAUSE_SECONDS',
  import.meta.env.VITE_FIRST_READ_PAUSE_SECONDS,
);

/** HTTP 429 Too Many Requests, section 4 of [rfc-6585]: https://www.rfc-editor.org/rfc/rfc6585.html */
const tooManyRequests = 429;

/** The first code of Server Error 5xx, section 15.6 of [rfc-9110]: https://www.rfc-editor.org/rfc/rfc9110.html */
const firstServerError = 500;

/**
 * True for a failure that another try may cure: the gateway lets no more calls through (HTTP 429), the gateway or the
 * API failed (HTTP 5xx), or no answer came that the browser may read. The timeout of the page is not one: that read
 * has already waited for longer than the gateway lets a call live.
 */
function isTemporary(error: unknown): boolean {
  if (error instanceof QueryApiError || error instanceof DemoApiError) {
    return error.status === tooManyRequests || error.status >= firstServerError;
  }

  // fetch rejects with a TypeError when it gets no answer, and also when the answer has no CORS header: the browser then
  // hides its status code, so an HTTP 504 of the gateway can look like this. After a timeout it is a DOMException
  return error instanceof TypeError;
}

/**
 * Makes a read that has never succeeded, and repeats it while the failure looks temporary. After idle time the start of
 * the API can take longer than the gateway waits for it, and the next read then finds it awake. The pause is random,
 * between one and two times the shortest one, so that visitors who were refused together do not come back together. The
 * read must be safe to repeat. A cancelled signal ends the pause.
 */
export async function readFirst<T>(
  read: () => Promise<T>,
  signal: AbortSignal,
  onRepeat?: (error: unknown) => void,
): Promise<T> {
  for (let attempt = 1; ; attempt++) {
    try {
      return await read();
    } catch (error) {
      if (signal.aborted || attempt >= firstReadAttempts || !isTemporary(error)) throw error;

      onRepeat?.(error);
      await pause(firstReadPauseMilliseconds * (1 + Math.random()), signal);
      signal.throwIfAborted();
    }
  }
}

function pause(milliseconds: number, signal: AbortSignal): Promise<void> {
  return new Promise((resolve) => {
    const finish = () => {
      clearTimeout(timer);
      signal.removeEventListener('abort', finish);
      resolve();
    };
    const timer = setTimeout(finish, milliseconds);
    signal.addEventListener('abort', finish);
  });
}
