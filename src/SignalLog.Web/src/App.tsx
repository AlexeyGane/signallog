import { useEffect, useState } from 'react';
import { BarsPanel } from './BarsPanel';
import { BuildInfo } from './BuildInfo';
import type { PriceBar } from './contracts/bars-v1';
import { defaultBarInterval, type BarInterval } from './contracts/query-parameters-v1';
import { isFrozen, newestEventTime } from './freshness';
import { FrozenNotice } from './FrozenNotice';
import { documentationUrl, repositoryUrl } from './links';
import { describeFailure, loading, type Load } from './load';
import { PriceTable } from './PriceTable';
import { toLatestRows, type PriceRow } from './prices';
import type { QueryApi } from './queryApi';

const ageRefreshMilliseconds = 1000;

/**
 * A finished read and the request it answers. The page shows it only while the request is still the current one,
 * so a read that a click or Refresh has replaced shows as loading, and an effect never sets state before it awaits.
 */
interface Answer<T> {
  readonly request: string;
  readonly load: Load<T>;
}

/**
 * The page: the latest prices, read when it opens and on Refresh, and the bars of the instrument selected in the
 * table. It does not poll the Query API (ADR 0024): only the ages count up while it is open.
 */
export function App({ api }: { readonly api: QueryApi }) {
  const [now, setNow] = useState(() => new Date());
  const [refreshCount, setRefreshCount] = useState(0);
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

  const pricesRequest = String(refreshCount);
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

  const barsRequest = selectedInstrumentId && `${selectedInstrumentId} ${barInterval} ${pricesRequest}`;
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

  const shownPrices = prices?.request === pricesRequest ? prices.load : loading;
  const shownBars = bars?.request === barsRequest ? bars.load : loading;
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
        Latest prices from the Query API. They load when the page opens and when you select Refresh. Select an
        instrument to see its bars.
      </p>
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
