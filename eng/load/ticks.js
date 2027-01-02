// Price ticks in envelopes at a fixed rate, for k6 [k6-docs]: https://grafana.com/docs/k6/latest/
// They go to the ingress locally and to the gateway on prod, as those of the adapter do, but without the generator, so
// the rate may be higher than it allows and no app setting and no minute of the live demo is needed. README.md says
// what this measures and what it does not. Measure-Load.ps1 starts it.
import crypto from 'k6/crypto';
import exec from 'k6/execution';
import http from 'k6/http';
import { Counter, Gauge, Trend } from 'k6/metrics';

const settings = JSON.parse(open('./load.settings.json')).ticks;
const rate = Number(__ENV.LOAD_RATE);
const seconds = Number(__ENV.LOAD_SECONDS);
const url = __ENV.LOAD_TICKS_URL;
// In the environment and never on a command line, which other programs can read
const token = __ENV.LOAD_TOKEN;

// The interval of the adapter, shorter only when an envelope would hold more ticks than the gateway lets through
const envelopesPerSecond = Math.max(settings.envelopesPerSecond, Math.ceil(rate / settings.maxTicksPerEnvelope));
// Enough senders for answers of up to 5 seconds; a slower ingress shows as dropped_iterations
const senders = envelopesPerSecond * 5;
// Six times what the senders allow for, an assumption: an awake ingress that needs longer is down
const answerTimeoutSeconds = 30;
// After idle time the ingress of prod answered most envelopes within 24 seconds and five not within 30, measured on
// 2027-01-02. Two tries of a minute each are far above that and still end soon when something is really wrong
const wakeTries = 2;
const wakeTimeoutSeconds = 60;

const sent = new Counter('ticks_sent');
const accepted = new Counter('ticks_accepted');
const rejected = new Counter('ticks_rejected');
const refused = new Counter('envelopes_refused');
// The largest value is the time of the newest tick of the run
const eventTime = new Gauge('event_time_ms');
const answerTime = new Trend('envelope_ms', true);

export const options = {
  scenarios: {
    envelopes: {
      executor: 'constant-arrival-rate',
      rate: envelopesPerSecond,
      timeUnit: '1s',
      duration: `${seconds}s`,
      preAllocatedVUs: senders,
      maxVUs: senders,
    },
  },
  thresholds: {
    // A refused envelope means a wrong body, a token that has ended or an ingress that is down: stop at once
    envelopes_refused: [{ threshold: 'count<1', abortOnFail: true }],
    ticks_rejected: [{ threshold: 'count<1', abortOnFail: true }],
  },
  // k6 gives setup one minute, less than all tries together
  setupTimeout: `${(wakeTries + 1) * wakeTimeoutSeconds}s`,
  summaryTrendStats: ['count', 'min', 'med', 'p(95)', 'max'],
  userAgent: 'SignalLog-load (k6)',
};

// One tick wakes an idle ingress before the rate starts: otherwise the first envelopes wait together for instances that
// are still starting, time out and end the run. Its answer time stays out of envelope_ms
export function setup() {
  const now = Date.now();
  const traceparent = createTraceparent();
  for (let attempt = 1; attempt <= wakeTries; attempt++) {
    const answer = send([createTick(0, now, traceparent)], traceparent, wakeTimeoutSeconds);
    if (answer.status === 202) {
      sent.add(1);
      accepted.add(answer.json('accepted'));
      rejected.add(answer.json('rejected'));
      console.log(`the ingress is awake, its first answer took ${Math.round(answer.timings.duration)} ms`);
      return;
    }
    console.error(`try ${attempt} of ${wakeTries}: HTTP ${answer.status} ${answer.error} ${answer.body}`);
  }
  throw new Error('The ingress did not answer, so the measurement did not start.');
}

export default function () {
  const index = exec.scenario.iterationInTest;
  // Whole ticks that add up to the rate, also when it is no multiple of the envelopes
  const from = Math.floor((index * rate) / envelopesPerSecond);
  const to = Math.floor(((index + 1) * rate) / envelopesPerSecond);
  const now = Date.now();
  const traceparent = createTraceparent();
  const spacing = 1000 / rate;
  const envelope = [];
  for (let number = from; number < to; number++) {
    envelope.push(createTick(number, Math.floor(now - (to - 1 - number) * spacing), traceparent));
  }

  const answer = send(envelope, traceparent, answerTimeoutSeconds);
  sent.add(envelope.length);
  answerTime.add(answer.timings.duration);
  if (answer.status === 202) {
    accepted.add(answer.json('accepted'));
    rejected.add(answer.json('rejected'));
    eventTime.add(Date.parse(envelope[envelope.length - 1].data.eventTimeUtc));
  } else {
    refused.add(1);
    console.error(`HTTP ${answer.status} ${answer.error} ${answer.body}`);
  }
}

function send(envelope, traceparent, timeoutSeconds) {
  const headers = { 'Content-Type': 'application/cloudevents-batch+json', traceparent };
  if (token) headers.Authorization = `Bearer ${token}`;
  return http.post(url, JSON.stringify(envelope), { headers, timeout: `${timeoutSeconds}s` });
}

function createTraceparent() {
  return `00-${randomHex(16)}-${randomHex(8)}-01`;
}

function createTick(number, time, traceparent) {
  const instrument = settings.instruments[number % settings.instruments.length];
  const eventTime = new Date(time).toISOString();
  // A step up and a step down around the price, so that every tick has a new price on the grid of the product
  const steps = Math.floor(number / settings.instruments.length) % 2;
  return {
    specversion: '1.0',
    id: createEventId(time),
    source: '/adapters/load-test',
    type: 'signallog.price.tick.v1',
    time: eventTime,
    datacontenttype: 'application/json',
    dataschema: 'https://raw.githubusercontent.com/AlexeyGane/signallog/main/contracts/schemas/price-tick/v1.json',
    traceparent,
    data: {
      instrumentId: instrument.instrumentId,
      price: Number((instrument.price + steps * instrument.step).toFixed(3)),
      currency: instrument.currency,
      unit: instrument.unit,
      priceType: 'LAST',
      eventTimeUtc: eventTime,
      sourceKind: 'REPLAY',
    },
  };
}

// UUID version 7 [rfc-9562]: https://www.rfc-editor.org/rfc/rfc9562.html, as the contract asks: 48 bits of time, the
// version 7, 12 random bits, the variant (binary 10, so 8 to b in hexadecimal) and 62 random bits
function createEventId(time) {
  const stamp = time.toString(16).padStart(12, '0');
  const random = randomHex(10);
  const variant = ((parseInt(random[3], 16) & 3) | 8).toString(16);
  const groups = [stamp.slice(0, 8), stamp.slice(8), `7${random.slice(0, 3)}`, `${variant}${random.slice(4, 7)}`];
  return [...groups, random.slice(7, 19)].join('-');
}

function randomHex(bytes) {
  return Array.from(new Uint8Array(crypto.randomBytes(bytes)), (byte) => byte.toString(16).padStart(2, '0')).join('');
}

export function handleSummary(data) {
  const values = {};
  for (const [name, metric] of Object.entries(data.metrics)) values[name] = metric.values;
  return { [__ENV.LOAD_SUMMARY]: JSON.stringify(values, null, 2) };
}
