import { useCallback, useEffect, useRef, useState, useSyncExternalStore } from 'react';
import type { DemoAnswer, DemoApi } from './demoApi';
import { describeOutcome, type ReportEvent } from './demoTimeline';
import { readFirst } from './firstRead';
import { activityEvents, describeDemoFailure, heartbeatIntervalMilliseconds, isIdle, isRunning } from './liveDemo';
import { loading, type Load } from './load';

// The time of the last activity is kept to the second it matters: a pointer that moves keeps it within this much, so
// the page does not render again on every move
const activityResolutionMilliseconds = 5 * 1000;

function subscribeToVisibility(onChange: () => void): () => void {
  document.addEventListener('visibilitychange', onChange);
  return () => {
    document.removeEventListener('visibilitychange', onChange);
  };
}

function isDocumentVisible(): boolean {
  return document.visibilityState === 'visible';
}

/** What the page knows of the live demo, and how it starts it. */
export interface LiveDemo {
  /** The last answer of the live demo API, or the read that is under way or failed. */
  readonly answer: Load<DemoAnswer>;

  /** True while the demo runs at the moment now. */
  readonly running: boolean;

  /** True when the visitor has been away for the idle time: the tab sends no heartbeats. */
  readonly idle: boolean;

  /** True while the document is visible (Page Visibility API). */
  readonly visible: boolean;

  /** True while a start is under way, so the button can't send it twice. */
  readonly starting: boolean;

  /** Starts the live demo, or joins the one that runs, and counts as activity. */
  readonly start: () => void;
}

/**
 * The live demo as ADR 0024 decides it for the browser: reads its status when the page opens, starts it on request,
 * and sends a heartbeat once a minute, and at once when the tab becomes visible again, but only while the demo runs,
 * the tab is visible and the visitor is not idle. A hidden or forgotten tab sends nothing, so the server ends the lease
 * within its heartbeat window. The server checks every limit again; the browser's checks only save money. The hook
 * reports the start and the end of the demo for the event log (demoTimeline.ts).
 */
export function useLiveDemo(api: DemoApi, now: Date, report: ReportEvent): LiveDemo {
  const [answer, setAnswer] = useState<Load<DemoAnswer>>(loading);
  const [starting, setStarting] = useState(false);
  // The event alone is not enough: a page can become visible without one. React also compares the snapshot on every
  // render, and the clock of the page (now) renders it every second, so a missed event is made good within a second
  const visible = useSyncExternalStore(subscribeToVisibility, isDocumentVisible);
  const [lastActivity, setLastActivity] = useState(() => new Date());
  const lastHeartbeat = useRef(0);

  useEffect(() => {
    const controller = new AbortController();
    void readFirst(() => api.getStatus(controller.signal), controller.signal).then(
      (read) => {
        if (!controller.signal.aborted) setAnswer({ status: 'loaded', value: read });
      },
      (error: unknown) => {
        if (!controller.signal.aborted) setAnswer({ status: 'failed', message: describeDemoFailure(error) });
      },
    );
    return () => {
      controller.abort();
    };
  }, [api]);

  useEffect(() => {
    const onActivity = () => {
      setLastActivity((last) => {
        const time = Date.now();
        return time - last.getTime() < activityResolutionMilliseconds ? last : new Date(time);
      });
    };
    for (const name of activityEvents) window.addEventListener(name, onActivity, { passive: true });
    return () => {
      for (const name of activityEvents) window.removeEventListener(name, onActivity);
    };
  }, []);

  const running = answer.status === 'loaded' && isRunning(answer.value.status, now);
  // Only a running demo has an idle visitor: the idle time comes with every status
  const idle = running && isIdle(lastActivity, now, answer.value.status.idleAfterSeconds);

  useEffect(() => {
    report({ type: 'watchChanged', at: Date.now(), running, visible });
  }, [report, running, visible]);

  useEffect(() => {
    if (!running || !visible || idle) return;

    const controller = new AbortController();
    const beat = () => {
      lastHeartbeat.current = Date.now();
      void api.heartbeat(controller.signal).then(
        (read) => {
          if (!controller.signal.aborted) setAnswer({ status: 'loaded', value: read });
        },
        () => {
          // A lost heartbeat is not shown: the next one comes within the heartbeat window, and the lease ends by itself
          // if none does
        },
      );
    };

    // At once when the tab has become visible or the visitor is back, unless a start or a heartbeat has just been sent
    if (Date.now() - lastHeartbeat.current >= heartbeatIntervalMilliseconds) beat();
    const timer = setInterval(beat, heartbeatIntervalMilliseconds);
    return () => {
      clearInterval(timer);
      controller.abort();
    };
  }, [api, running, visible, idle]);

  const start = useCallback(() => {
    setLastActivity(new Date());
    setStarting(true);
    lastHeartbeat.current = Date.now();
    report({ type: 'startRequested', at: Date.now() });
    void api
      .start(new AbortController().signal)
      .then(
        (read) => {
          setAnswer({ status: 'loaded', value: read });
          report({ type: 'startAnswered', at: Date.now(), running: read.status.running });
        },
        (error: unknown) => {
          setAnswer({ status: 'failed', message: describeDemoFailure(error) });
          report({ type: 'startFailed', at: Date.now(), outcome: describeOutcome(error) });
        },
      )
      .finally(() => {
        setStarting(false);
      });
  }, [api, report]);

  return { answer, running, idle, visible, starting, start };
}
