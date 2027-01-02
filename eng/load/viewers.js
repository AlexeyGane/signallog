// Visitors of the live demo page as load, for k6 [k6-docs]: https://grafana.com/docs/k6/latest/
// One virtual user is one open page and makes the requests of the page, no more and no fewer. Measure-Load.ps1 starts
// this file and README.md describes the scenarios. What the page does is in src/SignalLog.Web/src: useLiveDemo.ts,
// useMarketData.ts, marketData.ts and firstRead.ts. Its numbers are read from its .env, so the two cannot drift apart.
import exec from 'k6/execution';
import http from 'k6/http';
import { Counter, Rate, Trend } from 'k6/metrics';
import { setTimeout } from 'k6/timers';

const settings = JSON.parse(open('./load.settings.json'));
const page = readPageNumbers(open('../../src/SignalLog.Web/.env'));

// What Measure-Load.ps1 passes
const scenario = __ENV.LOAD_SCENARIO; // open, watch or cold
const viewers = Number(__ENV.LOAD_VIEWERS);
const withChart = __ENV.LOAD_CHART === 'true';
const withDemo = __ENV.LOAD_DEMO === 'true';
const queryUrl = __ENV.LOAD_QUERY_URL;
const demoUrl = __ENV.LOAD_DEMO_URL;
const origin = __ENV.LOAD_ORIGIN;
const chosenInstrument = __ENV.LOAD_INSTRUMENT;
const summaryPath = __ENV.LOAD_SUMMARY;

const millisecondsPerSecond = 1000;
const watchMilliseconds = Number(__ENV.LOAD_SECONDS || 0) * millisecondsPerSecond;
const barMilliseconds = 60 * millisecondsPerSecond; // the bar length of the page when it opens, 1m
const tooManyRequests = 429; // [rfc-6585]: https://www.rfc-editor.org/rfc/rfc6585.html
const firstServerError = 500; // [rfc-9110]: https://www.rfc-editor.org/rfc/rfc9110.html
const requestTimeoutCode = 1050; // [k6-error-codes]: https://grafana.com/docs/k6/latest/javascript-api/error-codes/
// The browser sets no timeout for the calls of the live demo; k6 needs one, longer than every wait of the gateway
const demoTimeout = '120s';

// One set of metrics per kind of call: the gateway gives prices and bars one common limit, so which of them it refuses
// is a question of its own
const kinds = ['status', 'prices', 'bars', 'heartbeat'];
const outcomes = ['ok', 'http429', 'http4xx', 'http5xx', 'timeout', 'none'];
const answers = {};
const durations = {};
for (const kind of kinds) {
  durations[kind] = new Trend(`${kind}_ms`, true);
  answers[kind] = {};
  for (const outcome of outcomes) answers[kind][outcome] = new Counter(`${kind}_${outcome}`);
}
const pricesOk = new Rate('prices_ok_share');
const serverErrors = new Rate('server_error_share');
const pagesShown = new Rate('pages_shown_share');
const chartsShown = new Rate('charts_shown_share');
const pricesShown = new Trend('prices_shown_ms', true);
const chartShown = new Trend('chart_shown_ms', true);
const chartRefreshed = new Trend('chart_refreshed_ms', true);
const priceAge = new Trend('price_age_ms', true);
const clockOffset = new Trend('clock_offset_ms');

const limitSeconds = settings.viewers.openLimitSeconds + watchMilliseconds / millisecondsPerSecond;

export const options = {
  scenarios: {
    pages: { executor: 'per-vu-iterations', vus: viewers, iterations: 1, maxDuration: `${limitSeconds}s` },
  },
  // Only a watch stops by itself: after idle time the first answers may be HTTP 5xx, which is what an opening measures
  thresholds: scenario === 'watch'
    ? {
        server_error_share: [
          {
            threshold: `rate<${settings.stop.serverErrorShare}`,
            abortOnFail: true,
            delayAbortEval: `${settings.stop.delaySeconds}s`,
          },
        ],
      }
    : {},
  summaryTrendStats: ['count', 'min', 'med', 'p(95)', 'max'],
  userAgent: 'SignalLog-load (k6)',
};

