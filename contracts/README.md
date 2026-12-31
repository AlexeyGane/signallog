# Contracts

Message schemas shared by producers and consumers ([ADR 0012](../docs/adr/0012-message-contract-and-versioning.md)).

| Event type | Schema | Samples | .NET types |
|---|---|---|---|
| `signallog.price.tick.v1` | [`schemas/price-tick/v1.json`](schemas/price-tick/v1.json) | [`samples/price-tick/v1/`](samples/price-tick/v1/) | `SignalLog.Contracts`: `CloudEvent<PriceTickData>`, `PriceTickEvents.Create`, `ContractJson.Options` |
| Several of them in one body, `application/cloudevents-batch+json` ([ADR 0012](../docs/adr/0012-message-contract-and-versioning.md#envelope-of-ticks)) | [`schemas/price-tick-envelope/v1.json`](schemas/price-tick-envelope/v1.json), the shape of the list only | [`samples/price-tick-envelope/v1/`](samples/price-tick-envelope/v1/) | `CloudEvent<PriceTickData>[]`; the answer is `PublishTicksResponse` |

The answers of the Query API ([ADR 0024](../docs/adr/0024-public-demo-and-cost-guard.md)) are contracts too, between the API and the web UI:

| Answer | Schema | Samples | .NET types |
|---|---|---|---|
| `GET /v1/prices/latest` | [`schemas/query/latest-prices/v1.json`](schemas/query/latest-prices/v1.json) | [`samples/query/latest-prices/v1/`](samples/query/latest-prices/v1/) | `SignalLog.Contracts`: `LatestPricesResponse`, `InstrumentPrice`, `QueryRoutes` |
| `GET /v1/instruments/{instrumentId}/bars` | [`schemas/query/bars/v1.json`](schemas/query/bars/v1.json) | [`samples/query/bars/v1/`](samples/query/bars/v1/) | `SignalLog.Contracts`: `BarsResponse`, `PriceBar`, `BarParameters` |
| `GET /v1/bars?instrumentIds=…` | [`schemas/query/bar-series/v1.json`](schemas/query/bar-series/v1.json) | [`samples/query/bar-series/v1/`](samples/query/bar-series/v1/) | `SignalLog.Contracts`: `BarSeriesResponse`, `BarSeries`, `PriceBar`, `BarParameters` |

The live demo API ([ADR 0024](../docs/adr/0024-public-demo-and-cost-guard.md)) answers every operation with the same body, with HTTP 200, HTTP 403 or HTTP 409:

| Answer | Schema | Samples | .NET types |
|---|---|---|---|
| `GET /v1/demo/status`, `POST /v1/demo/start`, `POST /v1/demo/heartbeat` | [`schemas/demo/status/v1.json`](schemas/demo/status/v1.json) | [`samples/demo/status/v1/`](samples/demo/status/v1/) | `SignalLog.Contracts`: `DemoStatusResponse`, `DemoRoutes` |

Its operations are described in [`openapi/demo-v1.json`](openapi/demo-v1.json); none takes a parameter or a body. The test `DemoContractTests` fails when the document and `DemoRoutes` disagree. The messages of the queue `replay-demo` that run the replay adapter during the demo carry no body: `ReplayDemoSlots` names their slot and message ID, which the API and the adapters share.

The routes and parameters of the Query API are described in [`openapi/query-v1.json`](openapi/query-v1.json), OpenAPI 3.0.3, the latest version that API Management supports in full. API Management imports it and refuses a request whose path or query parameters break it with HTTP 400 before the function is called (`validate-parameters`). The document names the operations and their parameters only; the bodies of the answers are described by the schemas above. The test `QueryOpenApiTests` fails when the document and `QueryRoutes` or `BarParameters` disagree. The instruments of `GET /v1/bars` are one string with commas between the instrument IDs, checked by a pattern that repeats the pattern of an instrument ID up to four times. An OpenAPI array would not work here: API Management imports only arrays that repeat the parameter for each value (`explode: true`).

## Reference data

Facts about venues and products that the apps read but never write live under [`reference/`](reference/) (ADR 0025): one folder per kind, which becomes a Cosmos DB container of the same name, and one JSON file per document, named by its ID. The JSON Schemas are in [`reference/schemas/`](reference/schemas/). A change goes through a pull request; after the merge, `iac.yml` loads the files into Cosmos DB with the approval of the infrastructure, and deletes documents that no file holds any more.

| Kind | Schema | Documents | Checked by |
|---|---|---|---|
| Business day calendars | [`reference/schemas/business-calendar.json`](reference/schemas/business-calendar.json) | [`reference/business-calendars/`](reference/business-calendars/): `uk-business-days`, the bank holidays of England and Wales | `BusinessCalendarTests`: the schema, the file name, dates in order, once, inside the coverage and not on a weekend, and coverage of the next 12 months |

A calendar lists every non-business date between `coversFrom` and `coversThrough` with its name, kind, source and the date the source was read. Add the next year from the source before the coverage test fails, and a one-off holiday as soon as it is announced.

The web UI gets TypeScript types of every schema, and the intervals, defaults and limits of the bars, with the most instruments of one request, from the OpenAPI document, from `npm run contracts` in `src/SignalLog.Web` (ADR 0022); CI fails when they are not current.

- Each event schema (JSON Schema 2020-12) describes the whole CloudEvents 1.0 envelope in JSON structured mode together with its `data`. Its `$id` is the raw GitHub URL of the file on `main`; producers send it as `dataschema`.
- Unknown attributes and data fields are allowed: additive changes keep the version, and consumers ignore what they do not know. A breaking change gets a new version: a new `type`, a new schema file and new samples next to the old ones.
- Samples named `valid-*.json` must validate; the contract tests in `tests/SignalLog.Contracts.Tests` check every sample, every message the producer helper writes, and a set of invalid messages that must fail, in CI.
- A query schema describes the JSON body of an answer, with the same `$id` rule. It repeats the formats of the tick schema (UTC timestamp, instrument ID, currency, unit) instead of referring to that file, so each schema reads on its own; the test `Shared_formats_match_the_tick_schema` keeps the copies equal.
- `samples/price-tick/v1/valid-unknown-fields.json` shows that fields added later do not break consumers. It carries two fields that v1 does not define: the CloudEvents extension attribute `partitionkey` at the top level and `openInterest` in `data`. JSON has no comments, so they are named here and in the test `Consumer_reads_a_sample_with_unknown_fields`, which also checks that both are still in the file.
- Wire rules enforced by `ContractJson.Options`: data fields in camelCase, enums as upper-case strings (`LAST`, `REPLAY`), prices as JSON numbers from `decimal`, timestamps in UTC with a trailing `Z` and millisecond precision.
- Reference data (`reference/instruments.json` and others in [the domain model](../docs/domain/model.md#reference-data-stored-changed-through-pull-requests)) will live here too.
