import { useEffect, useMemo, useState } from 'react';
import { toBarNumber, withLatestPrice } from './bars';
import { BarsPanel } from './BarsPanel';
import { BuildInfo } from './BuildInfo';
import type { PriceBar } from './contracts/bars-v1';
import { defaultBarInterval, type BarInterval } from './contracts/query-parameters-v1';
import type { DemoApi } from './demoApi';
import { DemoPanel } from './DemoPanel';
import { isFrozen, newestEventTime } from './freshness';
import { FrozenNotice } from './FrozenNotice';
import { documentationUrl, repositoryUrl } from './links';
import { pricePollMilliseconds } from './liveDemo';
import { describeFailure, loading, type Load } from './load';
import { PriceTable } from './PriceTable';
import { toLatestRows, type PriceRow } from './prices';
import type { QueryApi } from './queryApi';
import { useLiveDemo } from './useLiveDemo';

const ageRefreshMilliseconds = 1000;

/**
 * A finished read and the request it answers. The page shows it only while the request is still the current one,
 * so a read that a click or Refresh has replaced shows as loading, and an effect never sets state before it awaits.
 * A request that only a poll of the live demo has replaced keeps showing the last read, so the page doesn't flicker.
 */
interface Answer<T> {
  readonly request: string;
  readonly load: Load<T>;
}

/** The props of the page: the Query API and the live demo API. */
export interface AppProps {
  readonly api: QueryApi;
  readonly demoApi: DemoApi;
}

/**
 * The page: the live demo, the latest prices, read when it opens and on Refresh, and the bars of the instrument
 * selected in the table. It polls the Query API only while the live demo runs and the tab is visible (ADR 0024);
 * otherwise only the ages count up while it is open.
 */
