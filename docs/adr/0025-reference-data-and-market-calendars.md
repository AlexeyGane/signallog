# 0025 — Reference data store and market calendars

| Field | Value |
|---|---|
| Status | Accepted 2026-12-18 (revision 2) |
| Date | 2026-12-18 (revision 1: 2026-12-18; revision 2: 2026-12-31) |
| Deciders | Solution Architect, Key Developer *(both roles held by one person — see README)* |
| Supersedes | — |
| Related | [0005](0005-identity-and-access.md), [0008](0008-data-storage.md), [0011](0011-market-data-sourcing-and-licensing.md), [0014](0014-instrument-domain-model.md), [0016](0016-environments-and-infrastructure-as-code.md), [0017](0017-time-and-timezones.md), [0019](0019-market-status-events.md), [0023](0023-deployment-pipelines.md), [0024](0024-public-demo-and-cost-guard.md) |
| Traces to | NFR-COST-01 (monthly run cost), NFR-SEC-02 (least privilege), NFR-DATA-03 (unambiguous instrument identity), NFR-DEMO-01 (demo always works), BR-INST-04 (resolving M+n), BR-INST-07 (continuous series and rolls); C4 L2: Operational Store, Adapters; Azure Boards Feature "Reference data and market calendars" |

**Revision 1** (2026-12-18, AB#86): the owner chose in the review of the first version that the infrastructure workflow loads the reference data, in the same job and with the same approval as the template, rather than a workflow, environment and identity of their own; the change reached `main` only with the story that builds the store. A calendar also states the first date of its coverage, `coversFrom`, so that a date before the list starts is unknown too.

**Revision 2** (2026-12-31, AB#108): the owner chose how the page finds the contract that trades: by the latest delivery month and no longer by the newest price. The bullet *The contract on the page* in [Expiry rules](#expiry-rules) has the rule and its limit.

## Context and Problem Statement

The replay source names its instruments in code: `NDEX.TFM.2026-12` and `IFEU.BRN.2027-01`. Both stopped trading in November 2026, so since then the demo has shown prices of contracts that no longer exist. To name the contract that trades at a given moment, the front month ([0014](0014-instrument-domain-model.md)), SignalLog needs the last trading day of each contract, and the rules for it count business days:

- TTF on ICE Endex stops trading two UK business days before the first calendar day of the delivery month.[^ice-tfm-spec]
- Brent on ICE Futures Europe stops trading on the last business day of the second month before the contract month, and one business day earlier if that day is the business day before Christmas Day or New Year's Day.[^ice-brn]
- The NYMEX contract on TTF stops trading on the second London business day before the contract month, unless that day isn't also a NYMEX business day; then it stops on the first earlier day that is a business day in both.[^cme-nymex-1159]

So a business day calendar is not a property of a venue: a Dutch venue counts UK business days, and one American contract needs two calendars at once. Holidays also change at short notice. The United Kingdom has added one-off bank holidays for a state funeral and a coronation,[^gov-uk-bank-holidays-api] and exchanges close on days of their own. These facts must be data that people can review, correct and trace to a source, not constants in code.

[0017](0017-time-and-timezones.md) already decided that market conventions live in `contracts/reference/`, change through pull requests and are loaded into "the reference-data store" at deployment, and [0008](0008-data-storage.md) reserves a container `instruments` for reference data. Neither says what the store is, how data gets into it, or who may read it.

The question is: **where does reference data live at run time, what does a business day calendar look like, and how does a change reach the apps?**

## Decision Drivers

- D1 — Cost: no new cost line, and no throughput taken from the price path ([0000](0000-cost-optimization-strategy.md), NFR-COST-01).
- D2 — Data model: the store also suits the reference data that follows calendars, such as products with their expiry rules, instruments and effective-dated market conventions ([0014](0014-instrument-domain-model.md), [0017](0017-time-and-timezones.md)).
- D3 — Least privilege: each app reads only the kinds of reference data it needs, with its managed identity and without keys ([0005](0005-identity-and-access.md), NFR-SEC-02).
- D4 — Operations: the store is always available, a data change reaches the apps without a code deployment, and local development works with the tools SignalLog already has.
- D5 — Few moving parts: no new data technology, SDK or local dependency for a few kilobytes of data.

## Considered Options

1. **A container per kind of reference data in the Cosmos DB database `signallog`**, starting with `business-calendars`.
2. **A separate Cosmos DB database `static-data`** in the same account.
3. **Azure Table Storage** in the storage account of the environment.
4. **Azure SQL Database on the free tier.**
5. **No store:** the JSON files are packaged with each app that needs them.

All five keep the source of truth in `contracts/reference/` as [0017](0017-time-and-timezones.md) decided; they differ in what the apps read at run time.

## Decision Outcome

**Chosen option:** Option 1, because it costs nothing, holds documents of any shape for the reference data that follows, and lets each app read only its own containers, with the account, SDK and emulator that SignalLog already uses (D1–D5).

### Weighted evaluation

*Expert judgement (one assessor), not a measurement.*

Weights (swing weighting, fixed before scoring):

| Criterion | Driver | Weight | Why this weight |
|---|---|---|---|
| Cost | D1 | 25 | The worst case is a monthly charge or a smaller ingestion budget; the best is nothing at all |
| Data model | D2 | 25 | The worst case forces a second store when instruments and conventions arrive |
| Operations | D4 | 20 | The worst case is a store that sleeps or a calendar change that needs every app redeployed |
| Least privilege | D3 | 15 | All options can be made safe; they differ in how fine the grant is |
| Few moving parts | D5 | 15 | The worst case is a new technology to learn, test and run locally for a few kilobytes |

Scale anchors:

| Criterion | 1 | 3 | 5 |
|---|---|---|---|
| Cost | A new monthly charge | Free, but takes capacity from prices or can run out of a free allowance | Free and takes nothing from prices |
| Data model | Key and value only, no queries on other fields | Documents, but no queries at run time | Nested, versioned documents or tables with queries |
| Operations | Cold starts or a monthly pause; a change needs a code deployment | Always on, but a change needs a code deployment | Always on; a change reaches the apps at once; local tools exist |
| Least privilege | All reference data or keys | Per store | Per kind of reference data, with managed identities |
| Few moving parts | New service, SDK, local dependency and migrations | One new piece | Nothing new |

| Criterion (weight) | 1. Container in `signallog` | 2. Database `static-data` | 3. Table Storage | 4. Azure SQL free | 5. Files in each app |
|---|---|---|---|---|---|
| Cost (25) | 4 | 2 | 4 | 3 | 5 |
| Data model (25) | 5 | 5 | 2 | 5 | 3 |
| Operations (20) | 5 | 5 | 4 | 2 | 2 |
| Least privilege (15) | 4 | 5 | 5 | 4 | 3 |
| Few moving parts (15) | 5 | 4 | 2 | 1 | 5 |
| **Weighted score** | **4.60** | **4.10** | **3.35** | **3.15** | **3.60** |

Drivers not scored: none.

Sensitivity: option 1 dominates option 4. Option 2 is better only on least privilege; it would win only if least privilege weighed more than twice the weight of cost plus the weight of few moving parts (more than 65 of the 100 points), which is not plausible for a few calendars. Option 3 is also better only on least privilege, by one point, while it is seven points behind on the others. Option 5 is better only on cost; it would win only if cost weighed more than about 63 of the 100 points. The table leaves out effort, which is not a driver: option 1 is also the least work, so its lead partly reflects that SignalLog already runs Cosmos DB.

### Store

- **Containers.** Each kind of reference data gets its own container in the database `signallog`, so that read access can be granted per kind. The first is `business-calendars`; `instruments` ([0008](0008-data-storage.md)), `trading-calendars` and `market-conventions` follow with the stories that need them. The containers share the free throughput of the database; a calendar is read once and cached, so it costs a few request units a day.
- **Access.** Cosmos DB scopes a data plane role assignment to an account, a database or a single container.[^ms-cosmos-rbac] An app that needs calendars gets Cosmos DB Built-in Data Reader on `business-calendars` only; the identity that loads reference data (see [Loading](#loading)) gets Cosmos DB Built-in Data Contributor on the reference containers only. No app writes reference data.
- **Local development.** `Start-LocalPlatform.ps1` creates the same containers in the emulator and loads the same files.

### Business day calendars

A business day calendar answers one question: is this date a business day? It has an ID, which the rules name, and is stored as one document per calendar. The partition key is `/id`, and an app reads it with one point read:

```json
{
  "id": "uk-business-days",
  "name": "UK business days (England and Wales)",
  "timeZone": "Europe/London",
  "nonBusinessWeekdays": ["Saturday", "Sunday"],
  "coversFrom": "2026-01-01",
  "coversThrough": "2027-12-31",
  "nonBusinessDays": [
    {
      "date": "2026-12-25",
      "name": "Christmas Day",
      "kind": "statutory",
      "source": "https://www.gov.uk/bank-holidays",
      "retrievedOn": "2026-12-18"
    }
  ]
}
```

- **An explicit list, no formulas.** Every non-business date is written out with its name, its kind (`statutory`, `one-off` or `exchange-closure`), its source and the date it was read. Easter and substitute days are computed by the person who edits the file, not by code, so a reviewer checks dates against the source and nothing else.
- **Coverage is explicit.** `coversFrom` and `coversThrough` say where the list is complete. A date outside them is unknown, not a business day: code that asks about it fails instead of guessing. CI fails when a calendar covers less than the next 12 months, which is the yearly reminder to add the next year.
- **Early closes are not here.** A day with a shortened session is still a business day; it belongs to the trading calendar of the venue (see [Market status](#market-status-and-trading-calendars)).

`uk-business-days` holds the bank holidays of England and Wales.[^gov-uk-bank-holidays] ICE counts its own business days for Brent and UK business days for TTF;[^ice-brn][^ice-tfm-spec] until a difference appears, both rules name `uk-business-days`, and an extra closure of ICE is added as an `exchange-closure` date. This is an approximation, and the place to correct it is the data.

### Expiry rules

- **Rule kinds are code.** `SignalLog.Domain` implements each kind of last-trading-day rule once, with unit tests: for example "*n* business days before the first day of the delivery month" (TTF) and "the last business day of the *n*-th month before the contract month, one day earlier before Christmas Day or New Year's Day" (Brent). The NYMEX rule shows why combining calendars is part of a rule kind, not a general set operation: it counts London days and then steps back to a day that is a business day in both calendars.[^cme-nymex-1159]
- **Which product uses which rule is data.** A product names its rule kind, the parameters and the IDs of the calendars, as product reference data ([0014](0014-instrument-domain-model.md) already says these rules are reference data, not code constants). Until the products are in the store, the settings of the replay source name them. A venue whose rules fit the existing kinds needs data only; a new kind of rule needs code and a test.
- **The front month.** A contract counts as tradable until the end of its last trading day in the zone of its product. [0014](0014-instrument-domain-model.md) resolves tenors in the trading day that contains the moment; until trading calendars exist, the date in that zone stands in for the trading day, so a contract rolls at midnight instead of at the close of its last session.
- **The contract on the page** (revision 2). The page reads no calendar. The replay source writes only the front month, so for each product the page shows the latest delivery month among the latest prices and lists the earlier months under "Show expired". Until revision 2 it took the contract with the newest price, and a test tick for `NDEX.TFM.2026-12` brought the expired contract back. After a roll the page shows the old contract until the first tick of the new one. The rule holds while a source writes one month per product; a source that writes several needs the front month from the server.

### Loading

- **Source of truth.** `contracts/reference/` holds one JSON file per document and a JSON Schema per kind, and changes only through pull requests, as [0017](0017-time-and-timezones.md) decided.
- **Checks in CI.** Every file matches its schema; dates are valid, sorted and unique; no listed date falls on a non-business weekday; `coversThrough` reaches 12 months ahead.
- **Load on merge.** The infrastructure workflow of [0023](0023-deployment-pipelines.md) loads the files after a merge to `main` that changes them, in the same job as the template and after it, so a change of reference data passes the same what-if and the same approval as a change of the resources it lives in. The template gives the identity of that job Cosmos DB Built-in Data Contributor on the reference containers and on no other container. The load replaces each document and deletes documents that no file holds any more, so the store is a copy of the folder, not a second place to edit.
- **A pipeline of its own later.** A workflow, GitHub environment and identity only for reference data would separate it further, as [0023](0023-deployment-pipelines.md) does for the code of the function apps and the web UI. It comes when changes of reference data become frequent, for example once the calendar agent opens pull requests, and waiting for the approval of the infrastructure starts to slow them down.
- **Apps cache.** An app reads a calendar when it first needs it and keeps it for a day. If it can't read the calendar and has no copy, it fails the operation and logs why; it doesn't fall back to weekends only.

### Market status and trading calendars

Business day calendars describe the plan for counting days. They don't describe when a market is open, and they don't describe what actually happened:

- **Trading calendars** describe the plan of a venue: sessions in its zone, early closes and special closures, effective-dated as [0017](0017-time-and-timezones.md) requires. The calendar status of [0019](0019-market-status-events.md) comes from them. They are a separate kind of reference data, in their own container.
- **Market status** describes what happened: a halt, a delayed open, a volatility interruption or a price limit. That is an event ([0019](0019-market-status-events.md)), never calendar data. Its reasons today don't distinguish volatility; a revision of [0019](0019-market-status-events.md) will.

### Consequences

- Good, because the replay source can name the contract that trades now, and roll by itself on the dates the venues publish.
- Good, because a holiday is a reviewed line with its source, and a change reaches the apps without a code deployment.
- Good, because adding a venue whose rules fit the existing rule kinds is a pull request with data only.
- Bad, because reference data shares the throughput and the account of the prices; caching keeps its share small, and a failure of the account stops both.
- Bad, because Cosmos DB checks no foreign keys: a product can name a calendar that doesn't exist. The checks in CI and the tests of the rules replace referential integrity.
- Bad, because the explicit list must be extended every year and after every one-off holiday; the coverage check makes the first visible, nothing yet catches the second.
- Risk: the approximation "ICE business days are UK business days" is wrong on a day when ICE closes for its own reasons (mitigation: such a day is an `exchange-closure` entry; the calendar agent below watches the circulars).

### Confirmation

- CI validates `contracts/reference/` against the schemas and fails when a calendar covers less than 12 months ahead.
- Unit tests of `SignalLog.Domain` cover each rule kind with the examples of the domain pages and the roll of 2026-12-30: before it the front months are `NDEX.TFM.2027-01` and `IFEU.BRN.2027-02`, after it `NDEX.TFM.2027-02` and `IFEU.BRN.2027-03`.
- A Pester test of the template checks that every role assignment on a reference container is scoped to that container.
- Review trigger: reference data takes a noticeable share of the request units of the database, or a kind of reference data needs queries across documents that the container can't serve.

## Pros and Cons of the Options

### Container per kind in `signallog`
- Good, because it is free, always on and uses the SDK, the identities and the emulator SignalLog already has.
- Good, because documents can hold nested and effective-dated data, and read access can be granted per container.
- Bad, because reference data and prices share one throughput and one account.

### Database `static-data`
- Good, because reference data is apart from prices, with its own throughput and access.
- Bad, because the account is capped at 1,000 RU/s, the free allowance,[^ms-cosmos-throughput-limit][^ms-cosmos-free-tier] and a database with throughput of its own would take part of it from the ingestion.

### Table Storage
- Good, because it costs cents, is apart from Cosmos DB and grants access per table.
- Bad, because only `PartitionKey` and `RowKey` are indexed and there are no secondary indexes,[^ms-table-storage-design] which suits a calendar but not products and instruments that are found by venue, product and period.
- Bad, because it adds an SDK, a local emulator setup and tests of its own.

### Azure SQL Database free tier
- Good, because tables, foreign keys and SQL give the strongest integrity and the easiest reports.
- Bad, because the free tier has no service-level agreement and pauses after 15 minutes without activity; when the monthly allowance is spent, the database either pauses until the next month or starts to cost money.[^ms-sql-free-offer]
- Bad, because Entra users are created with T-SQL rather than Bicep, and schema migrations and a firewall rule for the pipeline are needed.

### Files in each app
- Good, because it needs no store, no access rules and no load step.
- Bad, because a holiday added at short notice reaches an app only with its next code deployment, and every app that needs calendars carries its own copy.
- Bad, because the Query API and the web UI couldn't read the same data at run time without a store after all.

## More Information

- **Later work** (Feature "Reference data and market calendars"):
  - A calendar agent: on a schedule, it compares each calendar with its official source and opens a pull request with the change, its source and a quote of the date. It never writes to the store and never removes a date. For UK bank holidays GOV.UK publishes a JSON feed,[^gov-uk-bank-holidays-api] which is compared without a language model; circulars of exchanges are read by a model whose answer must pass the JSON Schema and quote the date.
  - More venues: EEX and NYMEX calendars and their rule kinds.
  - Trading calendars with sessions, early closes and special closures.
  - A revision of [0019](0019-market-status-events.md) for volatility halts and price limits, and the demo scenarios that show them ([0024](0024-public-demo-and-cost-guard.md)).
- The decisions were taken by the owner on 2026-12-18: a store for holidays and other non-business days that can be configured, not code; a container in Cosmos DB rather than Table Storage, for the data model of the reference data that follows; calendars that work for several venues; an agent that proposes changes through pull requests later.

[^ice-tfm-spec]: [ICE Endex, Dutch TTF Natural Gas Futures, contract specification](../references/index.md#ice-tfm-spec), section Last Trading Day.
[^ice-brn]: [Intercontinental Exchange (ICE), Brent Crude Futures](../references/index.md#ice-brn), sections Expiration Date and Business Days.
[^cme-nymex-1159]: [CME Group, NYMEX Rulebook, Chapter 1159: Dutch TTF Natural Gas Calendar Month Futures](../references/index.md#cme-nymex-1159), section 1159102.E Termination of Trading.
[^ms-cosmos-rbac]: [Microsoft Learn, Connect to Azure Cosmos DB for NoSQL using role-based access control and Microsoft Entra ID](../references/index.md#ms-cosmos-rbac), section Grant data plane role-based access.
[^gov-uk-bank-holidays]: [GOV.UK, UK bank holidays](../references/index.md#gov-uk-bank-holidays), England and Wales.
[^gov-uk-bank-holidays-api]: [GOV.UK, Bank Holidays API](../references/index.md#gov-uk-bank-holidays-api).
[^ms-cosmos-throughput-limit]: [Microsoft Learn, Limit the total throughput provisioned on your Azure Cosmos DB account](../references/index.md#ms-cosmos-throughput-limit).
[^ms-cosmos-free-tier]: [Microsoft Learn, Lifetime free tier of Azure Cosmos DB](../references/index.md#ms-cosmos-free-tier).
[^ms-table-storage-design]: [Microsoft Learn, Design scalable and performant tables](../references/index.md#ms-table-storage-design), section About the Azure Table service.
[^ms-sql-free-offer]: [Microsoft Learn, Build and test apps with the Azure SQL Database free tier](../references/index.md#ms-sql-free-offer), section Considerations and limitations.
