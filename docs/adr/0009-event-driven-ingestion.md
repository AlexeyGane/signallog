# 0009 — Event-driven ingestion via Azure Service Bus

| Field | Value |
|---|---|
| Status | Accepted 2026-12-27 (revision 2, 2026-12-28) |
| Date | 2026-10-18 |
| Deciders | Solution Architect, Key Developer *(one person, see README)* |
| Related | [0000](0000-cost-optimization-strategy.md), [0008](0008-data-storage.md), [0010](0010-api-management-ingestion-gateway.md), [0012](0012-message-contract-and-versioning.md), [0013](0013-adapter-control-plane.md) |
| Traces to | NFR-REL-01 (no tick loss), NFR-DATA-01 (idempotent processing), C4 L2: Messaging |

**Revision 1** (2026-12-27, AB#112): the owner accepted this ADR; the decision itself is unchanged. A message may hold many ticks, an envelope, and the ingestion reads both forms ([Envelopes](#envelopes)). The subscription `live-push` is removed, because nothing read it, and the queue `replay-demo` joins the topology. Dead-lettered messages, a growing topic and waiting messages raise alerts ([Alerts](#alerts)), and [Dead-letter messages](#dead-letter) says how they are read. The producer of the envelopes, the ingress, follows in the second pull request of the same story; until then every message holds one tick.

**Revision 2** (2026-12-28, AB#112): the decision is unchanged. The ingress sends envelopes, with a `MessageId` and properties of their own, and a bad tick of an envelope as a message of its own ([Envelopes](#envelopes)).

## Context and Problem Statement

Adapters produce price ticks independently and at different rates. Persistence, live UI push and (later) alerting all consume the same ticks. The producers must not depend on consumer availability, and a failing consumer must not lose data. How are ticks transported from producers to consumers?

## Decision Drivers

- D1 — Decouple producers from consumers; tolerate consumer downtime.
- D2 — Fan-out to multiple independent consumers.
- D3 — Explicit delivery semantics and poison-message handling.
- D4 — Managed, low-cost, managed-identity capable ([0000](0000-cost-optimization-strategy.md), [0005](0005-identity-and-access.md)).

## Considered Options

1. Azure Service Bus Standard: topics and subscriptions
2. Azure Service Bus Basic: one queue
3. Azure Event Grid (namespace topics)
4. Azure Event Hubs
5. Direct writes from adapters to the database (no broker)

## Decision Outcome

**Chosen option:** Option 1.

### Topology

| Entity | Type | Producer | Consumers (subscriptions) |
|---|---|---|---|
| `price-ticks` | topic | Ingress function behind API Management ([0010](0010-api-management-ingestion-gateway.md)) | `persist` → ingestion function |
| `replay-demo` | queue | Query API and the replay adapter, one scheduled message per slot of the live demo ([0024](0024-public-demo-and-cost-guard.md)) | the replay adapter |
| `market-status` | topic | Ingress function, routed by [CloudEvents](../standards/concepts-and-sources.md#cloudevents) `type` ([0019](0019-market-status-events.md)) | `persist` → ingestion function |
| `adapter-heartbeats` | topic | adapters | `status` → admin API ([0013](0013-adapter-control-plane.md)) |
| `adapter-commands` | topic | admin API | one subscription per adapter, filtered on `adapterId` ([0013](0013-adapter-control-plane.md)) |

`price-ticks` and `replay-demo` exist; the other topics come with their stories.

**A subscription exists only together with its consumer.** Until revision 1 `price-ticks` also had the subscription `live-push` for a SignalR broadcaster that was never built ([0015](0015-ui-and-real-time-push.md)). Service Bus kept a copy of every tick in it for 7 days: 11,776 messages on 2026-12-27. The copies fill the topic, and they would hide the messages of the ingestion from the alerts, because the metrics of Service Bus name the topic and not the subscription.[^ms-service-bus-metrics] A later consumer adds its subscription with its code.

<a id="envelopes"></a>
### Envelopes (revision 1)

| | One tick | Envelope |
|---|---|---|
| Content type | `application/cloudevents+json` | `application/cloudevents-batch+json`, a JSON array of the same events[^cloudevents-json-format] |
| Property `contentencoding` | none | `gzip`, a content coding of HTTP,[^rfc-9110] or none for a body that is not compressed |
| Property `traceparent` | Trace of the tick | Trace of the run that sent it |
| `MessageId` | The event ID | The id of the body, all 64 characters (revision 2) |
| Properties `tickcount`, `firsteventtime`, `lasteventtime` | none | The number of ticks and the times of the oldest and the newest event, so that a person can tell messages apart without opening them (revision 2) |
| Read by the ingestion | Since the first version | Since revision 1 |
| Sent by the adapters | Until revision 2 | Since revision 2, also for a single tick |

- **The body has an id:** the SHA-256 of the body before compression, 64 hexadecimal characters. The ingestion computes it for both forms and stores it with each tick ([0008](0008-data-storage.md#envelopes)). Logs and scripts show the first 12 characters; comparisons use all of them.
- **Each message is settled on its own.** One run takes up to 32 messages. A message whose ticks are all stored is completed. One that the store did not take stays unsettled, and Service Bus delivers it again when its lock expires after a minute; the others of the run are completed all the same. The ingestion does not abandon a message: that would deliver it again at once and use up its ten deliveries within seconds while the database is not available. With one delivery per minute, an outage of the database up to about ten minutes passes unnoticed; after that the messages go to the dead-letter queue, with an alert.
- **A bad tick does not take its neighbours along.** The ingestion stores the good ticks of the envelope first and then moves the whole envelope to the dead-letter queue; the description names the index of each bad tick. This is the second line of defence, because the ingress takes bad ticks out before.
- **The ingress sends a bad tick on its own** (revision 2). The good ticks go on in one envelope. Each bad one becomes a message that is not compressed, so a person can read it in the portal; its `MessageId` is the id of the request body, a slash and its index. The ingestion finds it invalid and moves it to the dead-letter queue with the reason, which raises the alert. All messages of one request are sent in one transfer, which Service Bus takes whole or not at all,[^ms-service-bus-sender] and a repeated request gives the same ids, so duplicate detection drops every part of it.
- **The compression is a setting** (revision 2), `Ingress__EnvelopeEncoding`: `gzip` on `prod`, `identity` to read envelopes in the portal while looking for a fault. The ingestion reads both, so the setting can change at any time.
- **A limit on the size.** A body that decompresses to more than 102,400 bytes goes to the dead-letter queue. A small compressed body can otherwise fill the memory of the function.

### Delivery semantics

- **At-least-once.** Consumers are idempotent ([idempotent receiver](../standards/concepts-and-sources.md#eip)): the `eventId` is the Cosmos DB document id ([0008](0008-data-storage.md)).
- **Duplicate detection** on `price-ticks` and `market-status` with `MessageId = eventId`, or the id of an envelope (revision 2), and a 10-minute window, which removes most producer-side retry duplicates before they reach consumers.[^ms-service-bus-duplicate-detection]
- **Ordering is not relied upon.** `latest-prices` is updated only when the incoming `eventTimeUtc` is newer. Sessions are therefore not used, which keeps consumers simple and parallel.
- **Dead-lettering** after the maximum delivery count;[^ms-service-bus-dead-letter] a DLQ message raises an alert ([Alerts](#alerts)) and is reprocessed by a runbook after the cause is fixed.

<a id="alerts"></a>
### Alerts (revision 1)

| Alert | Raised when | Severity | What it means |
|---|---|---|---|
| `dead-letter` | More than 0 messages in a dead-letter queue of `price-ticks` or `replay-demo` | 1, error | A message was given up |
| `topic-size` | `price-ticks` holds more than 5 MB | 1, error | Nobody takes the messages, or bad ticks flood the dead-letter queue, whose messages count towards the size. The topic holds 1 GB; when it is full, no tick is accepted |
| `waiting-messages` | More than 10 messages wait in `price-ticks` for 5 minutes without a break | 2, warning | The ingestion is stopped or too slow |

- **Why a third alert.** With compressed envelopes a stopped ingestion fills 5 MB only after about 1.2 hours at 5 ticks per second (computed). The number of waiting messages shows it within about 6 minutes.
- **Why the smallest number in the window.** A burst that is worked off within the 5 minutes brings the number down to 10 or less at least once, and raises nothing.
- **Cost: USD 0.** Azure bills an alert rule by the time series that it watches: 4 here, of 10 that are free every month, with 1,000 emails.[^ms-azure-monitor-pricing]
- **Receivers.** The mail goes to the role Owner of the subscription, so no address stands in the public repository.[^ms-action-groups] An owner needs an email address in the Entra profile.
- **Limits.** The metrics have no dimension for the subscription.[^ms-service-bus-metrics] A second subscription would need alerts of its own kind. While nothing uses the topic, its metrics fall to 0: an alert then ends although the messages are still there, and starts again with the next demo.

The rules are in `infra/environment/modules/alerts.bicep`, the numbers in `main.bicep`.

<a id="dead-letter"></a>
### Dead-letter messages (revision 1)

Production is read only with tools that Microsoft supports, or with a script of this repository:

- **Service Bus Explorer in the Azure portal** shows single messages. It cannot decompress an envelope or search in it.
- **`eng/messages/Get-TickMessage.ps1`** shows one object per tick: event id, instrument, price, trace, what is wrong with the tick, and why the message was given up. It decompresses and checks with the code of the ingestion. PowerShell filters, searches and groups the objects, and `Out-GridView` shows them in a window. The script only peeks, which neither locks nor removes a message.[^ms-service-bus-browsing] It can keep the messages byte for byte in a file and read that file later.
- **Azure Cloud Shell** runs the same script when no developer machine is at hand.

Desktop tools of the community were rejected: a third-party program with access to production is a risk that the script avoids.

### Consequences

- Good, because a new consumer is a new subscription, with no change to producers.
- Good, because producers keep working while the database or a consumer is down; messages wait in subscriptions.
- Bad, because Standard tier carries a fixed base charge (≈ USD 10/month), accounted for in [0000](0000-cost-optimization-strategy.md).
- Bad, because at-least-once forces every consumer to be idempotent; this is a deliberate design constraint, tested explicitly.

### Confirmation

- Integration test: the same message delivered twice results in one stored tick.
- Unit tests: an envelope with a bad tick stores the others; a message that the store refuses does not bring back the others of its run; the same envelope twice, or its ticks in another envelope, are stored once.
- Pester tests: the limits of one run end before the lock of the subscription; the script reads a kept sample with a compressed envelope, a bad tick and damaged bodies.
- After the deployment: the three alert rules exist, and the test mail of the action group arrives. Until the owner deletes `live-push`, its messages can raise two of the alerts whenever the topic is in use.
- Chaos test: ingestion function stopped for 30 minutes, restarted, no ticks lost.

## Pros and Cons of the Options

### Service Bus Standard topics
- Good, because it offers pub/sub, duplicate detection, DLQ, filters and managed identity.[^ms-service-bus-tiers]
- Bad, because of the fixed monthly base charge.

### Service Bus Basic queue
- Good, because it costs very little.
- Bad, because it has no topics:[^ms-service-bus-tiers] every new consumer requires producer changes or a forwarding function.

### Event Grid
- Good, because it is push-based and cheap per event.
- Bad, because it has no duplicate detection and no transactions, so every duplicate reaches consumers.[^ms-service-bus-compare] *Corrected 2026-11-04: the earlier text said Event Grid offers only notifications, not a durable queue per consumer. Namespace topics do offer pull delivery with queue semantics: receive, acknowledge, release, reject, lock renewal, maximum delivery count and dead-lettering.[^ms-eventgrid-pull-delivery] The decision is unchanged, because duplicate detection is part of the delivery semantics above.*[^ms-eventgrid-namespace-dead-letter]

### Event Hubs
- Good, because it is built for high-throughput streams with replay.
- Bad, because it is oversized for a few ticks per second, with partition and checkpoint management overhead.

### Direct database writes
- Good, because it is the simplest path.
- Bad, because it couples producers to database availability and offers no fan-out.

## More Information

[^cloudevents-json-format]: [CloudEvents, JSON Event Format 1.0.2](../references/index.md#cloudevents-json-format), section JSON Batch Format.
[^rfc-9110]: [RFC 9110](../references/index.md#rfc-9110), section 8.4.1.
[^ms-service-bus-metrics]: [Microsoft Learn, Supported metrics for Microsoft.ServiceBus/Namespaces](../references/index.md#ms-service-bus-metrics), column Dimensions.
[^ms-azure-monitor-pricing]: [Microsoft Azure, Azure Monitor pricing](../references/index.md#ms-azure-monitor-pricing), free units of metric alerts and emails.
[^ms-action-groups]: [Microsoft Learn, Azure Monitor action groups](../references/index.md#ms-action-groups), email to an Azure Resource Manager role.
[^ms-service-bus-browsing]: [Microsoft Learn, Azure Service Bus: message browsing](../references/index.md#ms-service-bus-browsing).
[^ms-service-bus-compare]: [Microsoft Learn, Choose between Azure Event Grid, Event Hubs, and Service Bus](../references/index.md#ms-service-bus-compare), section Messaging features.
[^ms-eventgrid-pull-delivery]: [Microsoft Learn, Azure Event Grid pull delivery overview](../references/index.md#ms-eventgrid-pull-delivery).
[^ms-eventgrid-namespace-dead-letter]: [Microsoft Learn, Dead lettering for event subscriptions to namespace topics in Azure Event Grid](../references/index.md#ms-eventgrid-namespace-dead-letter).
[^ms-service-bus-tiers]: [Microsoft Learn, Service Bus Premium and Standard messaging tiers](../references/index.md#ms-service-bus-tiers), section Choosing a tier.
[^ms-service-bus-sender]: [Microsoft Learn, ServiceBusSender.SendMessagesAsync](../references/index.md#ms-service-bus-sender), section Remarks.
[^ms-service-bus-duplicate-detection]: [Microsoft Learn, Azure Service Bus duplicate message detection](../references/index.md#ms-service-bus-duplicate-detection).
[^ms-service-bus-dead-letter]: [Microsoft Learn, Service Bus dead-letter queues](../references/index.md#ms-service-bus-dead-letter), section Maximum delivery count.