export function App({ api, demoApi }: AppProps) {
  const [now, setNow] = useState(() => new Date());
  const [refreshCount, setRefreshCount] = useState(0);
  const [pollCount, setPollCount] = useState(0);
  const [selectedInstrumentId, setSelectedInstrumentId] = useState<string | null>(null);
  const [barInterval, setBarInterval] = useState<BarInterval>(defaultBarInterval);
  const [prices, setPrices] = useState<Answer<PriceRow[]> | null>(null);
  const [bars, setBars] = useState<Answer<readonly PriceBar[]> | null>(null);

  useEffect(() => {
    const timer = setInterval(() => {
      setNow(new Date());
    }, ageRefreshMilliseconds);
    return () => {
      clearInterval(timer);
    };
  }, []);

  const demo = useLiveDemo(demoApi, now);
  const polling = demo.running && demo.visible;
  useEffect(() => {
    if (!polling) return;

    const timer = setInterval(() => {
      setPollCount((count) => count + 1);
    }, pricePollMilliseconds);
    return () => {
      clearInterval(timer);
    };
  }, [polling]);

  // A request is what it asks for and, after a hash, the poll within it: a poll alone keeps the last read on screen
  const pricesRequest = `${refreshCount}#${pollCount}`;
  useEffect(() => {
    const controller = new AbortController();
    void api.getLatestPrices(controller.signal).then(
      (answer) => {
        if (controller.signal.aborted) return;
        setPrices({ request: pricesRequest, load: { status: 'loaded', value: toLatestRows(answer.prices) } });
      },
      (error: unknown) => {
        if (controller.signal.aborted) return;
        setPrices({ request: pricesRequest, load: { status: 'failed', message: describeFailure(error) } });
      },
    );
    return () => {
      controller.abort();
    };
  }, [api, pricesRequest]);

  // The last-trade price of the selected instrument from the newest answer, also while Refresh reads the prices again,
  // so the bars are read again after a hash when a new bar starts and not on every poll (bars.ts)
  const lastAnswer = prices?.load.status === 'loaded' ? prices.load.value : [];
  const selectedPrice = lastAnswer
    .map((row) => row.price)
    .find((price) => price.instrumentId === selectedInstrumentId && price.priceType === 'LAST');
  const barNumber = selectedPrice ? toBarNumber(selectedPrice.eventTimeUtc, barInterval) : '';
  const barsRequest = selectedInstrumentId && `${selectedInstrumentId} ${barInterval} ${refreshCount}#${barNumber}`;
  useEffect(() => {
    if (!selectedInstrumentId || !barsRequest) return;

    const controller = new AbortController();
    void api.getBars(selectedInstrumentId, barInterval, controller.signal).then(
      (answer) => {
        if (controller.signal.aborted) return;
        setBars({ request: barsRequest, load: { status: 'loaded', value: answer.bars } });
      },
      (error: unknown) => {
        if (controller.signal.aborted) return;
        setBars({ request: barsRequest, load: { status: 'failed', message: describeFailure(error) } });
      },
    );
    return () => {
      controller.abort();
    };
  }, [api, selectedInstrumentId, barInterval, barsRequest]);

  const shownPrices = shown(prices, pricesRequest);
  const readBars = barsRequest ? shown(bars, barsRequest) : loading;
  // Memoized, as the page renders every second for the ages and the chart takes new bars as a change
  const shownBars = useMemo<Load<readonly PriceBar[]>>(
    () =>
      readBars.status === 'loaded'
        ? { status: 'loaded', value: withLatestPrice(readBars.value, selectedPrice, barInterval) }
        : readBars,
    [readBars, selectedPrice, barInterval],
  );
  const newest = shownPrices.status === 'loaded' ? newestEventTime(shownPrices.value.map((row) => row.price)) : null;

  return (
    <main>
      <h1>SignalLog</h1>
      <p>
        SignalLog is an event-driven platform on Azure, built with .NET 10, that collects futures prices of oil and gas,
        stores them and serves them through a Query API. Read how it is built in the{' '}
        <a href={documentationUrl}>documentation</a> and the <a href={repositoryUrl}>source code on GitHub</a>.
      </p>
      <p>
        Latest prices from the Query API. They load when the page opens and when you select Refresh, and every 10
        seconds while the live demo runs. Select an instrument to see its bars.
      </p>
      <DemoPanel demo={demo} />
      {newest && isFrozen(newest, now) && <FrozenNotice newest={newest} />}
      <button
        type="button"
        onClick={() => {
          setRefreshCount((count) => count + 1);
        }}
      >
        Refresh
      </button>
      {shownPrices.status === 'loading' && <p role="status">Loading the prices…</p>}
      {shownPrices.status === 'failed' && <p role="alert">{shownPrices.message}</p>}
      {shownPrices.status === 'loaded' &&
        (shownPrices.value.length > 0 ? (
          <PriceTable
            rows={shownPrices.value}
            now={now}
            selectedInstrumentId={selectedInstrumentId}
            onSelect={setSelectedInstrumentId}
          />
        ) : (
          <p>No prices yet: no adapter has sent a tick.</p>
        ))}
      {selectedInstrumentId && (
        <BarsPanel
          instrumentId={selectedInstrumentId}
          interval={barInterval}
          bars={shownBars}
          onIntervalChange={setBarInterval}
        />
      )}
      <BuildInfo commit={import.meta.env.VITE_BUILD_COMMIT} />
    </main>
  );
}

/**
 * The read to show for a request: its own answer, or, while only a poll has replaced the request, the last read that
 * asked for the same; anything else shows as loading.
 */
function shown<T>(answer: Answer<T> | null, request: string): Load<T> {
  if (answer?.request === request) return answer.load;
  if (answer?.load.status === 'loaded' && withoutPoll(answer.request) === withoutPoll(request)) return answer.load;
  return loading;
}

/** A request without its poll: the part before the hash. */
function withoutPoll(request: string): string {
  return request.slice(0, request.lastIndexOf('#'));
}
