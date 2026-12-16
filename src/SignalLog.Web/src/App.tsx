import { useEffect, useState } from 'react';
import { BuildInfo } from './BuildInfo';
import { fixtureEvents } from './fixture';
import { PriceTable } from './PriceTable';
import { toRows } from './prices';

const rows = toRows(fixtureEvents);
const ageRefreshMilliseconds = 1000;

export function App() {
  // The ages count up while the page is open
  const [now, setNow] = useState(() => new Date());
  useEffect(() => {
    const timer = setInterval(() => {
      setNow(new Date());
    }, ageRefreshMilliseconds);
    return () => {
      clearInterval(timer);
    };
  }, []);

  return (
    <main>
      <h1>SignalLog</h1>
      <p>Latest prices from the contract samples; live data comes with the Query API and SignalR.</p>
      <PriceTable rows={rows} now={now} />
      <BuildInfo commit={import.meta.env.VITE_BUILD_COMMIT} />
    </main>
  );
}
