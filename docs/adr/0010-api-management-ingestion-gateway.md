# 0010 — API Management in the ingestion path

| Field | Value |
|---|---|
| Status | Accepted 2026-11-05 (revision 1, 2026-11-29; revision 2, 2026-12-11; revision 3, 2026-12-28) |
| Date | 2026-10-18 (revised same day after tier verification) |
| Deciders | Solution Architect, Key Developer *(one person, see README)* |
| Related | [0000](0000-cost-optimization-strategy.md), [0005](0005-identity-and-access.md), [0006](0006-compute-hosting.md), [0009](0009-event-driven-ingestion.md), [0012](0012-message-contract-and-versioning.md), [0026](0026-market-activity-model-and-load-targets.md) |
| Traces to | NFR-SEC-01, NFR-SEC-04 (input validation at the boundary), C4 L2: Ingestion Gateway, Ingress Function |

**Revision 1** (2026-11-29): the decision is unchanged. The ingress function also checks every tick against the JSON Schema the gateway uses, so the local path, which has no API Management, refuses what the gateway would refuse, and a call that bypasses the gateway in Azure cannot put a malformed tick on the topic ([Ingress function](#ingress-function-revision-1)). Authentication stays with the gateway and App Service authentication; it is tested against API Management in Azure.

**Revision 2** (2026-12-11): the decision is unchanged. The revision records how the environment template deploys the gateway, how its policy is written, how a tick keeps its trace through the gateway, and how the replay adapter is turned on for a test ([The gateway in Azure](#gateway-in-azure-revision-2)).

**Revision 3** (2026-12-28, AB#112): the decision is unchanged. The route takes an envelope of ticks next to one tick. The gateway checks the shape, the size and the number of ticks of an envelope, and the ingress checks each tick ([An envelope of ticks](#envelope-revision-3)).

## Context and Problem Statement

All workloads run inside Azure and authenticate with managed identities, so adapters *could* publish directly to Service Bus with the `Data Sender` role. A gateway adds a hop, latency and cost. Does the ingestion path need API Management, which tier, and how does the gateway hand messages to Service Bus?

The first draft of this ADR chose the built-in `send-service-bus-message` policy on the Consumption tier. Verification against Microsoft documentation showed that combination does not exist (see *Policy availability* below).

## Decision Drivers

- D1 — A single, governed entry point for all producers, including future external ones.
- D2 — Contract validation at the boundary, so malformed ticks never reach the broker.
- D3 — Contract versioning independent of the broker topology ([0012](0012-message-contract-and-versioning.md)).
- D4 — Secretless end to end ([0005](0005-identity-and-access.md)).
- D5 — Cost within [0000](0000-cost-optimization-strategy.md): no fixed monthly gateway charge.

## Policy availability (verified 2026-10-18)

| Policy | Consumption | Classic (Developer/Basic/Standard/Premium) | v2 (Basic v2/Standard v2/Premium v2) |
|---|---|---|---|
| `send-service-bus-message` | ❌ | ✅ (preview integration)[^ms-apim-send-service-bus] | ❌ |
| `validate-azure-ad-token` | ✅ | ✅ | ✅ |
| `validate-content` | ✅ (max body 4 MB)[^ms-apim-validate-content] | ✅ | ✅ |
| `authentication-managed-identity` | ✅ | ✅ | ✅ |
| `rate-limit-by-key` | ❌ | ✅ | ✅[^ms-apim-rate-limit-by-key] |
| `rate-limit` (per subscription key) | ✅ | ✅ | ✅ |

Notes:

- `send-service-bus-message` is documented for the **classic gateway only** (Developer, Basic, Standard, Premium)[^ms-apim-send-service-bus-policy] and not for Consumption, v2 or workspaces. The how-to page marks the Service Bus integration as preview;[^ms-apim-send-service-bus] the policy reference page does not.[^ms-apim-send-service-bus-policy] Treated as preview.
- Microsoft does not document **regional** restrictions for individual policies; availability is defined per tier/gateway.[^ms-apim-features] Regional limits apply to tiers: v2 tiers are available in a subset of regions (in Europe, UK South shows a temporary capacity warning for Basic v2 and Standard v2, and North Europe and Germany West Central for workspace gateways).[^ms-apim-region-availability] The Consumption tier's regions are not listed on the v2 availability page; checked in the portal on 2026-11-05: Consumption is offered in Sweden Central, the region chosen in [0006](0006-compute-hosting.md). Sweden Central also has no capacity warning for Basic v2 or Standard v2, the upgrade path named under *Throttling*.
- The policy's `message-id` attribute must be a valid **GUID**. This drives the identifier choice in [0012](0012-message-contract-and-versioning.md).

## Considered Options

1. APIM classic tier (Developer or Basic) → Service Bus via `send-service-bus-message`
2. **APIM Consumption → thin ingress function → Service Bus**
3. APIM Basic v2 → thin ingress function → Service Bus
4. No gateway: adapters publish directly to Service Bus

## Decision Outcome

**Chosen option:** Option 2.

```text
Adapter ──(MI token, app role Prices.Publish)──► APIM Consumption
   validate-azure-ad-token · validate-content · /v1/ticks routing
   authentication-managed-identity (token for the ingress function)
                                        ──► func-signallog-ingress (HTTP)
                                              ──(MI, Data Sender)──► Service Bus topic price-ticks
```

### Gateway responsibilities (APIM Consumption)

| Concern | Policy |
|---|---|
| Authentication of producers | `validate-azure-ad-token`: audience = Ingestion API app ID, required role `Prices.Publish` |
| Contract validation | `validate-content` with the JSON schema of the active version, `max-size` 64 KB |
| Versioning | URL segment (`/v1/ticks`); each version maps to a schema and a backend route |
| Call to backend | `authentication-managed-identity` obtains a token for the ingress function's app registration; `traceparent` forwarded |
| Throttling | Not enforced per caller in the gateway: `rate-limit-by-key` is unavailable on Consumption and `rate-limit` requires subscription keys (a shared secret, rejected by [0005](0005-identity-and-access.md)). Producers are internal and trusted; back-pressure comes from the ingress function's concurrency limit and Service Bus. Revisit if an external producer is added (move to Basic v2 or issue subscription keys for that producer only). |

<a id="ingress-function-revision-1"></a>

### Ingress function ("thin", revision 1)

- One HTTP-triggered function in `func-signallog-ingress` ([0006](0006-compute-hosting.md)) on `POST /v1/ticks`, the route of the gateway: checks the media type (`application/cloudevents+json`, else HTTP 415) and the body against the schema of the active version, the same file `validate-content` uses (`contracts/schemas/price-tick/v1.json`, embedded in the build; else HTTP 400 with the schema errors); then sends the body unchanged to `price-ticks` with `MessageId = id`, `Subject = type` and `traceparent` as an application property, and returns HTTP 202 Accepted. No business logic, no database access.
- Why the check is repeated behind the gateway: API Management has no local emulator, and its self-hosted gateway runs only with a Developer or Premium instance in Azure, which [0000](0000-cost-optimization-strategy.md) rules out. Without the check, the local path would put malformed ticks on the topic, and in Azure a misconfigured gateway or a call that bypasses it would too. One schema file serves both checks, so they cannot drift apart.
- The function sends with `ServiceBusClient`: the isolated-worker Service Bus output binding cannot send a `ServiceBusMessage`, so it cannot set `MessageId`.
- Protected by built-in App Service authentication (Entra ID): only tokens issued to APIM's managed identity are accepted. Consumption-tier APIM has no static outbound IP, so IP restrictions are not used.[^ms-apim-ip-addresses]

<a id="gateway-in-azure-revision-2"></a>

### The gateway in Azure (revision 2)

- **Template.** `infra/environment/modules/api-management.bicep` deploys the instance on the Consumption tier with a system-assigned identity and the schema of a tick; `ticks-api.bicep` deploys the API `v1` with the operation `POST /ticks`, without a subscription key. They are two modules because the ingress accepts only the identity of the instance, while the API calls the ingress: one module for both would depend on itself.
- **Policy** (`ticks-policy.xml`, in this order):
  1. `validate-azure-ad-token`: a token of this directory for *SignalLog Ingestion API*, its client ID or `api://<client ID>` as the audience, with `Prices.Publish` in the `roles` claim, else HTTP 401[^ms-apim-validate-azure-ad-token];
  2. `validate-content`: the body of `application/cloudevents+json`, at most 64 KB, against the global schema `price-tick-v1`, else HTTP 400[^ms-apim-validate-content]. The template loads the schema from `contracts/schemas/price-tick/v1.json`, the file the ingress embeds, as the document of the schema[^ms-apim-global-schemas], so the two checks still cannot drift apart;
  3. `authentication-managed-identity` with the client ID of *SignalLog Ingress*: the gateway replaces the token of the producer with a token of its own identity[^ms-apim-authentication-managed-identity], the only one that the ingress accepts ([0005](0005-identity-and-access.md), revision 2).
- **Open point: the JSON Schema draft.** The schema uses draft 2020-12 (`$defs`, `const`). The page on `validate-content` names no draft that the policy supports[^ms-apim-validate-content]. `Send-TestTick.ps1` checks it on every run: a tick without its source must get HTTP 400 from the gateway with the words "does not conform", and the sample tick HTTP 202. If the first run fails there, the schema or the policy changes in a follow-up of this story before any adapter is turned on.
- **Trace.** An adapter sends the `traceparent` of the tick as an HTTP header too, not only in the body. `HttpClient` adds its own trace context only to a request that has none[^dotnet-diagnostics-handler], so the header is the one of the tick. The gateway passes the other headers to the ingress, whose request joins the trace of the tick; `Send-TestTick.ps1` fails when the request of the ingress isn't in that trace.
- **Replay adapter.** The template keeps the function `ReplayAdapter` disabled (`AzureWebJobs.ReplayAdapter.Disabled`), so it costs nothing while nobody watches ([0000](0000-cost-optimization-strategy.md)). `eng/azure/Set-ReplayAdapter.ps1` turns it on for a number of minutes and then off; changing the app setting restarts the app[^ms-functions-disable], and the next deployment turns it off too. On, it publishes 6 ticks a minute, 8,640 a day: far below the 1 million operations a month that the Consumption tier includes.

<a id="envelope-revision-3"></a>

### An envelope of ticks (revision 3)

An adapter collects ticks for a quarter of a second and sends them in one request ([0026](0026-market-activity-model-and-load-targets.md#packing)). The route stays `POST /v1/ticks`; the content type tells the two forms apart.

| | One tick | Envelope |
|---|---|---|
| Content type | `application/cloudevents+json` | `application/cloudevents-batch+json` |
| The gateway checks | The tick, against `price-tick/v1.json` | A list of 1 to 100 objects, against `price-tick-envelope/v1.json` |
| The ingress checks | The same schema again | Each tick, against `price-tick/v1.json` |
| A bad tick | HTTP 400, nothing is sent | HTTP 202; the good ticks go on, and the bad one goes to the dead-letter queue with its reason ([0009](0009-event-driven-ingestion.md#envelopes)) |
| A body that is not JSON, no list, or empty | HTTP 400 | HTTP 400 |
| Answer | HTTP 202 without a body | HTTP 202 with `{"accepted": 7, "rejected": 1}` |

- **Why the gateway does not check the ticks of an envelope.** `validate-content` accepts or refuses a body as a whole. With the schema of a tick inside, one bad tick would refuse up to 99 good ones, which [0026](0026-market-activity-model-and-load-targets.md#packing) rules out, and the reason would name only the first errors. The adapter would also repeat the request without a chance of success.
- **Why HTTP 202 for an envelope with a bad tick.** The ingress has taken charge of every tick, good or bad, so there is nothing to send again. The adapter logs a warning with the number of rejected ticks and counts them in a metric.
- **Two numbers, one place.** `envelopeMaxTicks` (100) in `main.bicep` is `maxItems` of the schema in the gateway and `Demo__EnvelopeMaxTicks` of the adapters. `maxRequestBytes` (65,536) is `max-size` of the policy. It can rise to 102,400 bytes without a change of the ingestion, which refuses larger bodies; that is a limit of ours and not of the gateway, which allows 4 MB.[^ms-apim-validate-content]
- **A schema whose root is a list works** (checked on `prod` 2026-12-29). The page on `validate-content` neither promises nor excludes it,[^ms-apim-validate-content] so `Send-TestTick.ps1` checks it on every run: a body that is no list must get HTTP 400 from the gateway, and an envelope with one tick HTTP 202. It runs after the deployment and before the first demo.

### Consequences

- Good, because there is no fixed gateway charge; Consumption includes the first 1 million operations per month[^ms-apim-pricing] (to re-check with [0000](0000-cost-optimization-strategy.md)).
- Good, because every component is GA and secretless.
- Good, because the boundary still validates identity and contract before anything reaches the broker.
- Bad, because one more deployable and one more cold start on the path.
- Bad, because there is no per-producer throttling at the gateway (accepted, see above).

### Confirmation

- Contract test: an invalid payload is rejected with HTTP 400 and never appears in Service Bus, both by the gateway in Azure and by the ingress function alone (unit tests and the integration tests against the Service Bus emulator).
- An envelope with a bad tick is accepted, its good ticks are sent, and the bad one travels apart (unit tests and the integration test against the Service Bus emulator).
- A call without the `Prices.Publish` role is rejected with HTTP 401 or HTTP 403.
- A direct call to the ingress function without APIM's token is rejected with HTTP 401.

## Pros and Cons of the Options

### Classic tier + `send-service-bus-message`
- Good, because there is no custom code between gateway and broker.
- Bad, because classic tiers carry a fixed monthly charge far above the [0000](0000-cost-optimization-strategy.md) envelope (Developer has no SLA and is not meant for production), and the integration is preview.

### Consumption + thin function
- Good, because it is pay-per-call, GA, and secretless.
- Bad, because of the extra hop and no per-caller rate limiting.

### Basic v2 + thin function
- Good, because `rate-limit-by-key` and more features are available.
- Bad, because of the fixed monthly charge, without enabling the Service Bus policy either.

### No gateway
- Good, because it is the simplest and cheapest.
- Bad, because there is no boundary validation or versioning; every producer is coupled to the broker.

## More Information

[^ms-apim-validate-azure-ad-token]: [Microsoft Learn, Validate Microsoft Entra token](../references/index.md#ms-apim-validate-azure-ad-token), sections Attributes and Elements.
[^ms-apim-validate-content]: [Microsoft Learn, Validate content](../references/index.md#ms-apim-validate-content), sections Attributes, Schemas for content validation and Validation errors.
[^ms-apim-global-schemas]: [Microsoft Learn, Microsoft.ApiManagement service/schemas](../references/index.md#ms-apim-global-schemas), section GlobalSchemaContractProperties.
[^ms-apim-authentication-managed-identity]: [Microsoft Learn, Authenticate with managed identity](../references/index.md#ms-apim-authentication-managed-identity), sections Attributes and Usage.
[^dotnet-diagnostics-handler]: [dotnet/runtime, DiagnosticsHandler.cs](../references/index.md#dotnet-diagnostics-handler), method InjectHeaders.
[^ms-functions-disable]: [Microsoft Learn, How to disable functions in Azure Functions](../references/index.md#ms-functions-disable), section Disable a function.

[^ms-apim-send-service-bus-policy]: [Microsoft Learn, API Management policy reference: send-service-bus-message](../references/index.md#ms-apim-send-service-bus-policy), section Usage.
[^ms-apim-send-service-bus]: [Microsoft Learn, How to send messages to Azure Service Bus](../references/index.md#ms-apim-send-service-bus).
[^ms-apim-rate-limit-by-key]: [Microsoft Learn, API Management policy reference: rate-limit-by-key](../references/index.md#ms-apim-rate-limit-by-key), section Usage.
[^ms-apim-features]: [Microsoft Learn, Feature-based comparison of the Azure API Management tiers](../references/index.md#ms-apim-features), note 5.
[^ms-apim-region-availability]: [Microsoft Learn, Availability of v2 tiers and workspace gateways](../references/index.md#ms-apim-region-availability).
[^ms-apim-ip-addresses]: [Microsoft Learn, IP addresses of Azure API Management](../references/index.md#ms-apim-ip-addresses), section on the Consumption and v2 tiers.
[^ms-apim-pricing]: [Microsoft Azure, API Management pricing](../references/index.md#ms-apim-pricing).
