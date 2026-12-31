import { useEffect, useReducer, useState } from 'react';
import { BarsPanel } from './BarsPanel';
import { BuildInfo } from './BuildInfo';
import type { DemoApi } from './demoApi';
import { initialTimeline, reduceTimeline } from './demoTimeline';
import { ComparisonPanel } from './ComparisonPanel';
import { DemoPanel } from './DemoPanel';
import { EngineerNotes } from './EngineerNotes';
import { EventLog } from './EventLog';
import { isFrozen, newestEventTime } from './freshness';
import { FrozenNotice } from './FrozenNotice';
import { Introduction } from './Introduction';
import { firstAnswerMilliseconds, waitNoticeMilliseconds } from './liveDemo';
import { chartInstrumentIds } from './marketData';
import { PriceTable } from './PriceTable';
import type { QueryApi } from './queryApi';
import { ReadFailure } from './ReadFailure';
import { useLiveDemo } from './useLiveDemo';
import { useMarketData } from './useMarketData';
import { WaitProgress } from './WaitProgress';

const ageRefreshMilliseconds = 1000;

/** The props of the page: the Query API and the live demo API. */
export interface AppProps {
  readonly api: QueryApi;
  readonly demoApi: DemoApi;
}

/**
 * The page: what SignalLog is, the live demo with its event log, the latest prices, the chart of the instruments
 * selected in the table and the notes for an engineer. The data updates by itself while the live demo runs and the tab
 * is visible (useMarketData.ts, ADR 0024); otherwise only the ages count up while the page is open.
 */
export function App({ api, demoApi }: AppProps) {
  const [now, setNow] = useState(() => new Date());
  const [openedAt] = useState(() => now.getTime());
  const [showExpired, setShowExpired] = useState(false);
  const [timeline, report] = useReducer(reduceTimeline, initialTimeline);

  useEffect(() => {
    const timer = setInterval(() => {
      const time = new Date();
      setNow(time);
      report({ type: 'clockTicked', at: time.getTime() });
    }, ageRefreshMilliseconds);
    return () => {
      clearInterval(timer);
    };
  }, []);

  const demo = useLiveDemo(demoApi, now, report);
  const market = useMarketData(api, demo, report);
  const { prices, selection, bars, comparison } = market.data;
  const newest = prices.value && newestEventTime(prices.value.map((row) => row.price));
  const expiredCount = prices.value?.filter((row) => row.expired).length ?? 0;

  // The first answers: a read of the prices that the visitor makes again counts from its own start
  const pricesUnread = prices.value === null && prices.failure === null;
  const waitsSince = pricesUnread ? (timeline.readSince ?? openedAt) : openedAt;
  const waitsForAnswer = pricesUnread || demo.answer.status === 'loading';

  return (
    <main>
      <h1>SignalLog</h1>
      <Introduction />
      {waitsForAnswer && now.getTime() - waitsSince >= waitNoticeMilliseconds && (
        <WaitProgress
          since={waitsSince}
          now={now}
          estimateMilliseconds={firstAnswerMilliseconds}
          text="Waking up the service."
          expected="Answer in about"
          lateText="This takes longer than usual. The page is still waiting for an answer."
        />
      )}
      <DemoPanel demo={demo} now={now} timeline={timeline} />
      <EventLog entries={timeline.entries} />
      {newest && isFrozen(newest, now) && <FrozenNotice newest={newest} />}
      {prices.failure !== null && (
        <ReadFailure message={prices.failure} onRetry={market.polling ? null : market.retryPrices} />
      )}
      {prices.value !== null &&
        (prices.value.length > 0 ? (
          <>
            <p>Select an instrument to see its chart, or tick two or more to compare them in percent.</p>
            <PriceTable
              rows={showExpired ? prices.value : prices.value.filter((row) => !row.expired)}
              now={now}
              moves={market.data.moves}
              chartInstrumentIds={chartInstrumentIds(market.data)}
              onSelect={market.selectInstrument}
              onToggle={market.toggleInstrument}
            />
            {expiredCount > 0 && (
              <button
                type="button"
                className="show-expired"
                aria-expanded={showExpired}
                onClick={() => {
                  setShowExpired((shown) => !shown);
                }}
              >
                {showExpired ? 'Hide expired' : 'Show expired'}
              </button>
            )}
          </>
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
      <EngineerNotes />
      <BuildInfo commit={import.meta.env.VITE_BUILD_COMMIT} />
    </main>
  );
}
