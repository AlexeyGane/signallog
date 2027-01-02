# 0008 — Operational data store

| Field | Value |
|---|---|
| Status | Proposed (revision of original ADR-009, Accepted); revision 1, 2026-12-03; revision 2, 2026-12-27; revision 3, 2027-01-02 |
| Date | 2026-10-18 |
| Deciders | Solution Architect, Key Developer *(one person, see README)* |
| Supersedes | ADR-009 Data Storage Platform Selection (decision kept, rationale and data model corrected) |
| Related | [0000](0000-cost-optimization-strategy.md), [0006](0006-compute-hosting.md), [0009](0009-event-driven-ingestion.md), [0014](0014-instrument-domain-model.md), [0015](0015-ui-and-real-time-push.md) |
| Traces to | NFR-COST-01, NFR-DATA-01 (idempotent writes), NFR-DATA-02 (history retention), C4 L2 container: Operational Store |

**Revision 1** (2026-12-03): the decision is unchanged. The ingestion story implements `price-ticks` and `latest-prices` and records what the first version left open: a `latest-prices` document holds one price per price type, which tick counts as newer, what happens to a message that does not match the contract, how numbers are stored, what each container indexes and how the containers are created ([Ingestion store](#ingestion-store-revision-1)). It also records how the store grows to a real exchange feed ([Scale path](#scale-path-revision-1)).

**Revision 2** (2026-12-27, AB#112): the decision is unchanged. The ingestion writes the ticks of a message together and the latest prices once per run, and each tick keeps the id of the message that brought it ([Envelopes](#envelopes)). Where the revision 1 text describes one write per message, this revision replaces it. The projection from the change feed in [Scale path](#scale-path-revision-1) is not built: one write per run already makes the cost of the latest prices follow the runs and not the ticks.

**Revision 3** (2027-01-02, AB#119): the decision is unchanged. `price-ticks` indexes its partition key `/pk`, which revision 1 left out, and [The partition key in the index](#partition-key-index) says why and what it costs. Where the paragraph **Indexing** of revision 1 lists the paths of `price-ticks`, this revision replaces it.

## Context and Problem Statement

The ingestion processor writes price ticks continuously during trading hours; the UI reads the latest price per instrument and short history ranges. The original ADR-009 selected Azure Cosmos DB for NoSQL on the free tier. That choice holds, but two parts of the original reasoning were wrong and are corrected here:

1. **Rejection rationale for Azure SQL.** The original rated Azure SQL "cost efficiency: low". In fact Azure SQL has a free offer (100,000 vCore-seconds of serverless compute, 32 GB storage per database, up to 10 databases per subscription, renewing monthly).[^ms-sql-free-offer] The real reason it does not fit is the *shape* of that allowance: 100,000 vCore-seconds is about 27.8 vCore-hours per month. A database that receives writes every few seconds never auto-pauses, so the monthly allowance would be consumed within days and the database would then pause until the next month (or start billing). Cosmos DB's free tier is a standing throughput allowance (1000 RU/s and 25 GB, indefinitely) that fits continuous ingestion.[^ms-cosmos-free-tier]
2. **Partition key.** `/commodityCode` has only a handful of values (oil, gas, LNG). Cosmos DB stops accepting writes to a logical partition once it reaches 20 GB, and with low-cardinality keys all writes land on one physical partition.[^ms-cosmos-hierarchical-partition-keys] Tick history for one commodity grows without bound, so the key would eventually fail.

## Decision Drivers

- D1 — Continuous writes at zero cost ([0000](0000-cost-optimization-strategy.md)).
- D2 — Idempotent writes: at-least-once delivery from Service Bus must not create duplicates ([0009](0009-event-driven-ingestion.md)).
- D3 — Cheap "latest price per instrument" reads for the UI.
- D4 — Unbounded history without hitting the 20 GB logical-partition limit.
- D5 — Managed identity access, no keys ([0005](0005-identity-and-access.md)).

## Considered Options

1. Azure Cosmos DB for NoSQL, free tier, provisioned throughput
2. Azure SQL Database, serverless free offer
3. Azure Table Storage
4. Azure VM + SQL Server Developer (rejected in the original on cost and operational overhead; not re-evaluated)

## Decision Outcome

**Chosen option:** Option 1, Cosmos DB free tier, with the corrected data model below.

### Weighted evaluation

> **Predates the [weighted evaluation method](README.md#weighted-evaluation-method) (2026-11-04).** Weights were not fixed before scoring, the scale has no anchors, criteria are not mapped to drivers one to one, and no sensitivity check was made. Read the table as an illustration of the reasoning, not as evidence; the decision rests on the drivers and the pros and cons below. The table will be rebuilt under the method when this revision is next changed.

| Criterion (weight) | Cosmos DB free tier | Azure SQL free offer | Table Storage |
|---|---|---|---|
| Zero cost under continuous writes (35%) | 5 | 1 | 4 |
| Query flexibility for UI and history (25%) | 4 | 5 | 2 |
| Idempotent upsert and change feed (20%) | 5 | 4 | 3 |
| Enterprise and portfolio value (20%) | 5 | 5 | 2 |
| **Weighted score** | **4.75** | **3.4** | **2.9** |

### Data model

**Account:** free tier enabled, provisioned throughput, **database-level shared throughput of 1000 RU/s** (the free allowance). Autoscale above the allowance is disabled in IaC. Only one free-tier account is allowed per subscription, so dev and prod share the account with separate databases, or dev uses the Cosmos DB emulator ([0016](0016-environments-and-infrastructure-as-code.md)).[^ms-cosmos-free-tier]

| Container | Partition key | Document id | Purpose |
|---|---|---|---|
| `price-ticks` | `/pk` = `{instrumentId}\|{yyyy-MM}` (synthetic) | `eventId` from the message ([0012](0012-message-contract-and-versioning.md)) | Append-only tick history; TTL 90 days |
| `latest-prices` | `/instrumentId` | `instrumentId` | One document per instrument, upserted on every tick; the UI reads only this container for live views |
| `instruments` | `/venueCode` | `instrumentId` | Reference data ([0014](0014-instrument-domain-model.md)) |
| `market-status` | `/scopeId` | `scopeId` (e.g. `NDEX.TFM`) | Latest reported market status per venue, product or instrument; upserted only when newer ([0019](0019-market-status-events.md)) |
| `adapter-status` | `/adapterId` | `adapterId` | Last heartbeat and state ([0013](0013-adapter-control-plane.md)) |

- **Why the synthetic key:** `instrumentId` has tens to hundreds of values (contracts per venue), and the month bucket caps each logical partition at one month of one contract, far below 20 GB. A history query for one contract and a date range touches one or two partitions.
- **Idempotency:** the document id is the message's `eventId`; redelivered messages produce the same id, so `CreateItem` conflicts (HTTP 409) are treated as success, and `latest-prices` is updated only if the incoming `eventTimeUtc` is newer (optimistic concurrency with ETag).
- **History beyond 90 days:** daily OHLC bars are computed from the change feed into a `daily-bars` container (no TTL). Raw ticks older than 90 days are not kept.

### Ingestion store (revision 1)

The function `PersistTick` reads the subscription `persist` of the topic `price-ticks` ([0009](0009-event-driven-ingestion.md)) and writes each tick twice: once to the history and once to the latest prices.

**`latest-prices` holds one price per price type.** A tick carries one of `LAST`, `SETTLE`, `BID` and `ASK` ([0012](0012-message-contract-and-versioning.md)). These change on their own: a settlement price arrives once a day, while the last trade moves all session. One price per instrument would let a settlement overwrite the last trade, so the document of an instrument keeps a map from price type to the latest price of that type, with its event time, source kind, event id and order key:

```json
{
  "id": "NDEX.TFM.2027-01",
  "instrumentId": "NDEX.TFM.2027-01",
  "prices": {
    "LAST":   { "price": 31.425, "currency": "EUR", "unit": "MWh", "eventTimeUtc": "2026-11-29T09:15:02.123Z", "sourceKind": "REPLAY", "eventId": "019a...", "orderKey": "2026-11-29T09:15:02.1230000Z|019a..." },
    "SETTLE": { "price": 31.1,   "currency": "EUR", "unit": "MWh", "eventTimeUtc": "2026-11-28T16:30:00Z",     "sourceKind": "REPLAY", "eventId": "0199...", "orderKey": "2026-11-28T16:30:00.0000000Z|0199..." }
  }
}
```

**Which tick is newer.** A tick replaces the price of its type when its `eventTimeUtc` is later. At the same time, the tick with the larger event id wins; event ids are UUIDv7 and compare as text, so the result is the same whatever order the deliveries arrive in. A tick that is not newer changes nothing, and its message still completes.

Both rules are one comparison of the **order key**: the UTC time with seven fractional digits and `Z`, a `|`, and the event id, for example `2026-11-29T09:15:02.1230000Z|019a...`. Both parts have a fixed width, so the keys compare as ordinal strings exactly as the time and then the id would. The timestamp as JSON writes it cannot be compared as text: `...:02Z` sorts after `...:02.123Z`, because `Z` comes after `.`. The key is stored with each latest price, so a condition in Cosmos DB itself can apply the same rule (see [Scale path](#scale-path-revision-1)).

**Concurrency.** The update reads the document, applies the tick and writes it back with the `_etag` it read in `if-match`; a write that loses the race gets HTTP 412, and the first create of a document gets HTTP 409 when another delivery created it first[^ms-cosmos-optimistic-concurrency]. Either way the update reads again and retries, at most five times; then the message is abandoned and Service Bus delivers it again.

**Order of the writes.** The tick goes to `price-ticks` first, then to `latest-prices`. An HTTP 409 on `price-ticks` means the tick is already stored, and the latest price is still updated, so a delivery that failed between the two writes is completed by its redelivery.

**Messages that do not match the contract.** The function checks every message against the same schema as the ingress ([0010](0010-api-management-ingestion-gateway.md)); the check lives in `SignalLog.Contracts.Validation`, shared by both. A message that fails it can never succeed, so it goes to the dead-letter queue at once with the schema errors as the reason, instead of after ten deliveries. The description is bounded: the check lists at most 20 errors, without the summary lines of `properties`, and the description is cut at 4,096 characters, because a message property holds at most 32 KB and a longer one would make the dead-lettering itself fail[^ms-service-bus-quotas]. Any other failure, such as Cosmos DB being unavailable, leaves the message to be delivered again until `MaxDeliveryCount` moves it to the dead-letter queue ([0009](0009-event-driven-ingestion.md)).

**Numbers.** Prices are `decimal` in the code and JSON numbers in the documents. Cosmos DB keeps numbers as IEEE 754 binary64 and advises storing numbers beyond that range as strings[^ms-cosmos-modeling-data]; prices have far fewer than 15 significant digits, so they stay numbers and remain usable in queries and in the change feed for the daily bars.

**Indexing.** By default Cosmos DB indexes every path of every document, and a write pays for each indexed path; excluding the paths that no query filters on lowers the request charge and latency of writes[^ms-cosmos-index-policy]. `price-ticks` indexes `/instrumentId/?`, `/priceType/?` and `/eventTimeUtc/?`, the filters of the history queries; `latest-prices` is read by id and indexes only `/instrumentId/?`; every other path is excluded. A write also does not ask for the document back (`EnableContentResponseOnWrite = false`): the store never reads it, and the ETag and request charge still come in the headers[^ms-cosmos-dotnet-best-practices].

**Creating the containers.** The apps never create databases or containers. In Azure they come from the infrastructure code ([0016](0016-environments-and-infrastructure-as-code.md)); locally `eng/local/Start-LocalPlatform.ps1` creates them in the emulator from `eng/local/cosmos-config.json` through the REST API, signed with the emulator's well-known key[^ms-cosmos-rest-auth][^ms-cosmos-emulator]. The integration tests create their own database, `signallog-tests`, so they never touch the data of the local app.

<a id="envelopes"></a>
### Envelopes (revision 2)

A message can hold many ticks ([0009](0009-event-driven-ingestion.md#envelopes)). The envelope exists only on the way: the database still has **one ordinary document per tick**, not compressed, whichever way the tick came. A test compares the documents of an envelope of 20 ticks with those of 20 single messages.

**The field `envelopeId`.** Each document holds the id of its message, 64 characters. It is not indexed, so it costs storage only, about 80 bytes per tick. Documents from before this revision do not have it.

**The history is written in groups.** The ticks of one message with the same partition key, instrument and month, go into one transactional batch: up to 100 operations that are all stored or none.[^ms-cosmos-transactional-batch] A group never mixes messages, so one message cannot fail because of another.

**When a tick of the group is already there,** the batch answers HTTP 409 and writes nothing. The ingestion then reads the **last** tick of the group:

| The last tick | What it means | What the ingestion does |
|---|---|---|
| Is there, with the id of this message | This message was delivered before, and the whole group is stored | Nothing more: one read instead of up to 100 writes |
| Is not there, or has another id | Some ticks came in another message; others may be new | Writes the ticks one by one, strictly in the order of the message |

The first conclusion is safe because a batch stores everything or nothing, and the single writes keep the order: the last tick is there only after all the others. A repeated event id inside one message is taken out before, since it would refuse every batch.

**Two kinds of duplicates.** The metric counts `Duplicate`, the same message again, which is normal for at-least-once delivery, and `Resent`, the tick in another message, which means that a producer sent it twice.

**The latest prices** are written after the history, once per instrument for all messages of the run, with the newest tick of each price type. They are written for duplicates too, because the delivery before may have stopped in between.

**HTTP 429.** The SDK repeats a request that was refused as a whole. A batch in which one operation was refused comes back as HTTP 207, and the SDK does not look into it before it gives up its retries,[^cosmos-sdk-batch-response] so the store repeats such a batch itself, after the wait that the response names. A run has a time limit, shorter than the lock of its messages ([0026](0026-market-activity-model-and-load-targets.md#ingestion-limits)).

<a id="partition-key-index"></a>
### The partition key in the index (revision 3)

Cosmos DB does not index the partition key by itself when the policy excludes the root path. A query for one partition key then still returns the right documents, but it scans for them.[^ms-cosmos-index-policy-pk] Revision 1 indexed the paths that the queries name in their text. It missed the partition key, because the query of the bars passes it as an option of the request and not in the text.

**What it cost.** The request units of a chart grew with the whole container, not with the ticks of the chart. All numbers are from the log of the Query API on `prod`:

| Read | Ticks read | Months read | Request units |
|---|---|---|---|
| The live contract, 2026-12-19 | not recorded | not recorded | 28 |
| The live contract `NDEX.TFM.2027-02`, 2027-01-01 | 3,187 | 4 | 2,009 |
| `IFEU.BRN.2027-01`, expired, 2027-01-01 | 36 | 4 | 1,887 |
| `NDEX.TFM.2027-01`, expired, 2027-01-01 | 7,865 | 1 | 659 |

A read of 36 ticks cost almost three times as much as a read of 7,865. The difference is the number of months: a chart with fewer bars than asked for reads up to four months, and a month without ticks was the expensive part. The database has 1,000 RU/s, so one visitor used up two seconds of it.

**What is indexed now.** `price-ticks` indexes `/pk/?`, `/priceType/?` and `/eventTimeUtc/?`. `/instrumentId/?` is gone: no query filters on it, because the partition key already holds the instrument. Without it a chart costs 0.2 RU more and every stored tick 0.38 RU less. A query by hand in the Data Explorer should filter on `c.pk`.

`eng/local/Measure-IndexCost.ps1` compared the indexes in the emulator on 2027-01-02, with the same ticks for each: 3,200 ticks of the chart in one month and three months without ticks. The emulator reports the standard request charge,[^ms-cosmos-plan-costs] so its request units stand for those of Azure. Its times do not.

| Request units | Before | With `/pk`, `/instrumentId` kept | **With `/pk`, without `/instrumentId`** | Composite index |
|---|---|---|---|---|
| A month without ticks, 4,000 ticks of other contracts | 156.91 | 2.8 | **2.8** | 2.8 |
| A month without ticks, 20,000 ticks of other contracts | 498.12 | 2.8 | **2.8** | 2.8 |
| The month with 3,200 ticks | 554.62 | 135.14 | **135.34** | 117.54 |
| The whole chart, 20,000 ticks of other contracts | 2,048.98 | 143.54 | **143.74** | 125.94 |
| Only the bars of the last two minutes | 38.22 | 15.12 | **15.21** | 12.81 |
| One tick, stored alone | 6.86 | 7.24 | **6.86** | 7.05 |
| One tick, in a transactional batch of 100 | 6.86 | 7.24 | **6.86** | 7.05 |

Before the change a month without ticks cost about 0.022 RU for every tick in the container, whoever it belonged to. A transactional batch saves requests, but no request units.

**What `prod` shows.** The change reached `prod` on 2027-01-02. The request units of the same three charts, from the log of the Query API on that day:

| Chart | Before, 2027-01-01 | After, 2027-01-02 |
|---|---|---|
| The live contract `NDEX.TFM.2027-02` | 2,009 for 3,187 ticks | 190 for 4,130 ticks |
| `IFEU.BRN.2027-01`, expired | 1,887 | 13.5 |
| `NDEX.TFM.2027-01`, expired | 659 | 317 |

The live contract costs 0.046 RU per tick, as the chart in the emulator does (0.045). The contract with few ticks and empty months gains the most. `NDEX.TFM.2027-01` gains the least, because its chart reads one month with many ticks and no empty ones: what is left is the price of the ticks themselves. A stored tick cost 6.9 RU on `prod` before the change ([0026](0026-market-activity-model-and-load-targets.md#packing-as-built)); its cost after the change is measured only in the emulator.

**Why not a composite index.** An index on `pk`, `priceType` and `eventTimeUtc` together serves the filter and the order in one step, and a chart costs 12 % less with it. Cosmos DB uses it only when the `ORDER BY` of the query names all three paths, and a query that orders by several paths needs the index to exist.[^ms-cosmos-index-policy-pk] The new query would therefore have to wait until the index on `prod` is complete, which takes a second deployment. 18 RU per chart are not worth that, after a change that saves 1,900.

**How the change reaches `prod`.** Cosmos DB rebuilds the index online, in the background. Reads and writes go on; the rebuild takes request units at a lower priority than they do, and queries use the new path only when the rebuild is complete.[^ms-cosmos-index-policy-pk] Until then a chart costs as much as before. In the emulator a container with 23,220 ticks changed in place while a chart was read, without an error. On `prod` the Data Explorer showed no rebuild in progress 13 minutes after the deployment; the exact duration is not known. Going back is the same change in reverse; removing a path takes effect at once.

**What keeps it this way.** Three places had missed the error, and each has a check now:

- The test of `cosmos-config.json` listed the three paths of revision 1 as the right ones. Now every container that is not keyed by `/id` must index its partition key.
- The test of `database.bicep` looked for each path anywhere in the file. Now the containers of the template and of `cosmos-config.json` must be the same, with the same key, time to live and paths.
- The containers of the integration tests had the default policy, which indexes every path. Now `CosmosFixture` creates them from `cosmos-config.json`.

**What it does not solve.** A chart still pays for each tick that it reads, and a full chart of the demo reads up to the limit of 10,000 ticks. Bars that are ready to read are a separate story.

### Scale path (revision 1)

SignalLog may read a real exchange feed, so the store is designed now for a tick rate far above the replay adapter's, and changed when a load test shows the need. The order key and the narrow indexes above are part of that design, because they shape the stored data and are cheapest to set before data exists. The rest is a separate story, "Ingestion handles a high tick rate":

- **One write per tick on the hot path.** `PersistTick` only adds the tick to `price-ticks`. It receives messages in batches and writes them with the bulk mode of the SDK.
- **`latest-prices` becomes a projection.** A second function with the Cosmos DB trigger reads the change feed of `price-ticks` in batches[^ms-functions-cosmos-trigger]; the change feed keeps the order of the writes within a partition key value, here one instrument and month[^ms-cosmos-change-feed]. In each batch it keeps only the newest tick per instrument and price type, and writes it with a conditional patch whose filter compares the order keys, so the service refuses an older tick with HTTP 412[^ms-cosmos-partial-update]. The writes to `latest-prices` then follow the number of instruments, not the number of ticks, and `latest-prices` can be rebuilt from the history at any time. This is the materialized view pattern[^ms-materialized-view].
- **Costs of the projection.** A `leases` container holds the checkpoints and the ownership of the feed ranges and is created like the others; `latest-prices` lags by up to the polling delay of the trigger, 5 seconds by default; the trigger does not retry a failed batch by default[^ms-cosmos-trigger-troubleshoot], so the function needs a retry policy, which is safe because the conditional patch is idempotent. The live demo reads `latest-prices` every 2 seconds ([0015](0015-ui-and-real-time-push.md)), so this delay would be visible.
- **Confirmation** below gains the measured numbers: request units per tick, the tick rate that 1000 RU/s carries, and the latency to storage at that rate.

### Consequences

- Good, because continuous ingestion costs nothing and throughput is predictable.
- Good, because the data model is explicitly designed against the platform's limits.
- Bad, because 1000 RU/s is shared across all containers; a burst (e.g. backfill) must be throttled. HTTP 429 responses are retried by the SDK; the ingestion function's concurrency is capped.
- Bad, because ad-hoc relational queries are harder than in SQL; accepted, since query patterns are known and narrow.

### Confirmation

- Load test: sustained tick rate at expected peak × 3 stays below 1000 RU/s.
- Metric alert on the rate of HTTP 429 responses and on normalized RU consumption > 80%.

## Pros and Cons of the Options

### Cosmos DB free tier
- Good, because it offers standing free throughput, idempotent upserts, change feed and managed identity.
- Bad, because of the single free account per subscription and the shared RU budget.

### Azure SQL free offer
- Good, because of full SQL, EF Core and familiar tooling.
- Bad, because the monthly vCore-seconds allowance does not survive a continuously active database.

### Table Storage
- Good, because it is extremely cheap.
- Bad, because of weak query model, no change feed and low portfolio value.

## More Information

- Alternative considered for `price-ticks`: hierarchical partition key `[/instrumentId, /month]`. Kept as an option if cross-month queries per instrument become frequent.
- Reference data, starting with the container `business-calendars`, gets one container per kind in this database; [0025](0025-reference-data-and-market-calendars.md) decides its shape, its access and how it is loaded.

[^ms-cosmos-transactional-batch]: [Microsoft Learn, Transactional batch operations in Azure Cosmos DB](../references/index.md#ms-cosmos-transactional-batch), sections Limitations and How transactional batch operations are executed.
[^cosmos-sdk-batch-response]: [Azure Cosmos DB .NET SDK v3, TransactionalBatchResponse.cs](../references/index.md#cosmos-sdk-batch-response).
[^ms-cosmos-optimistic-concurrency]: [Microsoft Learn, Transactions and optimistic concurrency control](../references/index.md#ms-cosmos-optimistic-concurrency): a stale `if-match` is rejected with HTTP 412.
[^ms-cosmos-modeling-data]: [Microsoft Learn, Data modeling in Azure Cosmos DB for NoSQL](../references/index.md#ms-cosmos-modeling-data), section Numbers in JSON.
[^ms-cosmos-rest-auth]: [Microsoft Learn, Access control in the Azure Cosmos DB SQL API](../references/index.md#ms-cosmos-rest-auth): how a request is signed with a master key.
[^ms-cosmos-emulator]: [Microsoft Learn, What is the Azure Cosmos DB emulator?](../references/index.md#ms-cosmos-emulator), section Authentication: the well-known key.
[^ms-cosmos-index-policy]: [Microsoft Learn, Indexing policies in Azure Cosmos DB](../references/index.md#ms-cosmos-index-policy), section Including and excluding property paths.
[^ms-cosmos-plan-costs]: [Microsoft Learn, Plan and manage costs for Azure Cosmos DB](../references/index.md#ms-cosmos-plan-costs), section Estimate costs before using Azure Cosmos DB.
[^ms-cosmos-index-policy-pk]: [Microsoft Learn, Indexing policies in Azure Cosmos DB](../references/index.md#ms-cosmos-index-policy), sections Index size, Composite indexes and Modifying the indexing policy.
[^ms-cosmos-dotnet-best-practices]: [Microsoft Learn, Best practices for Azure Cosmos DB .NET SDK](../references/index.md#ms-cosmos-dotnet-best-practices), section Best practices for write-heavy workloads.
[^ms-functions-cosmos-trigger]: [Microsoft Learn, Azure Cosmos DB trigger for Azure Functions 2.x and higher](../references/index.md#ms-functions-cosmos-trigger): `feedPollDelay`, `maxItemsPerInvocation` and the leases container.
[^ms-cosmos-change-feed]: [Microsoft Learn, Change feed in Azure Cosmos DB](../references/index.md#ms-cosmos-change-feed), section Sort order of items in change feed.
[^ms-cosmos-partial-update]: [Microsoft Learn, Partial document update in Azure Cosmos DB](../references/index.md#ms-cosmos-partial-update), section Supported modes: conditional update.
[^ms-cosmos-trigger-troubleshoot]: [Microsoft Learn, Diagnose and troubleshoot issues with the Azure Functions trigger for Azure Cosmos DB for NoSQL](../references/index.md#ms-cosmos-trigger-troubleshoot): an unhandled exception does not retry the batch.
[^ms-service-bus-quotas]: [Microsoft Learn, Service Bus quotas](../references/index.md#ms-service-bus-quotas), section Messaging quotas: message property size.
[^ms-materialized-view]: [Microsoft Learn, Materialized View pattern](../references/index.md#ms-materialized-view).

[^ms-sql-free-offer]: [Microsoft Learn, Build and test apps with the Azure SQL Database free tier](../references/index.md#ms-sql-free-offer).
[^ms-cosmos-free-tier]: [Microsoft Learn, Lifetime free tier of Azure Cosmos DB](../references/index.md#ms-cosmos-free-tier).
[^ms-cosmos-hierarchical-partition-keys]: [Microsoft Learn, Hierarchical partition keys in Azure Cosmos DB](../references/index.md#ms-cosmos-hierarchical-partition-keys), section Choose your hierarchical partition keys.
