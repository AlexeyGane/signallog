# 0010 — API Management in the ingestion path

| Field | Value |
|---|---|
| Status | Accepted 2026-11-05 (revision 1, 2026-11-29) |
| Date | 2026-10-18 (revised same day after tier verification) |
| Deciders | Solution Architect, Key Developer *(one person, see README)* |
| Related | [0000](0000-cost-optimization-strategy.md), [0005](0005-identity-and-access.md), [0006](0006-compute-hosting.md), [0009](0009-event-driven-ingestion.md), [0012](0012-message-contract-and-versioning.md) |
| Traces to | NFR-SEC-01, NFR-SEC-04 (input validation at the boundary), C4 L2: Ingestion Gateway, Ingress Function |

**Revision 1** (2026-11-29): the decision is unchanged. The ingress function also checks every tick against the JSON Schema the gateway uses, so the local path, which has no API Management, refuses what the gateway would refuse, and a call that bypasses the gateway in Azure cannot put a malformed tick on the topic ([Ingress function](#ingress-function-revision-1)). Authentication stays with the gateway and App Service authentication; it is tested against API Management in Azure.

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
| `send-service-bus-message` | ❌ | ✅ (preview integration) | ❌ |
| `validate-azure-ad-token` | ✅ | ✅ | ✅ |
| `validate-content` | ✅ (max body 4 MB) | ✅ | ✅ |
| `authentication-managed-identity` | ✅ | ✅ | ✅ |
| `rate-limit-by-key` | ❌ | ✅ | ✅ |
| `rate-limit` (per subscription key) | ✅ | ✅ | ✅ |

Notes:

- `send-service-bus-message` is documented for the **classic gateway only** (Developer, Basic, Standard, Premium) and not for Consumption, v2 or workspaces. The how-to page marks the Service Bus integration as preview; the policy reference page does not. Treated as preview.
- Microsoft does not document **regional** restrictions for individual policies; availability is defined per tier/gateway. Regional limits apply to tiers: v2 tiers are available in a subset of regions (in Europe, some regions such as UK South, North Europe and Germany West Central show temporary capacity warnings for some tiers). The Consumption tier's regions are not listed on the v2 availability page; checked in the portal on 2026-11-05: Consumption is offered in Sweden Central, the region chosen in [0006](0006-compute-hosting.md). Sweden Central also has no capacity warning for Basic v2 or Standard v2, the upgrade path named under *Throttling*.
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
- Protected by built-in App Service authentication (Entra ID): only tokens issued to APIM's managed identity are accepted. Consumption-tier APIM has no static outbound IP ([IP addresses](https://learn.microsoft.com/azure/api-management/api-management-howto-ip-addresses)), so IP restrictions are not used.

### Consequences

- Good, because there is no fixed gateway charge; Consumption includes the first 1 million operations per month ([pricing](https://azure.microsoft.com/pricing/details/api-management/), to re-check with [0000](0000-cost-optimization-strategy.md)).
- Good, because every component is GA and secretless.
- Good, because the boundary still validates identity and contract before anything reaches the broker.
- Bad, because one more deployable and one more cold start on the path.
- Bad, because there is no per-producer throttling at the gateway (accepted, see above).

### Confirmation

- Contract test: an invalid payload is rejected with HTTP 400 and never appears in Service Bus, both by the gateway in Azure and by the ingress function alone (unit tests and the integration tests against the Service Bus emulator).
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

- `send-service-bus-message` policy: https://learn.microsoft.com/azure/api-management/send-service-bus-message-policy
- Send messages to Service Bus from APIM (preview): https://learn.microsoft.com/azure/api-management/api-management-howto-send-service-bus
- Feature comparison by tier: https://learn.microsoft.com/azure/api-management/api-management-features
- v2 tier region availability: https://learn.microsoft.com/azure/api-management/api-management-region-availability
- `rate-limit-by-key`: https://learn.microsoft.com/azure/api-management/rate-limit-by-key-policy
- `validate-content` policy: https://learn.microsoft.com/azure/api-management/validate-content-policy
- IP addresses by tier (Consumption and v2 tiers have no dedicated IP): https://learn.microsoft.com/azure/api-management/api-management-howto-ip-addresses
- API Management pricing: https://azure.microsoft.com/pricing/details/api-management/
