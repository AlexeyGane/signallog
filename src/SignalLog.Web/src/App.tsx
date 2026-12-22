import { useEffect, useState } from 'react';
import { BarsPanel } from './BarsPanel';
import { BuildInfo } from './BuildInfo';
import type { DemoApi } from './demoApi';
import { ComparisonPanel } from './ComparisonPanel';
import { DemoPanel } from './DemoPanel';
import { isFrozen, newestEventTime } from './freshness';
import { FrozenNotice } from './FrozenNotice';
import { documentationUrl, repositoryUrl } from './links';
import { chartInstrumentIds } from './marketData';
import { PriceTable } from './PriceTable';
import type { QueryApi } from './queryApi';
import { ReadFailure } from './ReadFailure';
import { useLiveDemo } from './useLiveDemo';
import { useMarketData } from './useMarketData';

const ageRefreshMilliseconds = 1000;

/** The props of the page: the Query API and the live demo API. */
export interface AppProps {
  readonly api: QueryApi;
  readonly demoApi: DemoApi;
}

/**
 * The page: the live demo, the latest prices and the chart of the instruments selected in the table. The data updates by
 * itself while the live demo runs and the tab is visible (useMarketData.ts, ADR 0024); otherwise only the ages count up
 * while the page is open.
 */
export function App({ api, demoApi }: AppProps) {
  const [now, setNow] = useState(() => new Date());

  useEffect(() => {
    const timer = setInterval(() => {
      setNow(new Date());
    }, ageRefreshMilliseconds);
    return () => {
      clearInterval(timer);
    };
  }, []);

  const demo = useLiveDemo(demoApi, now);
  const market = useMarketData(api, demo);
  const { prices, selection, bars, comparison } = market.data;
  const newest = prices.value && newestEventTime(prices.value.map((row) => row.price));

  return (
    <main>
      <h1>SignalLog</h1>
      <p>
        SignalLog is an event-driven platform on Azure, built with .NET 10, that collects futures prices of oil and gas,
        stores them and serves them through a Query API. Read how it is built in the{' '}
        <a href={documentationUrl}>documentation</a> and the <a href={repositoryUrl}>source code on GitHub</a>.
      </p>
      <p>
        Latest prices from the Query API. They load when the page opens and update by themselves while the live demo
        runs. Select an instrument to see its bars, or tick two or more to compare them in percent.
      </p>
      <DemoPanel demo={demo} />
      {newest && isFrozen(newest, now) && <FrozenNotice newest={newest} />}
      {prices.value === null && prices.failure === null && <p role="status">Loading the prices…</p>}
      {prices.failure !== null && (
        <ReadFailure message={prices.failure} onRetry={market.polling ? null : market.retryPrices} />
      )}
      {prices.value !== null &&
        (prices.value.length > 0 ? (
          <PriceTable
            rows={prices.value}
            now={now}
            chartInstrumentIds={chartInstrumentIds(market.data)}
            onSelect={market.selectInstrument}
            onToggle={market.toggleInstrument}
          />
        ) : (
          <p>No prices yet: no adapter has sent a tick.</p>
        ))}
      {selection && (
        <BarsPanel
          instrumentId={selection.instrumentId}
          interval={selection.interval}
          bars={bars}
          onIntervalChange={market.selectInterval}
          onRetry={market.polling ? null : market.retryBars}
        />
      )}
      {comparison && (
        <ComparisonPanel
          comparison={comparison}
          onIntervalChange={market.selectInterval}
          onRetry={market.polling ? null : market.retryBars}
        />
      )}
      <BuildInfo commit={import.meta.env.VITE_BUILD_COMMIT} />
    </main>
  );
}
