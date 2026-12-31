# 0007 — Observability platform

| Field | Value |
|---|---|
| Status | Accepted 2026-11-05 (expands original ADR-008); revision 1, 2026-12-25 |
| Date | 2026-10-18 (revision 1: 2026-12-25) |
| Deciders | Solution Architect, Key Developer *(one person, see README)* |
| Supersedes | ADR-008 (original one-line version) |
| Related | [0000](0000-cost-optimization-strategy.md), [0006](0006-compute-hosting.md), [0009](0009-event-driven-ingestion.md), [0013](0013-adapter-control-plane.md), [0026](0026-market-activity-model-and-load-targets.md), [0028](0028-local-orchestration-with-aspire.md) |
| Traces to | NFR-OPS-01 (end-to-end tracing), NFR-OPS-02 (data freshness alerting), NFR-COST-01 |

**Revision 1** (2026-12-25, AB#109): the decision is unchanged. The volume of telemetry in `prod` no longer grows with the rate of ticks: metrics replace the log records of each tick, requests are sampled, and the function apps log warnings and errors only. The section [Telemetry in `prod`](#telemetry-in-prod-revision-1) says how, and why the Functions host does not export through OpenTelemetry yet.

## Context and Problem Statement

A price tick crosses six hops: adapter → API Management → ingress function → Service Bus → ingestion function → Cosmos DB → UI. Diagnosing a missing or late price requires one trace across all hops, metrics on freshness, and alerts. The original ADR-008 chose Serilog + OpenTelemetry + Application Insights + Azure Monitor and referred cost governance to an ADR-012 that does not exist; cost controls are therefore defined here.

## Decision Drivers

- D1 — One distributed trace per tick across all hops.
- D2 — Vendor-neutral instrumentation (OpenTelemetry).
- D3 — Business-level signals: data staleness per instrument, adapter health.
- D4 — Observability cost capped within [0000](0000-cost-optimization-strategy.md).

## Considered Options

1. OpenTelemetry (`Microsoft.Extensions.Logging` + OTel SDK) exporting to Application Insights via the Azure Monitor exporter[^ms-functions-opentelemetry]
2. Serilog + OpenTelemetry + Application Insights (original ADR-008)
3. Application Insights SDK only (classic)

## Decision Outcome

**Chosen option:** Option 1. Logging goes through the standard `ILogger` abstraction; OpenTelemetry collects logs, traces and metrics. Serilog is not required: in a Functions isolated host it adds a second logging pipeline to configure, and its main benefits (structured logging, enrichment) are covered by `ILogger` message templates and OTel resource attributes. This is a deliberate change from the original ADR and can be reversed if a Serilog-specific sink is needed.

<a id="distributed-trace"></a>
### Signals

| Signal | Source | Use |
|---|---|---|
| Distributed trace | W3C `traceparent` propagated from the adapter, through APIM and the ingress function, into Service Bus application properties, and picked up by the ingestion function | End-to-end view of one tick |
| `signallog.tick.age_seconds` (histogram) | Ingestion: `now − eventTimeUtc` when a tick is stored for the first time, with the tag `target`: `warm`, `cold-start` or `over` (revision 1) | NFR latency target |
| `signallog.adapter.ticks`, `signallog.ingress.ticks`, `signallog.ingestion.ticks` (counters, revision 1) | Ticks published; ticks accepted, refused, or rejected inside an accepted envelope; ticks stored, already stored, not stored or dead-lettered. The last two carry the tag `outcome` | Rate per hop, and where ticks get lost |
| `signallog.ingestion.messages` (counter, 2026-12-27) | Messages completed, dead-lettered or left for another delivery, by the tag `settlement` | How well ticks are packed ([0026](0026-market-activity-model-and-load-targets.md#packing)), and failures of the store |
| `signallog.instrument.staleness_seconds` (gauge) | Admin API from heartbeats ([0013](0013-adapter-control-plane.md)) | Freshness alert during trading hours |
| Adapter heartbeat | `adapter-heartbeats` topic | Adapter liveness vs. data flowing |
| Dead-letter count | Service Bus metrics | Poison-message alert |

### Alerts (Azure Monitor)

- Staleness > threshold for any instrument during its trading session ([0017](0017-time-and-timezones.md)).
- Dead-letter message count > 0, the size of the topic, and messages that wait for minutes: built 2026-12-27, with their numbers and limits in [0009](0009-event-driven-ingestion.md#alerts).
- Function failure rate > 5% over 15 minutes.
- Budget alerts are owned by [0000](0000-cost-optimization-strategy.md).

### One trace for an envelope (2026-12-27)

A message can hold ticks of several traces ([0009](0009-event-driven-ingestion.md#envelopes)). The ingestion writes one span per message. It continues the trace in the `traceparent` of the message, the trace of the run that sent it, and has a span link to each other trace among its ticks. Every tick keeps its own `traceparent` in the database. The spans are written only where something listens, which is Aspire on a developer machine; `prod` still sends metrics and no spans of the worker.

**In `prod` the path of a tick has two traces** (checked 2026-12-29). The gateway passes on the trace of the envelope, so the request of the ingress is in it. One run of the ingestion takes several messages, so the Functions host gives its request a trace of its own and writes the traces of the messages into the custom dimension `_MS.links`. A query finds the run by that link (`infra/README.md`, section *Telemetry*), and `Send-TestTick.ps1` checks on every run that the link is there. While the live demo runs, the sampling leaves out most requests, of each app on its own, so only a part of the paths is complete. Errors and warnings are always there, and every tick in the database keeps its `traceparent`.

### Cost controls

- Workspace-based Application Insights with a **daily cap** set on both the Application Insights resource and the Log Analytics workspace: the effective cap is the lower of the two, and a workspace has no cap until one is enabled.[^ms-monitor-daily-cap] *Corrected 2026-12-08: the daily cap of Application Insights cannot be set from a template, so IaC sets the workspace cap, which already bounds both ([0016](0016-environments-and-infrastructure-as-code.md#environment-template-revision-3)).*
- Sampling for request traces;[^ms-appinsights-otel-sampling] exceptions and dead-letter events never sampled. *Corrected 2026-12-25: the earlier text said "successful request traces"; the sampling of the Functions host does not tell a failed request from a successful one ([revision 1](#telemetry-in-prod-revision-1)).*
- Default retention: 30 days for workspace tables, 90 days for the tables that have a 90-day default, such as Application Insights tables; 31 days are included in the ingestion price.[^ms-monitor-data-retention] *Corrected 2026-11-04: the earlier text said "30-day retention (default)" for all data.*

<a id="telemetry-in-prod-revision-1"></a>
### Telemetry in `prod` (revision 1)

**The problem.** A tick wrote about 20 KB, so the daily limit of 0.1 GB was reached after about 5,000 ticks. Everything after that was lost until the next day, exceptions included. Billed size per tick on 2026-12-22 and 2026-12-23, 372 ticks:

| Function app | Log records | Requests | Total |
|---|---|---|---|
| Ingress | 7.3 KB | 1.2 KB | 8.5 KB |
| Ingestion | 4.8 KB | 1.4 KB | 6.2 KB |
| Adapters, one run per 2 ticks | 4.6 KB | 0.6 KB | 5.2 KB |
| **Sum** | **16.7 KB** | **3.2 KB** | **≈ 20 KB** |

[0026](0026-market-activity-model-and-load-targets.md#cost) measured 16 KB without the adapters. At 5 ticks per second a demo of 60 minutes has 18,000 ticks. The requests alone would then take 57 MB, over half of the limit, so removing the log records is not enough.

**What is written now:**

| Telemetry | In `prod` | How |
|---|---|---|
| Exceptions, warnings, dead-letter events | Every one | They are log records at Warning or above, and nothing samples them |
| Requests, one per invocation | At most about 0.5 per second and instance | Adaptive sampling of the Functions host, for the type `Request` only[^ms-functions-host-json] |
| Counts per function: runs, failures, duration | Every 30 seconds while the function runs | `Host.Aggregator`,[^ms-functions-configure-monitoring] not affected by sampling |
| The metrics of SignalLog in the table *Signals* | Once a minute per instance | OpenTelemetry in the worker, sent by the Azure Monitor exporter |
| Request units of a read of bars | Every one | A log record; a page reads bars once a minute |
| Other log records at Information | Not written | Log levels |

The log levels and the sampling are app settings in `function-app.bicep`, not values in `host.json`. A local run under Aspire therefore keeps all its telemetry ([0028](0028-local-orchestration-with-aspire.md#telemetry)), and the owner can lower a level for a while without a deployment; the next deployment of the infrastructure restores it.

**How the metrics leave `prod`.** Three ways were compared:

1. **The Azure Monitor exporter in the worker, for metrics only (chosen).** It sends one aggregated record per series and minute, whatever the rate of ticks, and uses the identity of the app.
2. **OpenTelemetry in the worker and in the host** (`telemetryMode` in `host.json`). It is the target of this ADR, but it changes every record at once: the settings of `logging.applicationInsights` no longer apply,[^ms-functions-opentelemetry] and sampling would have to be decided per trace, where a log record of a trace that is not sampled can be dropped too.[^ms-appinsights-otel-sampling] That needs a story of its own, after the peak mode of the demo.
3. **Metrics through `ILogger` and the host.** The host writes one record per call, so the volume would again grow with the rate.

With way 1 the worker must not call `UseFunctionsWorkerDefaults()`, which the documentation shows for the exporter. The method tells the host to stop sending telemetry on behalf of the worker.[^gh-functions-worker-opentelemetry] The host is what sends the exceptions of the functions, so they would be lost. A unit test checks this.

**No percentiles.** Azure Monitor reduces a histogram to minimum, maximum, average, sum and count.[^ms-appinsights-otel-add-modify] A p95 cannot be read from it, so each age carries the target of [NFR-PERF-02](../requirements/nfr.md#nfr-perf-02) that it met, and a query divides the counts. The seconds of both targets and the buckets of the histogram depend on the hardware and the implementation, so they are app settings of the ingestion (`TickAge__…`, `infra/README.md`, section *Telemetry*), and the tag names the target instead of its seconds.

**Limits:**

- The request of a failed invocation can be missing, because the sampling does not look at the result. Its exception and its error record are always there, with the same operation ID.
- The first requests after a start are all written; the sampling adapts within about two minutes. *Corrected 2026-12-25: the earlier text said "within about a minute". The app setting that shortened this time had a name of 104 characters, and with a name over 100 characters App Service refuses every change of the app settings in the portal, so it was removed.*
- Many errors are many records: a fault in every invocation at 5 ticks per second can still reach the daily limit. The alert on the failure rate, listed under *Alerts*, is meant for that case; it is not built yet.

### Consequences

- Good, because a single trace view across all hops is a strong, demonstrable capability.
- Good, because instrumentation is portable to any OTel backend.
- Good, because after revision 1 the volume depends on the minutes of the demo and the number of instances, not on the number of ticks.
- Bad, because after revision 1 `prod` has no record of a single stored tick. The tick is in Cosmos DB with its trace ID, and the counters show whether ticks are missing; a local run still logs each one.
- Bad, because propagating trace context through Service Bus requires explicit handling in adapter and ingestion code; covered by an integration test.

### Confirmation

- Integration test asserts that the ingestion span has the adapter span as an ancestor.
- Revision 1: 60 minutes of demo at 5 ticks per second, background included, take at most 50 MB, half of the daily limit, calculated from the measured KB per tick after the deployment. A deliberate error is in Application Insights with its exception and its error record.
- Runbook "Missing prices" starts from the staleness alert and the end-to-end trace.

## Pros and Cons of the Options

### OTel + ILogger
- Good, because it is a single pipeline and standard abstractions.
- Bad, because fewer ready-made sinks than Serilog.

### Serilog + OTel
- Good, because Serilog is familiar and has rich sinks.
- Bad, because two pipelines must be configured and kept consistent.

### Classic Application Insights SDK
- Good, because it is the simplest to start.
- Bad, because it is not vendor-neutral, and Microsoft recommends OpenTelemetry for new Application Insights projects.[^ms-appinsights-faq]

## More Information

- Distro or standalone exporter in the Functions isolated worker:[^ms-appinsights-faq-exporter] the standalone exporter since revision 1, because the worker sends only metrics.

[^ms-monitor-daily-cap]: [Microsoft Learn, Set daily cap on Log Analytics workspace](../references/index.md#ms-monitor-daily-cap), section Application Insights.
[^ms-monitor-data-retention]: [Microsoft Learn, Manage data retention in a Log Analytics workspace](../references/index.md#ms-monitor-data-retention), section Default retention.
[^ms-appinsights-faq]: [Microsoft Learn, Application Insights FAQ](../references/index.md#ms-appinsights-faq), question Should I use OpenTelemetry for new Application Insights projects?
[^ms-appinsights-faq-exporter]: [Microsoft Learn, Application Insights FAQ](../references/index.md#ms-appinsights-faq), question When should I use the Azure Monitor OpenTelemetry exporter?
[^ms-functions-opentelemetry]: [Microsoft Learn, Use OpenTelemetry with Azure Functions](../references/index.md#ms-functions-opentelemetry).
[^ms-appinsights-otel-sampling]: [Microsoft Learn, Sampling in Azure Monitor Application Insights with OpenTelemetry](../references/index.md#ms-appinsights-otel-sampling).
[^ms-functions-configure-monitoring]: [Microsoft Learn, How to configure monitoring for Azure Functions](../references/index.md#ms-functions-configure-monitoring), section Configure categories.
[^ms-functions-host-json]: [Microsoft Learn, host.json reference for Azure Functions 2.x and later](../references/index.md#ms-functions-host-json), section applicationInsights.samplingSettings.
[^gh-functions-worker-opentelemetry]: [Azure Functions .NET worker, ConfigureFunctionsOpenTelemetry.cs](../references/index.md#gh-functions-worker-opentelemetry).
[^ms-appinsights-otel-add-modify]: [Microsoft Learn, Add and modify OpenTelemetry for .NET, Java, Node.js, and Python applications](../references/index.md#ms-appinsights-otel-add-modify), section Collect custom telemetry.
