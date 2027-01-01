import { useCallback, useEffect, useReducer, useRef } from 'react';
import type { BarInterval } from './contracts/query-parameters-v1';
import { describeOutcome, type ReportEvent } from './demoTimeline';
import { readFirst } from './firstRead';
import { lastReadDelayMilliseconds, pricePollMilliseconds } from './liveDemo';
import { describeFailure } from './load';
import { newestEventTime } from './freshness';
import { initialMarketData, reduceMarketData, type MarketData } from './marketData';
import type { QueryApi } from './queryApi';
import type { LiveDemo } from './useLiveDemo';

/** The data of the page and what the visitor can do with it. */
export interface LiveMarketData {
  readonly data: MarketData;

  /** True while the page reads the prices by itself, so a failed read needs no retry by hand. */
  readonly polling: boolean;
  readonly selectInstrument: (instrumentId: string) => void;
  /** Adds the instrument to the chart, or takes it off. */
  readonly toggleInstrument: (instrumentId: string) => void;
  readonly selectInterval: (interval: BarInterval) => void;
  readonly retryPrices: () => void;
  readonly retryBars: () => void;
}

/**
 * The prices and the bars of the page. They are read when the page opens and an instrument is selected. While the live
 * demo runs and the tab is visible, one timer reads the latest prices, at once and then every pricePollMilliseconds,
 * and the bars are read again only when a new bar starts, those of a comparison in one request for what is new. After
 * the demo has stopped the prices are read once more, and then the page leaves the Query API alone (ADR 0024). The hook
 * reports each read of the prices for the event log (demoTimeline.ts), which needs no request of its own.
 */
export function useMarketData(
  api: QueryApi,
  { running, visible }: Pick<LiveDemo, 'running' | 'visible'>,
  report: ReportEvent,
): LiveMarketData {
  const [data, dispatch] = useReducer(reduceMarketData, initialMarketData);
  const priceRead = useRef<AbortController | null>(null);
  const lastReadDue = useRef(false);
  const pricesKnown = useRef(false);

  // A read that is under way is not replaced: when the API takes longer than the timer, for example at a cold start,
  // a new read on every tick would cancel the one before it and no answer would ever arrive. Until the page has prices,
  // a read that fails for a while is repeated (firstRead.ts); after that the next poll makes up for it
  const readPrices = useCallback(() => {
    if (priceRead.current) return;

    const controller = new AbortController();
    priceRead.current = controller;
    report({ type: 'priceReadStarted', at: Date.now() });
    const read = () => api.getLatestPrices(controller.signal);
    const onRepeat = (error: unknown) => {
      report({ type: 'priceReadRepeated', at: Date.now(), outcome: describeOutcome(error) });
    };
    void (pricesKnown.current ? read() : readFirst(read, controller.signal, onRepeat)).then(
      (answer) => {
        if (controller.signal.aborted) return;
        priceRead.current = null;
        pricesKnown.current = true;
        dispatch({ type: 'pricesRead', prices: answer.prices });
        report({ type: 'pricesRead', at: Date.now(), newest: newestEventTime(answer.prices)?.getTime() ?? null });
      },
      (error: unknown) => {
        if (controller.signal.aborted) return;
        priceRead.current = null;
        dispatch({ type: 'pricesFailed', message: describeFailure(error) });
        report({ type: 'priceReadFailed', at: Date.now(), outcome: describeOutcome(error) });
      },
    );
  }, [api, report]);

  useEffect(() => {
    readPrices();
    return () => {
      priceRead.current?.abort();
      priceRead.current = null;
    };
  }, [readPrices]);

  // The arrows and the changes of the table count from the first new price of the demo that runs now
  useEffect(() => {
    if (running) dispatch({ type: 'demoStarted' });
  }, [running]);

  useEffect(() => {
    if (!visible) return;

    if (running) {
      lastReadDue.current = true;
      readPrices();
      const timer = setInterval(readPrices, pricePollMilliseconds);
      return () => {
        clearInterval(timer);
      };
    }

    if (!lastReadDue.current) return;

    const timer = setTimeout(() => {
      lastReadDue.current = false;
      readPrices();
    }, lastReadDelayMilliseconds);
    return () => {
      clearTimeout(timer);
    };
  }, [readPrices, running, visible]);

  // The reducer makes the request of the candles: for another chart, when a new bar starts and after a failed read
  // (marketData.ts)
  const { barsRequest } = data;
  useEffect(() => {
    if (!barsRequest) return;

    const controller = new AbortController();
    void api.getBars(barsRequest.instrumentId, barsRequest.interval, controller.signal).then(
      (answer) => {
        if (!controller.signal.aborted) dispatch({ type: 'barsRead', bars: answer.bars });
      },
      (error: unknown) => {
        if (!controller.signal.aborted) dispatch({ type: 'barsFailed', message: describeFailure(error) });
      },
    );
    return () => {
      controller.abort();
    };
  }, [api, barsRequest]);

  // The reducer makes the request of a comparison: for another set of instruments or another bar length, when a new bar
  // starts and after a failed read (comparison.ts)
  const request = data.comparison?.request ?? null;
  useEffect(() => {
    if (!request) return;

    const controller = new AbortController();
    void api.getBarSeries(request.instrumentIds, request.interval, request.since, controller.signal).then(
      (answer) => {
        if (!controller.signal.aborted) dispatch({ type: 'seriesRead', request, series: answer.series });
      },
      (error: unknown) => {
        if (!controller.signal.aborted) dispatch({ type: 'seriesFailed', request, message: describeFailure(error) });
      },
    );
    return () => {
      controller.abort();
    };
  }, [api, request]);

  return {
    data,
    polling: running && visible,
    selectInstrument: (instrumentId) => {
      dispatch({ type: 'instrumentSelected', instrumentId });
    },
    toggleInstrument: (instrumentId) => {
      dispatch({ type: 'instrumentToggled', instrumentId });
    },
    selectInterval: (interval) => {
      dispatch({ type: 'intervalSelected', interval });
    },
    retryPrices: () => {
      dispatch({ type: 'pricesRetried' });
      readPrices();
    },
    retryBars: () => {
      dispatch({ type: 'barsRetried' });
    },
  };
}
