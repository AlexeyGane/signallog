# 0026 — Market activity model and load targets

| Field | Value |
|---|---|
| Status | Accepted 2026-12-23; revision 1, 2026-12-27; revision 2, 2026-12-28 |
| Date | 2026-12-22 |
| Deciders | Solution Architect, Key Developer *(both roles held by one person — see README)* |
| Supersedes | — (adds the choice of a mode to [0024](0024-public-demo-and-cost-guard.md), revision 3) |
| Related | [0000](0000-cost-optimization-strategy.md), [0007](0007-observability.md), [0008](0008-data-storage.md), [0009](0009-event-driven-ingestion.md), [0010](0010-api-management-ingestion-gateway.md), [0011](0011-market-data-sourcing-and-licensing.md), [0012](0012-message-contract-and-versioning.md), [0018](0018-latency-and-freshness-targets.md), [0024](0024-public-demo-and-cost-guard.md) |
| Traces to | NFR-COST-01 (monthly run cost), NFR-PERF-02 (tick-to-store latency), NFR-REL-01 (no tick loss), NFR-LEGAL-01 (licensed data only); C4 L2: Adapters, Ingress, Ingestion; Azure Boards Feature "Domain knowledge base" |

**Revision 1** (2026-12-27, AB#112): the decision is unchanged. The ingestion can read envelopes, and [Limits of the ingestion](#ingestion-limits) records its numbers and the calculation behind them. The generator and the ingress send envelopes with the second pull request of the story; until then `prod` still sends one tick per message.

**Revision 2** (2026-12-28, AB#112): the decision is unchanged. The generator and the ingress send envelopes, and the code accepts up to 80 ticks per second instead of 10. `prod` stays at 5 by the decision of the owner. [Packing as built](#packing-as-built) has the numbers and what is still to be measured.

## Context and Problem Statement

The replay adapter sends 2 ticks every 10 seconds. That shows that the pipeline works, but not that it can carry a market, and carrying one is part of what the project wants to demonstrate. "A high tick rate" has no number yet, so neither the generator nor a load test has a target. A higher rate also costs money: today every tick is one call of API Management, two function executions, about three Service Bus operations, two writes to Cosmos DB and a set of log records.

On 2026-12-22 the owner decided that a visitor of the live demo chooses between two modes, **realistic load** and **peak**.

The questions are: **which rates are realistic for the instruments of SignalLog, which rates must the platform carry in each mode, and what has to change in the pipeline so that they fit the budget?**

## Decision Drivers

- D1 — Realism: the rates and their shape over the day follow real markets, and a reader can check where they come from.
- D2 — Publishable: every published number rests on an open source or is marked as an assumption ([data sources and their terms](../legal/data-sources.md)).
- D3 — Cost: the demo fits the USD 20 budget ([0000](0000-cost-optimization-strategy.md)). The base set costs about USD 10–11 a month, which leaves about USD 9 for at most 30 demo hours ([0024](0024-public-demo-and-cost-guard.md)).
- D4 — No loss and no runaway: a burst may delay ticks, but must neither lose them nor raise the bill.
- D5 — Observable: exceptions and dead-lettered messages stay visible at any rate ([0007](0007-observability.md)).

## Considered Options

**Part 1 — where the rates come from**

1. A constant rate chosen by hand.
2. **A model scaled from a public benchmark:** a coefficient per instrument, a profile of the day and bursts.
3. Replay of real licensed trades.

**Part 2 — how the pipeline carries them**

- A. One tick per request and per message, as today.
- B. One request with many ticks, sent to Service Bus as a batch of single messages.
- C. **An envelope:** many ticks travel as one request and one message, and become single documents only in the store.
- D. One tick per message, with more throughput bought for Cosmos DB and Service Bus.

## Decision Outcome

**Chosen options:** Part 1, option 2, because it is realistic and rests on sources that anyone can check (D1, D2). Part 2, option C, because it is the only one that removes the cost per tick at every hop before the store (D3) and lets Service Bus absorb a burst (D4).

Packing is decided here and built in the story "Ingestion handles a high tick rate". This ADR changes no code and nothing on `prod`.

<a id="model"></a>
### The model

- **It counts trades, not quotes.** A tick of the generator is a last price. Quotes would need a multiplier of their own and are out of scope.
- **A coefficient `k` per instrument** relates its mean rate to a benchmark, the 300 most active spot pairs of Binance, measured at 254 trades per second. Brent, WTI, Henry Hub and TTF together have `k` ≈ 0.07, about 17 trades per second.
- **A profile of the day** with quiet, active and busy hours, anchored to the clock of each venue and not to UTC.
- **Bursts are a hypothesis.** Their strength in oil and gas futures was not measured.

The [market activity model](../domain/market-activity-model.md) has the calculation, the sources and the assumptions.

<a id="load-targets"></a>
### Load targets

For four instruments together, in ticks per second:

| Level | Target | Origin |
|---|---|---|
| Mean of a session | 15–25 | 17 from the volume of the second quarter of 2026, 26 from the first |
| Busy hour | 40–70 | 3.1 times the mean, as the 99th percentile minute of the benchmark |
| Burst, a few seconds | 400–700, until calibrated | 10 times a busy hour, an assumption |

<a id="demo-modes"></a>
### Two modes of the demo

| | Realistic load | Peak |
|---|---|---|
| What the visitor sees | An ordinary trading day | A busy hour with bursts |
| Steady rate | up to 25 ticks per second | 40–70 ticks per second |
| Bursts | none | 400–700 ticks per second for about 5 seconds, every 5 minutes |
| Mean rate used for the cost | 25 ticks per second | 80 ticks per second |
| Until AB#112 packed the ticks | At most 10 ticks per second | **Not available** |

- **The caps are settings.** Each mode has a maximum steady rate, a maximum burst rate and a burst length, as app settings with the values of the table as first values. The generator never exceeds them, whatever the model computes.
- **The quotas of [0024](0024-public-demo-and-cost-guard.md) stay.** Both modes spend the same demo minutes, at most 60 a day.
- **One mode at a time.** A lease is shared, so the visitor who starts the demo chooses the mode, and whoever joins sees the running one and its name.
- **The peak mode also waits for the budget alerts.** On 2026-12-22 Cost Management showed no cost for December, although Service Bus Standard has been charged since 2026-12-09. While that data is missing, the budget cannot raise an alert, so the peak mode is not switched on in `prod`.

<a id="packing"></a>
### Packing by level

At a mean of 80 ticks per second:

| Level | How ticks are packed | Today | Packed |
|---|---|---|---|
| Generator | One buffer for all instruments, sent every 250 ms or at 100 ticks, whichever comes first | — | — |
| API Management | The body is a list of ticks, checked against its own schema; the operation for one tick stays | 80 calls/s | 4 calls/s |
| Ingress | The whole list becomes one message, the envelope | 80 executions/s | 4 executions/s |
| Service Bus | One send, one receive and one completion per envelope | ≈ 240 operations/s | ≈ 12 operations/s |
| Ingestion | A batch trigger takes up to 32 envelopes | 80 executions/s | 1–4 executions/s |
| Cosmos DB, `price-ticks` | One document per tick, written in bulk: fewer round trips, the same RU | 80 writes/s | 80 writes/s |
| Cosmos DB, `latest-prices` | Only the newest tick of each instrument in the batch | 80 writes/s | ≈ 4 writes/s |

**One buffer, every 250 ms.** The buffer is shared by all instruments, so the number of requests depends on the interval and not on the number of instruments. The interval is an app setting. Over 30 demo hours a month it makes:

| Interval | Calls of API Management per month | Against the free 1 million |
|---|---|---|
| 1 s | ≈ 108,000 | Free |
| **250 ms (default)** | ≈ 432,000 | Free, with a quarter of the delay of 1 s |
| 100 ms | ≈ 1,080,000 | Slightly above |

The limit of 100 ticks takes effect only in a burst: at 80 ticks per second an interval collects 20. The bursts of the peak mode add about 5,000 calls a month.

**The rhythm of sending is not part of the model.** What makes the load realistic is the event time of each tick, which the generator sets from the model and which packing leaves unchanged. Exchanges separate the two as well: Binance pushes single trades, or the trades of one taker order together, in real time,[^binance-websocket-streams] and a client that wants fewer writes collects them itself.

An envelope and not a batch of single messages, because throttling on Service Bus Standard counts messages: a namespace has 1,000 credits per second, and every message sent or received takes one for each started 8 KB, plus one to complete it.[^ms-service-bus-throttling] *Corrected 2026-12-27: the earlier text said one credit per message whatever its size.* An envelope of 100 ticks is about 55 KB as text and about 3.3 KB with gzip, so 7 credits become 1.

Five rules for the story that builds it:

1. **A bad tick does not reject its neighbours.** The good ticks of an envelope are stored. A bad one goes to the dead-letter path on its own, with its reason.
2. **A second delivery is harmless.** Every tick keeps its event ID as the key of its document. A repeated write answers HTTP 409, which counts as success ([NFR-DATA-01](../requirements/nfr.md#nfr-data-01)).
3. **The order inside an envelope does not matter.** The latest price is chosen by the order key of [0008](0008-data-storage.md), not by arrival.
4. **Packing adds at most the interval of the buffer,** 250 ms by default. The page reads prices every 2 seconds.
5. **Cosmos DB remains the limit.** The history costs the same RU packed or not, so the ingestion writes at a bounded rate and leaves room for the Query API.

**Size.** A tick of the replay adapter is about 550 bytes. API Management accepts bodies of up to 65,536 bytes on this path today (`max-size` in `ticks-policy.xml`), which is about 118 ticks. The limit of 100 ticks per request therefore fits without a change, and a burst of 700 ticks per second becomes 7 requests. A Service Bus Standard message holds up to 256 KB.[^ms-service-bus-quotas]

<a id="packing-as-built"></a>
### Packing as built (revision 2)

| Number | Value | Where | Why |
|---|---|---|---|
| Interval of the buffer | 250 ms | `Demo__EnvelopeInterval` | The table above: free, with a quarter of the delay of 1 s. Zero sends every tick alone, to compare |
| Most ticks of an envelope | 100 | `envelopeMaxTicks` in `main.bicep`, which sets `Demo__EnvelopeMaxTicks` and the schema in the gateway | About 55 KB, below the limit of the gateway |
| Largest body | 65,536 bytes | `maxRequestBytes` in `main.bicep`, at most 102,400 | Unchanged; the ingestion refuses more than 102,400 bytes |
| Compression | gzip | `Ingress__EnvelopeEncoding` | 100 ticks take 1 credit of Service Bus and not 7 |
| Rate on `prod` | 5 ticks per second | `Demo__TicksPerSecond` | Decision of the owner |
| Highest rate that the code accepts | 80 ticks per second | Constant, `ReplayDemoOptions.MaxTicksPerSecond` | The mean of the peak mode |
| Envelopes that wait for an answer | 4 | `Demo__MaxInFlight` | One leaves every 250 ms, so an answer may take 1 second; before, the setting counted ticks |

- **The interval starts with the first tick.** An empty buffer waits for a tick, then for 250 ms. The number of ticks that fit follows from the rate. The last envelope of a slot leaves with its last tick.

| Ticks per second | Ticks per envelope | Body | With gzip |
|---|---|---|---|
| 5 | 2 | 1.1 KB | 0.5 KB |
| 25 | 7 | 3.9 KB | 0.6 KB |
| 80 | 20 | 11 KB | 1.0 KB |

- **The event times do not move.** A tick gets the time of its place in the stream, as without packing; only its sending waits.
- **Nothing is sent after the lease.** An envelope that is due when the lease has ended is dropped, as single ticks were.
- **A stop loses up to one envelope that was not sent yet,** a quarter of a second of ticks. They were never accepted, so the counts of sent, accepted and stored ticks still agree.

**Measured on a developer machine** (2026-12-29, emulators, one full minute each): no tick was lost, stored twice or late, and the dead-letter queue stayed empty.

| Ticks per second | Stored of sent | Ticks per envelope | Most messages that waited |
|---|---|---|---|
| 25 | 1,512 of 1,512 | 6.8 | 7 |
| 80 | 4,812 of 4,812 | 20.8 | 22 |

**Measured on `prod`** (2026-12-29, 20:19 to 20:32 UTC, 5 ticks per second, one page open for 10 minutes):

| Measure | Value |
|---|---|
| Ticks sent, accepted by the ingress, stored | 3,851 each |
| Envelopes | 1,920, so 2.0 ticks each |
| Request units per tick | 17.9: 6.9 in `price-ticks` and 11.1 in `latest-prices`, the reads of the page included |
| Age when stored | 96.7 % within 2 s, 99.0 % within 10 s, at most 24.3 s |

- **At 5 ticks per second packing saves requests and messages, but hardly any RU.** The two ticks of an envelope belong to different instruments, so each of them still replaces a latest price. One replacement costs 10.3 RU and its read 1 RU; a stored tick costs 6.9 RU. Before packing a tick cost about 19 RU.
- **The saving comes with the rate.** One run writes one latest price per instrument, whatever the number of its ticks. With two instruments and one envelope per run, the measured costs give about 250 RU/s at 25 ticks per second and about 640 RU/s at 80, computed and not measured. More instruments cost more.
- **An instance that the platform replaces makes ticks late.** At 20:27 UTC another instance of the ingestion took over, and 72 ticks waited 2 to 14.5 seconds for it. With the start of the demo, 40 of the 3,851 ticks took longer than 10 seconds. That is 1.04 %, so this run just missed the p99 of [NFR-PERF-02](../requirements/nfr.md#nfr-perf-02). No tick was lost.

### Bursts wait in Service Bus

A burst is absorbed by the subscription `persist` of the topic `price-ticks`, which queues the envelopes, and not by more RU/s. The ingestion keeps its own pace, and ticks arrive later instead of costing more.

At an estimated 6 RU per stored tick, 700 ticks per second would need about 4,200 RU/s, and the database has 1,000. With 800 RU/s for the ingestion it stores about 130 ticks per second. A burst of 5 seconds at 700 then leaves about 2,800 ticks waiting, which are stored within about 45 seconds while 70 new ticks per second keep coming. The RU per tick is an estimate, to be measured by the packing story.

*Measured 2026-12-26* at 5 ticks per second, one tick per message: about 19 RU per tick, 7 in `price-ticks` and 12 in `latest-prices`, the reads of the page included ([0024, First run](0024-public-demo-and-cost-guard.md#first-run)). At that price 800 RU/s store about 40 ticks per second and not 130, so a backlog lasts longer than computed above. The packing story has to lower the cost of the latest price, for example with one write per instrument and envelope, or lower the targets.

The latency target of [NFR-PERF-02](../requirements/nfr.md#nfr-perf-02) (p95 ≤ 2 s) therefore cannot hold during a burst. The peak mode shows this as a growing and shrinking backlog.

<a id="ingestion-limits"></a>
### Limits of the ingestion (revision 1)

| Number | Value | Where | Why |
|---|---|---|---|
| Messages per run | 32 | `maxMessageBatchSize` in `host.json` | 32 envelopes of 100 ticks at 7 RU take 22.4 s of 1,000 RU/s, less than half of the lock. The host does not renew the lock for a batch[^ms-functions-service-bus-host-json] |
| Time for the history | 40 s | `Persist__HistoryTimeLimit` | The full run takes 28 s at the 800 RU/s that the reads of the page leave, with room for retries after HTTP 429 |
| Time for the whole run | 50 s | `Persist__TotalTimeLimit` | 10 s before the lock of 60 s ends: time to settle the messages |
| Size of a body, decompressed | 102,400 bytes | `Persist__MaxBodyBytes` | Above the 65,536 bytes of the gateway, so that limit can be raised first |
| Ticks per transactional batch | 100 | Constant, `ITickStore.MaxGroupSize` | The limit of Cosmos DB |

**Request units, computed from the 19 RU per tick that were measured** (7 for the history, 12 for the latest price with the reads of the page). An envelope leaves every 250 ms and is written once per instrument, so the latest prices of the two instruments of the demo are written at most 8 times per second, whatever the rate:

| Ticks per second | One tick per message | Packed | Free allowance |
|---|---|---|---|
| 5 | 95 RU/s | ≈ 95 RU/s | 1,000 RU/s |
| 25 | 475 RU/s | ≈ 271 RU/s | 1,000 RU/s |
| 80 | 1,520 RU/s, more than the database has | ≈ 656 RU/s | 1,000 RU/s |

At 5 ticks per second packing saves no RU. The steady limit is about 100 ticks per second if 96 RU/s go to the latest prices and the reads and 200 RU/s stay free. The measurements of 2026-12-29 at 5 ticks per second agree with the first row ([Packing as built](#packing-as-built)). The other two rows stay computed: at 5 ticks per second almost every group holds one tick, so the RU of a transactional batch of many ticks are still to be measured, at the latest before the realistic mode runs on `prod`.

**After a stop.** One hour without the ingestion at 5 ticks per second leaves 18,000 ticks, which 1,000 RU/s store in about 2 minutes. At 80 ticks per second it leaves 288,000: about 34 minutes once the demo has ended, and between 1.6 hours (1,000 RU/s) and 3.9 hours (800 RU/s) while it goes on.

**No rate limiter yet, and a condition.** Rule 5 of [Packing by level](#packing) wants the ingestion to write at a bounded rate, so that the Query API keeps its share. At the 5 ticks per second of `prod` a run uses a tenth of the database, and HTTP 429 with its retries is limit enough. While the ingestion works off a long backlog, the page can become slow. **A rate limiter of our own must therefore be in place before the realistic or the peak mode runs on `prod`.** The throughput buckets of Cosmos DB are no alternative: they are not available for a database whose containers share their throughput.[^ms-cosmos-throughput-buckets]

### Demo ticks expire earlier

`price-ticks` keeps a tick for 90 days ([0008](0008-data-storage.md)). In the worst case, 30 peak hours a month, that is about 26 million documents, or 26 GB at an assumed 1 KB each, above the 25 GB of the free tier.[^ms-cosmos-free-tier] Ticks of the live demo get a time to live of their own, a setting with a first value of 7 days: about 2 GB. Cosmos DB lets an item override the default of its container.[^ms-cosmos-ttl] [NFR-DATA-02](../requirements/nfr.md#nfr-data-02) then needs an exception for demo ticks, which comes with that story.

<a id="cost"></a>
### Cost

**Measured** in Application Insights of `prod`, 2026-12-10 to 2026-12-22, all ticks sent so far, at 12 ticks per minute or fewer:

| Function | Executions | Median | Mean | Mean of executions under 1 s | Telemetry per execution |
|---|---|---|---|---|---|
| Ingress, `IngestTick` | 406 | 24 ms | 124 ms | 49 ms | 9.8 KB |
| Ingestion, `PersistTick` | 401 | 82 ms | 231 ms | 79 ms | 6.4 KB |

The means include cold starts. Telemetry is the billed size of the requests and log records that belong to an execution. One tick writes about **16 KB**, most of it log records (7.5 per execution in the ingress, 4 in the ingestion). The adapter and the records of the hosts that belong to no tick come on top.

*Changed 2026-12-25: this is the volume before revision 1 of [0007](0007-observability.md#telemetry-in-prod-revision-1), which took the log records of each tick out of `prod` ahead of packing. The volume no longer grows with the rate of ticks, so points 2 and 3 below describe the state before it.*

**Prices**, Sweden Central, pay as you go:[^azure-retail-prices]

| Meter | Free per month | Then |
|---|---|---|
| API Management Consumption, calls | 1 million | USD 3.50 per million |
| Functions Flex Consumption, executions | 250,000 | USD 0.40 per million |
| Functions Flex Consumption, execution time | 100,000 GB-s | USD 0.000026 per GB-s |
| Service Bus Standard, operations | 13 million, in the base charge | USD 0.80 per million, up to 100 million |
| Log Analytics, ingestion | 5 GB | USD 2.99 per GB |

**Per month, above the base set**, for 30 demo hours, the global cap:

| Demo hours | Ticks | One tick per message | of which logs, if nothing capped them | Packed |
|---|---|---|---|---|
| All realistic | 2.7 million | USD 14 + logs | USD 116 (44 GB) | ≈ USD 6 |
| Half and half | 5.7 million | USD 30 + logs | USD 260 (92 GB) | ≈ USD 6 |
| All peak | 8.6 million | USD 50 + logs | USD 404 (140 GB) | ≈ USD 6 |

How the table is computed:

- **One tick per message:** 1 call, 2 executions and 3 Service Bus operations per tick.
- **Packed:** 4 calls, up to 9 executions (4 in the ingress, up to 4 in the ingestion, 1 in the adapter) and 12 Service Bus operations per second, with the default interval of 250 ms.
- **Execution time is the same in both columns, USD 5.80.** Flex Consumption bills the memory of an instance while it executes, for at least 1,000 ms at a time.[^ms-flex-consumption-plan] At one request per second or more an instance is busy all the time, packed or not. The estimate is one busy instance per app, 512 MB for adapters and ingress and 2,048 MB for the ingestion, as in [0024](0024-public-demo-and-cost-guard.md#cost). With 512 MB for the ingestion it would be USD 1.60, and the packed total about USD 2.

  *Measured 2026-12-25, last 7 days:* the memory working set[^ms-functions-monitoring-reference] of the ingestion on 2,048 MB peaked at 581 MB, that of the adapters on 512 MB at 587 MB, without failures. An instance has 272 MB for the platform on top of its size,[^ms-flex-consumption-plan] so 784 MB on the smallest one. The ingestion therefore fits at the rates sent so far, up to 12 ticks per minute; neither memory nor execution time on a quarter of a core is measured at 5 ticks per second. *Since 2026-12-26* the ingestion runs on 512 MB, and the first run at 5 ticks per second measured both: up to 618 MB, and about 60 ms per tick. It also ran on 2 to 5 instances, so the limit is one instance since revision 6 of [0024](0024-public-demo-and-cost-guard.md#ingestion-instances).

What follows:

1. **Without packing, neither mode at its full rate fits the USD 9 that are left.** The free million calls of API Management last for 9 ticks per second over 30 hours. At 10 ticks per second the demo costs about USD 7, at 15 already about USD 9. The rate therefore stays at 10 or below until packing is in place.
2. **Logs do not break the budget; they go dark.** The workspace has a daily cap of 0.1 GB, so logs cannot cost the amounts in the table. At 16 KB per tick the cap is reached after about 6,000 ticks: 4 minutes at 25 ticks per second. From then on nothing is recorded until the next day, exceptions and dead-letter warnings included, which breaks D5.
3. **So telemetry on the hot path changes together with packing.** Rates and latencies become metrics, successful executions are sampled, and the hosts log warnings and errors only. Packing alone is not enough: at 4 executions per second in the ingress and 1 to 4 in the ingestion, with today's 6 to 10 KB each, the cap is still reached after 26 to 36 minutes of demo.

### Consequences

- Good, because the load has a number with an origin: a load test can say "a busy hour of four futures contracts" instead of "many ticks".
- Good, because after packing the bill depends on the minutes of the demo, not on the number of ticks.
- Good, because every published number can be checked without a licence.
- Bad, because the size of a trade and the strength of a burst are assumptions; the targets can move by a factor of two when they are calibrated.
- Bad, because an envelope needs a contract of its own next to `price-tick-v1`, and its bad ticks need a dead-letter path of their own.
- Bad, because one trace per tick through all hops ([0007](0007-observability.md)) no longer matches one message per tick. The packing story decides how an envelope links to the traces of its ticks.
- Risk: the subscription grows faster than the ingestion drains it (mitigation: the caps on rate and burst length; the demo stops with its lease).
- Risk: the logs reach their cap unnoticed (mitigation: the packing story measures KB per demo minute before the peak mode is switched on).

Follow-up work, in this order: packing and the telemetry of the hot path; the generator with this model behind a flag, with the caps; the choice of the mode in the web UI and in the lease; several instruments on the chart; a load test, each run approved by the owner.

### Confirmation

- A test of the generator shows that one buffer serves all instruments, that it is sent at the interval or at 100 ticks, and that the event times of the ticks do not depend on the interval.
- A test of the generator shows that neither mode exceeds its caps, and that the mean over a simulated day lies within the targets.
- Before the peak mode is available, a demo run at 25 ticks per second shows that calls, executions and Service Bus operations follow the number of envelopes and not of ticks, and that telemetry stays below the daily cap.
- After a burst the backlog returns to zero, and the numbers of ticks sent and stored agree.
- Review triggers: written approval to publish parameters calibrated on licensed trades; demo cost above its share of the budget; a source of quotes.

## Pros and Cons of the Options

### Part 1, option 1 — a constant rate
- Good, because it is the simplest to build and to test.
- Bad, because the number has no origin, and a flat line hides the hard part, the burst.

### Part 1, option 2 — a model scaled from a benchmark
- Good, because the benchmark can be measured by anyone, and the volumes are published.
- Good, because one coefficient adds an instrument.
- Bad, because the size of a trade has to be assumed.

### Part 1, option 3 — replay of licensed trades
- Good, because it is the real market, bursts included.
- Bad, because the terms do not permit publishing it, and a month of trades of the ICE contracts costs more than the monthly budget of the project.

### Part 2, option A — one tick per message
- Good, because nothing changes, and one tick is one trace.
- Bad, because calls, executions, operations and logs grow with every tick.

### Part 2, option B — one request, single messages
- Good, because API Management and the ingress already save, and a bad tick is dead-lettered as today.
- Bad, because Service Bus still counts every message. At three operations per tick, the 1,000 credits per second are used up at about 330 ticks per second, below the burst target.

### Part 2, option C — an envelope
- Good, because every hop before the store works per envelope.
- Bad, because partial failure inside an envelope is code of our own.

### Part 2, option D — more throughput
- Good, because the code stays as it is.
- Bad, because 4,200 RU/s for bursts of a few seconds leaves the free tier and breaks the guard of [0008](0008-data-storage.md), and the calls and logs still grow with every tick.

## More Information

- The decision for two modes was taken by the owner on 2026-12-22. He accepted the numbers and the packing rules with this ADR on 2026-12-23.
- No weighted table: on both parts one option meets the drivers that the others fail, so weights would not change the outcome.
- Not measured: RU per tick in packed messages; durations and the number of instances at tens of ticks per second; the bill itself, because Cost Management shows no data yet.

[^binance-websocket-streams]: [Binance, WebSocket Streams](../references/index.md#binance-websocket-streams), Trade Streams and Aggregate Trade Streams.
[^ms-service-bus-throttling]: [Microsoft Learn, Throttling operations on Azure Service Bus](../references/index.md#ms-service-bus-throttling), credits of the Standard tier.
[^ms-service-bus-quotas]: [Microsoft Learn, Service Bus quotas](../references/index.md#ms-service-bus-quotas), messaging quotas: message size.
[^ms-cosmos-free-tier]: [Microsoft Learn, Lifetime free tier of Azure Cosmos DB](../references/index.md#ms-cosmos-free-tier).
[^ms-functions-service-bus-host-json]: [Microsoft Learn, Azure Service Bus bindings for Azure Functions](../references/index.md#ms-functions-service-bus-host-json), section host.json settings: `maxAutoLockRenewalDuration`.
[^ms-cosmos-throughput-buckets]: [Microsoft Learn, Throughput buckets in Azure Cosmos DB](../references/index.md#ms-cosmos-throughput-buckets), section Limitations.
[^ms-cosmos-ttl]: [Microsoft Learn, Time to live in Azure Cosmos DB](../references/index.md#ms-cosmos-ttl).
[^ms-flex-consumption-plan]: [Microsoft Learn, Azure Functions Flex Consumption plan hosting](../references/index.md#ms-flex-consumption-plan), section Billing.
[^ms-functions-monitoring-reference]: [Microsoft Learn, Azure Functions monitoring data reference](../references/index.md#ms-functions-monitoring-reference), section Metrics.
[^azure-retail-prices]: [Microsoft Azure, Retail Prices API](../references/index.md#azure-retail-prices), region `swedencentral`, price type Consumption, in USD.
