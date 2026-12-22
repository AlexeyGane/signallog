# Data sources and their terms

Which sources of market data SignalLog uses or considers, what their terms permit, and what the project publishes from each of them. [ADR 0011](../adr/0011-market-data-sourcing-and-licensing.md) and [NFR-LEGAL-01](../requirements/nfr.md#nfr-legal-01) require this register: a source is used only after its terms are recorded here. What the exchanges and vendors offer is described in [market data sources](../domain/market-data-sources.md).

This page records how the author reads the terms. It is not legal advice.

## 1. The boundary

- **The demo publishes generated prices only.** Every price on the web UI comes from the [replay price generator](../domain/replay-price-generator.md) and is marked `REPLAY`. No live source is enabled.
- **Real sources only shape the generator.** They say how active a market is and when; their data is not shown, stored in the repository or served by the API.
- **A published number rests on an open source** that a reader can check, or is marked as an assumption of the author.
- **Licensed data stays inside.** It may be used to check a parameter. A number taken or derived from it is published only if the terms permit it or the provider has approved it in writing.

## 2. Register

All terms were reviewed on 2026-12-22.

| Source | Used for | Terms | What they permit, as read by the author | What SignalLog publishes |
|---|---|---|---|---|
| Binance spot, public market data API without a key[^binance-market-data-only] | Benchmark of the [activity model](../domain/market-activity-model.md): trades per second | Binance Vision Dataset Terms[^binance-vision-terms] | Non-commercial open-source and educational use; data derived from the datasets stays under the terms; a redistributed derivative needs attribution and the licence CC BY-NC-SA 4.0 | Rates of the whole market over one week, rounded to whole trades per second. No prices and no series per pair |
| FIA, quarterly webinar slides[^fia-2026-q2-webinar] | Volume of the four futures contracts, in lots | No reuse notice in the slides | Facts are cited with their source; the slides are not copied | Volume per contract and quarter, rounded to 0.01 million lots per day |
| ICE and CME Group, product pages and settlement documents[^ice-brn][^ice-tfm][^cme-cl-specs][^cme-ng-specs] | Trading hours and settlement periods | Website terms of each exchange, not reviewed clause by clause | Facts are cited with their source; no prices are taken and no adapter reads these pages | Trading hours and settlement periods |
| EIA, release schedules[^eia-wpsr-schedule][^eia-wngsr-schedule] | Times of the weekly reports on petroleum and gas storage | EIA copyrights and reuse[^eia-copyrights] | Public domain; EIA asks for an acknowledgement with the date | Release times |
| Databento, historical trades of ICE and CME | **Internal calibration only** (section 3) | Databento User Agreement, effective 2024-01-31[^databento-user-agreement] | Internal use; passing on the data, or information derived from it, needs the approval of Databento and of the exchange | Nothing |

**Attribution.** The Binance rates in the [market activity model](../domain/market-activity-model.md) and in [ADR 0026](../adr/0026-market-activity-model-and-load-targets.md) are derived from data of Binance Vision and are available under CC BY-NC-SA 4.0, not under the MIT licence of the repository. SignalLog is not affiliated with Binance. **Inferred:** the dataset terms name `data.binance.vision` and its associated endpoints; the author counts the API host `data-api.binance.vision` among them.

## 3. Databento: internal calibration only

The user agreement limits the use of third-party data to internal purposes. It counts passing on the data and passing on information derived from it alike as redistribution, which needs the prior written approval of the exchange and of Databento, and an attribution to Databento.[^databento-user-agreement-s15] Rounding does not change that: the agreement names no precision at which derived information becomes free.

What was done so far:

- **No data was ordered.** The order page of Databento shows the size of a download before it is ordered. The author estimated from these sizes how many trades a contract has, to check the order of magnitude of the model.
- **No number of that check is in the repository.** The parameters of the model are computed from the open sources of section 2 and from assumptions that the page names.
- Files of the check stay on the owner's machine, outside the repository.

When a parameter is calibrated on licensed data later, and its publication is approved in writing, the page that shows it says exactly: "calibrated on licensed historical ICE and CME trade data; the raw data is not redistributed", with the attribution "Data provided by Databento". Until then this wording is not used, because it would describe a calibration that has not taken place.

## 4. Adding a source

1. Read the terms, and record the source in section 2 with the date of the review. If the terms are silent about a use, say so.
2. Name what is published and how exactly. "Statistics" is not enough: say which quantity, over which period, and rounded to what.
3. For a live adapter, record also whether the terms permit automated access and public display ([BR-SRC-01](../requirements/business-rules.md#br-src-01)).
4. Review the terms again when the provider changes them, and before a new use.

[^binance-market-data-only]: [Binance, Market Data Only URLs](../references/index.md#binance-market-data-only): hosts that serve public market data without an API key.
[^binance-vision-terms]: [Binance Vision Dataset Terms](../references/index.md#binance-vision-terms), sections 2.1, 2.4, 3.1, 4.1 and 4.7.
[^fia-2026-q2-webinar]: [FIA, Q2 2026 ETD Webinar](../references/index.md#fia-2026-q2-webinar), slide 10.
[^ice-brn]: [ICE, Brent Crude Futures](../references/index.md#ice-brn).
[^ice-tfm]: [ICE, TTF futures on ICE Endex](../references/index.md#ice-tfm).
[^cme-cl-specs]: [CME Group, Crude Oil futures](../references/index.md#cme-cl-specs).
[^cme-ng-specs]: [CME Group, Henry Hub Natural Gas futures](../references/index.md#cme-ng-specs).
[^eia-wpsr-schedule]: [EIA, Weekly Petroleum Status Report schedule](../references/index.md#eia-wpsr-schedule).
[^eia-wngsr-schedule]: [EIA, Weekly Natural Gas Storage Report schedule](../references/index.md#eia-wngsr-schedule).
[^eia-copyrights]: [EIA, Copyrights and Reuse](../references/index.md#eia-copyrights).
[^databento-user-agreement]: [Databento User Agreement](../references/index.md#databento-user-agreement), section 1.
[^databento-user-agreement-s15]: [Databento User Agreement](../references/index.md#databento-user-agreement), sections 1.5(e) and 1.6.