// The first reads wake the API up, so that a warm scenario does not measure a start. A cold one must not do that
export function setup() {
  if (scenario === 'cold') return {};

  const warm = () => http.get(`${queryUrl}/prices/latest`, request(page.readTimeout));
  let answer = warm();
  for (let attempt = 1; answer.status !== 200 && attempt < 5; attempt++) answer = warm();
  if (answer.status !== 200) exec.test.abort(`The Query API does not answer: HTTP ${answer.status}`);

  const status = http.get(`${demoUrl}/status`, request(page.readTimeout));
  if (status.status !== 200) exec.test.abort(`The live demo API does not answer: HTTP ${status.status}`);
  if (status.json('running') !== withDemo) {
    exec.test.abort(withDemo ? 'The live demo does not run' : 'The live demo of somebody else runs');
  }
  return {};
}

export default async function () {
  // Visitors who watch came at different times; those of an opening come at the same one
  if (scenario === 'watch') await sleepFor(Math.random() * page.pollMilliseconds);

  const opened = Date.now();
  const viewer = { closed: false, bars: null, barsFailed: false, barNumber: null, readingBars: false };
  const status = readFirst(() => get('status', `${demoUrl}/status`, demoTimeout));
  const first = await readFirst(() => get('prices', `${queryUrl}/prices/latest`, page.readTimeout));
  pagesShown.add(first !== null);
  if (first !== null) {
    pricesShown.add(Date.now() - opened);
    notePrices(first);
  }

  if (first !== null && withChart) {
    viewer.instrument = pickInstrument(first);
    const barsRead = await readBars(viewer, first);
    if (scenario !== 'watch') {
      chartsShown.add(barsRead);
      if (barsRead) chartShown.add(Date.now() - opened);
    }
  }

  await status;
  if (scenario !== 'watch') return;

  const until = opened + watchMilliseconds;
  await Promise.all([poll(viewer, until), withDemo ? beat(until) : null]);
}

// The page reads the prices on a timer and leaves out a turn while the read before it is still under way
async function poll(viewer, until) {
  const reads = [];
  let reading = false;
  for (let turn = Date.now(); turn < until; turn += page.pollMilliseconds) {
    await sleepFor(turn - Date.now());
    if (reading) continue;

    reading = true;
    const read = (async () => {
      const answer = await get('prices', `${queryUrl}/prices/latest`, page.readTimeout);
      reading = false;
      if (answer.status !== 200) return;

      notePrices(answer);
      // marketData.ts: a new bar, or a failed read of the bars, makes the page read them again after the next prices
      const isDue = viewer.barsFailed || barNumber(viewer, answer) > viewer.barNumber;
      if (withChart && viewer.instrument && !viewer.readingBars && isDue) await readBars(viewer, answer);
    })();
    reads.push(read);
  }
  await Promise.all(reads);
}

// Every open page sends a heartbeat once a minute, each at its own time within the minute
async function beat(until) {
  let next = Date.now() + Math.random() * page.heartbeatMilliseconds;
  while (next < until) {
    await sleepFor(next - Date.now());
    record('heartbeat', await http.asyncRequest('POST', `${demoUrl}/heartbeat`, null, request(demoTimeout)));
    next += page.heartbeatMilliseconds;
  }
}

async function readBars(viewer, prices) {
  const number = barNumber(viewer, prices);
  if (number !== viewer.barNumber) viewer.dueSince = Date.now();
  viewer.barNumber = number;
  viewer.readingBars = true;
  const path = `/instruments/${encodeURIComponent(viewer.instrument)}/bars?interval=1m`;
  const answer = await get('bars', `${queryUrl}${path}`, page.readTimeout);
  viewer.readingBars = false;
  viewer.barsFailed = answer.status !== 200;
  // With its repeats: how long the chart of a visitor was behind
  if (!viewer.barsFailed) chartRefreshed.add(Date.now() - viewer.dueSince);
  return !viewer.barsFailed;
}

