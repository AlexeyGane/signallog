import { describe, expect, it, vi } from 'vitest';
import { createDemoApi, DemoApiError } from './demoApi';
import { demoSpentSample } from './fixture';

const baseUrl = 'https://apim.example.net/demo/v1';

/** A fetch that answers every request with the body and the status. */
function fakeFetch(body: unknown, status = 200) {
  return vi.fn<typeof fetch>(() => Promise.resolve(Response.json(body, { status })));
}

describe('createDemoApi', () => {
  it('reads the status with GET', async () => {
    const fetchResponse = fakeFetch(demoSpentSample);

    const answer = await createDemoApi(baseUrl, fetchResponse).getStatus(new AbortController().signal);

    expect(answer).toEqual({ status: demoSpentSample, refused: false });
    expect(fetchResponse.mock.calls[0]?.[0]).toBe(`${baseUrl}/status`);
    expect(fetchResponse.mock.calls[0]?.[1]?.method).toBe('GET');
  });

  it('starts and sends heartbeats with POST, without a body or headers of its own', async () => {
    const fetchResponse = fakeFetch(demoSpentSample);
    const api = createDemoApi(baseUrl, fetchResponse);

    await api.start(new AbortController().signal);
    await api.heartbeat(new AbortController().signal);

    expect(fetchResponse.mock.calls.map((call) => call[0])).toEqual([`${baseUrl}/start`, `${baseUrl}/heartbeat`]);
    for (const call of fetchResponse.mock.calls) {
      expect(call[1]?.method).toBe('POST');
      expect(call[1]?.body).toBeUndefined();
      expect(call[1]?.headers).toBeUndefined();
    }
  });

  it.each([403, 409])('takes HTTP %i as a refusal with the status', async (status) => {
    const answer = await createDemoApi(baseUrl, fakeFetch(demoSpentSample, status)).start(new AbortController().signal);

    expect(answer).toEqual({ status: demoSpentSample, refused: true });
  });

  it('fails with the status code of any other answer', async () => {
    const api = createDemoApi(baseUrl, fakeFetch({}, 429));

    await expect(api.start(new AbortController().signal)).rejects.toThrow(DemoApiError);
    await expect(api.start(new AbortController().signal)).rejects.toThrow(
      'The live demo API answered HTTP 429 to /start.',
    );
  });
});
