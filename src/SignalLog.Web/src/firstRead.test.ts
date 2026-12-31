import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { DemoApiError } from './demoApi';
import { firstReadAttempts, firstReadPauseMilliseconds, readFirst } from './firstRead';
import { QueryApiError } from './queryApi';

const gatewayTimeout = new QueryApiError('/prices/latest', 504);

describe('readFirst', () => {
  beforeEach(() => {
    vi.useFakeTimers();
  });

  afterEach(() => {
    vi.useRealTimers();
    vi.restoreAllMocks();
  });

  it.each([
    ['the gateway gave up', gatewayTimeout],
    ['the gateway let no more calls through', new DemoApiError('/status', 429)],
    ['no answer came', new TypeError('Failed to fetch')],
  ])('reads again when %s', async (_, error) => {
    const read = vi.fn<() => Promise<string>>().mockRejectedValueOnce(error).mockResolvedValue('prices');
    const onRepeat = vi.fn();

    const answer = readFirst(read, new AbortController().signal, onRepeat);
    await vi.advanceTimersByTimeAsync(2 * firstReadPauseMilliseconds);

    expect(await answer).toBe('prices');
    expect(read).toHaveBeenCalledTimes(2);
    expect(onRepeat).toHaveBeenCalledExactlyOnceWith(error);
  });

  it('gives up after the last attempt', async () => {
    const read = vi.fn<() => Promise<string>>().mockRejectedValue(gatewayTimeout);

    const answer = expect(readFirst(read, new AbortController().signal)).rejects.toBe(gatewayTimeout);
    await vi.advanceTimersByTimeAsync(2 * firstReadPauseMilliseconds * firstReadAttempts);

    await answer;
    expect(read).toHaveBeenCalledTimes(firstReadAttempts);
  });

  it.each([
    ['the request is wrong', new QueryApiError('/prices/latest', 404)],
    ['the page itself stopped waiting', new DOMException('The read took too long.', 'TimeoutError')],
  ])('does not read again when %s', async (_, error) => {
    const read = vi.fn<() => Promise<string>>().mockRejectedValue(error);

    await expect(readFirst(read, new AbortController().signal)).rejects.toBe(error);
    expect(read).toHaveBeenCalledOnce();
  });

  it('spreads the visitors over a pause of one to two times the shortest one', async () => {
    vi.spyOn(Math, 'random').mockReturnValue(0.5);
    const read = vi.fn<() => Promise<string>>().mockRejectedValueOnce(gatewayTimeout).mockResolvedValue('prices');

    const answer = readFirst(read, new AbortController().signal);
    await vi.advanceTimersByTimeAsync(1.5 * firstReadPauseMilliseconds - 1);
    expect(read).toHaveBeenCalledOnce();

    await vi.advanceTimersByTimeAsync(1);
    expect(await answer).toBe('prices');
  });

  it('does not read again after the page has been left', async () => {
    const controller = new AbortController();
    const read = vi.fn<() => Promise<string>>().mockRejectedValue(gatewayTimeout);

    const answer = expect(readFirst(read, controller.signal)).rejects.toMatchObject({ name: 'AbortError' });
    await vi.advanceTimersByTimeAsync(1);
    controller.abort();

    await answer;
    expect(read).toHaveBeenCalledOnce();
  });
});