// The bar of the newest price. Without the demo no price moves, so the clock stands in for it: then all pages read the
// bars at the start of the same minute, as they do when one tick opens a bar for everybody
function barNumber(viewer, prices) {
  const time = withDemo ? newestTime(prices, viewer.instrument) : Date.now();
  return Math.floor(time / barMilliseconds);
}

// firstRead.ts: up to three tries, with a random pause of one to two times the shortest one
async function readFirst(read) {
  for (let attempt = 1; ; attempt++) {
    const answer = await read();
    if (answer.status === 200) return answer;

    const noAnswer = answer.status === 0 && answer.error_code !== requestTimeoutCode;
    const isTemporary = noAnswer || answer.status === tooManyRequests || answer.status >= firstServerError;
    if (attempt >= page.firstReadAttempts || !isTemporary) return null;

    await sleepFor(page.firstReadPauseMilliseconds * (1 + Math.random()));
  }
}

async function get(kind, url, timeout) {
  const answer = await http.asyncRequest('GET', url, null, request(timeout));
  record(kind, answer);
  return answer;
}

function record(kind, answer) {
  const outcome = describe(answer);
  answers[kind][outcome].add(1);
  durations[kind].add(answer.timings.duration);
  serverErrors.add(outcome === 'http5xx' || outcome === 'timeout' || outcome === 'none');
  if (kind === 'prices') pricesOk.add(outcome === 'ok');

  // How far the clock of the gateway is ahead of this one. The header is written with the answer and has whole seconds,
  // so half a second is added: only the median over many answers counts
  const date = Date.parse(answer.headers.Date);
  if (date) clockOffset.add(date + millisecondsPerSecond / 2 - Date.now());
}

function describe(answer) {
  if (answer.status === 0) return answer.error_code === requestTimeoutCode ? 'timeout' : 'none';
  if (answer.status === tooManyRequests) return 'http429';
  if (answer.status >= firstServerError) return 'http5xx';
  return answer.status === 200 ? 'ok' : 'http4xx';
}

function notePrices(answer) {
  if (withDemo) priceAge.add(Date.now() - newestTime(answer, null));
}

function lastTrades(answer) {
  return answer.json('prices').filter((price) => price.priceType === 'LAST');
}

function newestTime(answer, instrument) {
  const prices = lastTrades(answer).filter((price) => instrument === null || price.instrumentId === instrument);
  return Math.max(...prices.map((price) => Date.parse(price.eventTimeUtc)));
}

// The instrument that the run names, or the one with the newest price, which is the live one
function pickInstrument(answer) {
  if (chosenInstrument) return chosenInstrument;

  const time = newestTime(answer, null);
  return lastTrades(answer).find((price) => Date.parse(price.eventTimeUtc) === time).instrumentId;
}

function request(timeout) {
  // The gateway answers only the origins of its CORS policy; the browser sends this header by itself
  return { headers: { Origin: origin, 'Accept-Encoding': 'gzip' }, timeout };
}

function sleepFor(milliseconds) {
  return new Promise((resolve) => setTimeout(resolve, Math.max(0, milliseconds)));
}

function readPageNumbers(text) {
  const values = {};
  for (const line of text.split('\n')) {
    const match = /^(VITE_[A-Z_]+)=(\d+)\s*$/.exec(line);
    if (match) values[match[1]] = Number(match[2]);
  }
  const read = (name) => {
    if (!(values[name] > 0)) throw new Error(`${name} is not in the .env of the web UI.`);
    return values[name];
  };
  return {
    pollMilliseconds: read('VITE_PRICE_POLL_SECONDS') * 1000,
    heartbeatMilliseconds: read('VITE_HEARTBEAT_SECONDS') * 1000,
    readTimeout: `${read('VITE_READ_TIMEOUT_SECONDS')}s`,
    firstReadAttempts: read('VITE_FIRST_READ_ATTEMPTS'),
    firstReadPauseMilliseconds: read('VITE_FIRST_READ_PAUSE_SECONDS') * 1000,
  };
}

export function handleSummary(data) {
  const values = {};
  for (const [name, metric] of Object.entries(data.metrics)) values[name] = metric.values;
  return { [summaryPath]: JSON.stringify(values, null, 2) };
}
