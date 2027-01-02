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
2. For `-Environment Local`, start the AppHost with Ctrl+F5 ([eng/local](../local/README.md)) and wait for the
   page. With F5 the debugger stops the API at every read that the emulator refuses, which spoils the run.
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

| Contract | Ticks read | Months read | RU before, 2027-01-01 | RU after, 2027-01-02 | Use |
| --- | --- | --- | --- | --- | --- |
| `NDEX.TFM.2027-02`, the live one | 3,187, then 4,130 | 4 | 2,009 | 190 | What a visitor meets today; grows with every demo |
| `IFEU.BRN.2027-01`, expired | 36 | 4 | 1,887 | 13.5 | Default on prod, first: a chart that is nearly free |
| `NDEX.TFM.2027-01`, expired | 7,865 | 1 | 659 | 317 | Default on prod, second: a full chart |

Measured on prod, before and after the index of the partition key
([ADR 0008](../../docs/adr/0008-data-storage.md), AB#119). Prod measures both expired contracts, one after the other,
because their own history no longer grows. The first shows what the page carries when the chart costs the database next
to nothing, the second what a real chart does. Compare a change with the same command before and after it.

## Scenarios

### Open: everybody opens the page at once

- **Goal:** what each of 5, 10 or 20 people sees who open the link in the same second. This is the scenario to compare
  before and after a change of the page or the API.
- **Course:** all visitors read the status of the demo and the prices, repeat as the page does, and open the chart once.
- **Input:** the number of visitors; with or without a chart; a warm API, or with `-Cold` one that was idle for 30
  minutes.
- **What changes:** nothing is written. The live demo does not start and spends no minutes.
- **Expected:** HTTP 429 is rare, although the gateway lets 5 calls of the demo and 10 reads through at a time. Repeats
  hide a refused call from most visitors.
- **Likely errors:** HTTP 5xx after 20 seconds is the gateway giving up. The cause need not be a slow API: on prod such
  requests never reached the function (AB#120). `pages shown` below 100 % means visitors who saw an error after three
  tries.
- **Read with care:** the number of instances of the API differs between two runs, so look it up in the log before you
  compare them. The first level after idle time also meets instances that are still starting.

### Watch: visitors stay on the page

- **Goal:** the highest number of visitors who are all served.
- **Course:** 1, 2, 5, 10, 20, 30, 50 visitors for 3 minutes each, in three passes. A pass ends at the first level that
  fails. It starts at one, so that a low limit is a number and not only "fewer than five".
- **Input:** the number of visitors; with or without a chart. `-LiveDemo` adds heartbeats and the age of the prices.
- **Passed:** at least 99 % of the reads of the prices are answered, 95 % of them within 1 second, and 95 % of the charts
  show a new bar within 10 seconds.
- **What changes:** nothing without `-LiveDemo`. With it, the minutes of the day are spent and ticks are stored.
- **Read with care:** all visitors join within 2 seconds, so a level that stops early failed at the door and not in the
  long run.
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
- **On prod** the script knows only what was accepted. The number of stored ticks is the metric
  `signallog.ingestion.ticks` of Application Insights.
- **Not measured:** the generator and the function app adapters, which these ticks pass by. The age of a tick either:
  its event time comes from the clock of this machine, which may be a part of a second off.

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
| Tries to wake the ingress | 2, a minute each | After idle time five envelopes had no answer within 30 seconds, on prod, 2027-01-02 |
| Idle time before a cold opening | 30 minutes | The starts of ADR 0024, *Waits of a visitor*, were measured after 24 and 30 minutes |
| Quota during a measurement | 120 minutes per day | The decision of the owner on 2027-01-01, for one measurement |

## Going back

`-RaiseQuota` is the only switch that changes a setting of Azure. The script sets both quotas back to 60 minutes and
reads them again, also after an error or Ctrl+C. When the window was closed or the sign-in has ended, run:

```powershell
./eng/load/Measure-Load.ps1 -RestoreQuota
```

The next deployment of the infrastructure sets them back as well. The minutes used today stay as they are.
