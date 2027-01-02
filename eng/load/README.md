# Load measurements

How many visitors the page carries, and how many ticks per second the pipeline (AB#115). Every scenario below says what
it is for before it runs. The numbers that came out are in the documentation, not here.

| File | What it is |
| --- | --- |
| `Measure-Load.ps1` | The one command: shows the plan, runs the levels, writes the results with their conditions |
| `viewers.js` | The visitors, for [k6](https://grafana.com/docs/k6/latest/). One virtual user makes the requests of one open page |
| `ticks.js` | Ticks in envelopes at a fixed rate, past the generator |
| `load.settings.json` | Every number of the scenarios |
| `results/` | One line of JSON per level; git ignores the folder |

## Before the first run

1. Install k6: `winget install --exact --id GrafanaLabs.k6`, then open a new terminal.
2. For `-Environment Local`, start the AppHost with F5 ([eng/local](../local/README.md)) and wait for the page.
3. For `-Environment Prod`, sign in with `az login`. Close every tab with the page, and deploy nothing meanwhile.

Start the script from a PowerShell prompt, as in the examples. `pwsh -File` cannot pass a list such as `5, 10`.

**On prod the owner agrees to each run beforehand.** The script shows its plan and waits for the word `PROD`.

## How a visitor is modelled

- The reads, their tries and their pauses are those of `useLiveDemo.ts`, `useMarketData.ts`, `marketData.ts` and
  `firstRead.ts`. The numbers come from `src/SignalLog.Web/.env`.
- A visitor with a chart opens it as soon as the prices are there. Without the live demo no price moves, so the clock
  decides when a new bar starts. All visitors then read the bars in the same two seconds, as they do in the live demo.
- A browser may hide an answer without a CORS header from the page. The load counts its real status code.
- HTTP 429 is counted apart for prices and for bars, because both share one limit of the gateway (`query-v1`).
- Not modelled: drawing the page, the comparison of instruments, and the network of each visitor. All of them come from
  one machine and one address.

**The chart costs more than the prices.** The page reads all its bars again at every new bar, and the price of that read
depends on the contract. So the instrument is a condition of the measurement and is kept with every result:

| Contract | Ticks read | Months read | RU, on prod, 2027-01-01 | Use |
| --- | --- | --- | --- | --- |
| `NDEX.TFM.2027-02`, the live one | 3,187 | 4 | 2,009 | What a visitor meets today; grows with every demo |
| `IFEU.BRN.2027-01`, expired | 36 | 4 | 1,887 | Default on prod, first: empty months, nearly the price of the live one |
| `NDEX.TFM.2027-01`, expired | 7,865 | 1 | 659 | Default on prod, second: a full chart from one month |

A contract with fewer than 120 bars makes the API look through four months, and the empty ones cost the most. Prod
measures both expired contracts, one after the other, because their own history no longer grows. Either one alone would
mislead: a better index makes the first nearly free, and a real chart is closer to the second. Compare a change with the
same command before and after it.

## Scenarios

### Open: everybody opens the page at once

- **Goal:** what each of 5, 10 or 20 people sees who open the link in the same second. This is the scenario to compare
  before and after a change of the page or the API.
- **Course:** all visitors read the status of the demo and the prices, repeat as the page does, and open the chart once.
- **Input:** the number of visitors; with or without a chart; a warm API, or with `-Cold` one that was idle for 30
  minutes.
- **What changes:** nothing is written. The live demo does not start and spends no minutes.
- **Expected:** the status is refused first: the gateway lets 5 calls of the demo through at a time and 10 reads.
  Repeats hide this from most visitors. With a chart the reads of the bars hold the places that the prices need.
- **Likely errors:** HTTP 5xx after 20 seconds is the gateway giving up a slow API. `pages shown` below 100 % means
  visitors who saw an error after three tries.

### Watch: visitors stay on the page

- **Goal:** the highest number of visitors who are all served.
- **Course:** 1, 2, 5, 10, 20, 30, 50 visitors for 3 minutes each, in three passes. A pass ends at the first level that
  fails. It starts at one, so that a low limit is a number and not only "fewer than five".
- **Input:** the number of visitors; with or without a chart. `-LiveDemo` adds heartbeats and the age of the prices.
- **Passed:** at least 99 % of the reads of the prices are answered, 95 % of them within 1 second, and 95 % of the charts
  show a new bar within 10 seconds.
- **What changes:** nothing without `-LiveDemo`. With it, the minutes of the day are spent and ticks are stored.
- **Stops by itself:** at 5 % of HTTP 5xx, timeouts and missing answers, or when somebody else runs the live demo.

### Ticks: more ticks than the generator sends

- **Goal:** the request units per tick in full envelopes, and the rate at which the ticks start to wait.
- **Course:** one tick wakes the ingress, which takes half a minute after idle time. Then 4 envelopes per second, as the
  adapter sends them, and more above 400 ticks per second.
- **Input:** the rate. Prod takes at most 25 ticks per second (ADR 0026) and only while no live demo runs.
- **What changes:** the ticks are stored for 90 days, for `NDEX.TFM.2026-12` and `IFEU.BRN.2027-02`, which have expired.
  Their rows under **Show expired** get a new price and time for good. No setting changes and no minute is spent.
- **Expected:** every accepted tick is stored. Locally the script waits for the newest tick with two point reads
  every 2 seconds and counts only then. The result has the request units of both, `waitRequestUnits` in all and
  `countRequestUnits` for one count, so their part in the load is known.
- **Not measured:** the generator and the function app adapters, which these ticks pass by.

Local rates are those of one developer machine and its emulators, never of Azure.

## Numbers

| Number | Value | Why |
| --- | --- | --- |
| Passed: reads answered | 99 % | Assumption: one lost read in 100 is one turn of 2 seconds, which nobody sees |
| Passed: p95 of a read of the prices | 1 second | Assumption: with the turn of 2 seconds it stays within the 3 seconds of NFR-PERF-01 |
| Passed: p95 of the chart | 10 seconds | Assumption: a sixth of a bar of one minute |
| Stop: share of failed calls | 5 %, after 20 seconds | Assumption: enough to be sure, before the run hurts anybody else |
| Length of a level | 180 seconds | Three starts of a new bar |
| Pause between levels | 30 seconds | The database refills its request units every second; the rest is for late answers |
| Idle time before a cold opening | 30 minutes | The starts of ADR 0024, *Waits of a visitor*, were measured after 24 and 30 minutes |
| Quota during a measurement | 120 minutes per day | The decision of the owner on 2027-01-01, for one measurement |

## Going back

`-RaiseQuota` is the only switch that changes a setting of Azure. The script sets both quotas back to 60 minutes and
reads them again, also after an error or Ctrl+C. When the window was closed or the sign-in has ended, run:

```powershell
./eng/load/Measure-Load.ps1 -RestoreQuota
```

The next deployment of the infrastructure sets them back as well. The minutes used today stay as they are.
