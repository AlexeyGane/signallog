# 0005 — Identity and access model

| Field | Value |
|---|---|
| Status | Accepted 2026-11-05 (revision of original ADR-005); revision 1, 2026-12-09; revision 2, 2026-12-11; revision 3, 2026-12-12; superseded in part by [0024](0024-public-demo-and-cost-guard.md) on 2026-12-16 (the human users: anonymous visitors and the role `SignalLog.Admin`; the role `SignalLog.Viewer` is dropped) |
| Date | 2026-10-18 |
| Deciders | Solution Architect, Key Developer *(one person, see README)* |
| Supersedes | ADR-005 (original one-line version) |
| Related | [0004](0004-ci-cd-platform.md), [0006](0006-compute-hosting.md), [0010](0010-api-management-ingestion-gateway.md), [0015](0015-ui-and-real-time-push.md), [0024](0024-public-demo-and-cost-guard.md) |
| Traces to | NFR-SEC-01 (no static secrets), NFR-SEC-02 (least privilege), C4 L2 all containers |

**Revision 1** (2026-12-09): the model is unchanged. The revision records how the function apps get their identities and roles in Azure, the one right that GitHub Actions gains to give them those roles, and how the ingress is protected until API Management exists ([Function apps in Azure](#function-apps-revision-1)).

**Revision 2** (2026-12-11): the model is unchanged. The revision records how the adapters, the gateway and the ingress sign in to each other in Azure: the app registration *SignalLog Ingestion API* with its app role `Prices.Publish`, who gets the role and how, and the ingress that accepts only the identity of API Management ([Gateway in Azure](#gateway-revision-2)).

**Revision 3** (2026-12-12): the model is unchanged. The revision records how a person reads the data of an environment in the portal with their own account, and the one role that GitHub Actions may now give a user ([Data readers](#data-readers-revision-3)).

## Context and Problem Statement

The original ADR selected Entra ID, OAuth 2.0 client credentials, RBAC and Key Vault. Client credentials with a client secret made sense when ingestion adapters ran outside Azure. All workloads now run in Azure, so every service-to-service call can use a managed identity: the token flow is still OAuth 2.0, but there is no secret to store, rotate or leak. How do humans, workloads and pipelines authenticate and get authorized?

## Decision Drivers

- D1 — No static secrets for workload-to-workload or pipeline-to-cloud access.
- D2 — [Least privilege](../standards/concepts-and-sources.md#least-privilege), scoped to individual resources.
- D3 — Role-based authorization in the UI (viewer vs admin).
- D4 — Demonstrable OAuth 2.0 usage with Entra ID.

## Considered Options

1. Managed identities + Entra ID app roles + workload identity federation for CI
2. Client credentials with client secrets stored in Key Vault
3. Shared keys / connection strings (SAS)

## Decision Outcome

**Chosen option:** Option 1.

### Model

| Principal | Authenticates to | Mechanism | Authorization |
|---|---|---|---|
| Adapter Function app | API Management | User-assigned managed identity obtains an Entra ID token for the SignalLog Ingestion API app registration (OAuth 2.0 client credentials flow, no secret) | App role `Prices.Publish`, validated by APIM policy ([0010](0010-api-management-ingestion-gateway.md)) |
| API Management | Ingress function | System-assigned managed identity (`authentication-managed-identity` policy) | Ingress function accepts only tokens issued to APIM's identity (App Service authentication) |
| Ingress function | Service Bus | Managed identity | `Azure Service Bus Data Sender` on the `price-ticks` topic[^ms-service-bus-managed-identity] |
| Ingestion Function | Service Bus, Cosmos DB | Managed identity | `Azure Service Bus Data Receiver` on its subscription; Cosmos DB built-in data contributor role scoped to the SignalLog database |
| Admin/Query API | Cosmos DB, Service Bus, ARM | Managed identity | Cosmos DB built-in data reader role (plus contributor on `adapter-status`); `Data Sender` on `adapter-commands`; custom role limited to updating app settings on adapter Function apps ([0013](0013-adapter-control-plane.md)) |
| Data readers | Cosmos DB, Service Bus | Their own Microsoft Entra account in the portal | Cosmos DB Built-in Data Reader on the account; `Azure Service Bus Data Receiver` on the namespace (revision 3) |
| Human users | UI and API | Entra ID sign-in ([OIDC, authorization code + PKCE](../standards/concepts-and-sources.md#oauth)) | App roles `SignalLog.Viewer`, `SignalLog.Admin`; since [0024](0024-public-demo-and-cost-guard.md) visitors are anonymous and only the Admin signs in |
| GitHub Actions | Azure Resource Manager | OIDC workload identity federation ([0004](0004-ci-cd-platform.md))[^ms-workload-identity-federation] | Contributor on the environment's resource group only, and there the right to assign the roles of the function apps and no others (revision 1), and to users only the role of the data readers on Service Bus (revision 3) |

Key Vault remains for genuinely secret material that cannot be replaced by identity (for example, a third-party market data API key in [0011](0011-market-data-sourcing-and-licensing.md)). Access via Key Vault references and RBAC, not access policies.[^ms-key-vault-rbac]

<a id="function-apps-revision-1"></a>

### Function apps in Azure (revision 1)

The environment template (`infra/environment`, [0016](0016-environments-and-infrastructure-as-code.md)) deploys the ingress, the ingestion and the adapters, each as its own function app on its own Flex Consumption plan ([0006](0006-compute-hosting.md)).

- **Identities.** Each app has a system-assigned managed identity, which exists exactly as long as the app. The code signs in with it (`ManagedIdentityCredential`), and so does the Functions host: the host keeps its leases and the deployment package in blobs of the environment's storage account, which has shared keys turned off, and the deployment container is reached with the same identity[^ms-flex-deployment-settings].
- **Roles.** Each identity gets only what its app needs:

  | App | Role | Scope |
  |---|---|---|
  | every app | Storage Blob Data Owner | the storage account of the environment (host and deployment package)[^ms-functions-iac-flex] |
  | every app | Monitoring Metrics Publisher | the Application Insights component; telemetry is sent with the identity (`APPLICATIONINSIGHTS_AUTHENTICATION_STRING`)[^ms-functions-iac-flex] |
  | ingress | Azure Service Bus Data Sender | the topic `price-ticks` |
  | ingestion | Azure Service Bus Data Receiver | the subscription `price-ticks/persist` |
  | ingestion | Cosmos DB Built-in Data Contributor | the database `signallog` |
  | adapters | — | no data role until API Management ([0010](0010-api-management-ingestion-gateway.md)) |

  The names of the role assignments are derived from the resource ID of the app, which is known before the deployment starts, so the what-if of a pull request shows them. If an app is deleted and created again, its new identity cannot take over an assignment of the same name: the owner removes the old assignment first.
- **Delegation to GitHub Actions.** Contributor cannot create role assignments. The identity that deploys an environment is therefore also Role Based Access Control Administrator on the environment's resource group, with a condition from the template *Constrain roles and principal types*: it may add or remove assignments of the four Azure roles in the table above, and only for service principals[^ms-delegate-role-conditions]. It cannot give itself, a user or a group any role, nor give anyone a broader role; revision 3 lets it give users one role on Service Bus. The subscription baseline deploys this assignment, so a workflow cannot change it. The Cosmos DB role is not an Azure role but a role of the account's own data plane; Contributor creates it, so the condition does not limit it, and review of the template does.
- **Ingress until API Management.** App Service authentication on the ingress accepts only Microsoft Entra access tokens whose audience is the app registration *SignalLog Ingress* and answers any other request with HTTP 401[^ms-app-service-auth-entra]. The registration accepts accounts of this directory only, asks for version 2 tokens and preauthorizes the Azure CLI for its scope `user_impersonation`, so the owner can call the ingress with `az account get-access-token`. An app registration lives in Microsoft Graph, outside Azure Resource Manager, so the owner creates it with `eng/azure/Initialize-IngressApplication.ps1` and the parameters file names its client ID. In [0010](0010-api-management-ingestion-gateway.md) API Management becomes the only caller.
- **Adapters until API Management.** The replay adapter is deployed with its function disabled (`AzureWebJobs.ReplayAdapter.Disabled`): it has no way yet to get a token for the ingress.

<a id="gateway-revision-2"></a>

### Gateway in Azure (revision 2)

API Management sits between the adapters and the ingress ([0010](0010-api-management-ingestion-gateway.md), revision 2). Three principals sign in along the path.

- **SignalLog Ingestion API.** The API that the gateway protects is an app registration of its own, with the app role `Prices.Publish` for applications and for users. Microsoft Entra ID puts a role that a user or a service principal, a managed identity too, was given into the `roles` claim of its tokens[^ms-entra-app-roles]. Like *SignalLog Ingress*, the registration accepts accounts of this directory only, asks for version 2 tokens and preauthorizes the Azure CLI for its scope `user_impersonation`. The owner creates it with `eng/azure/Initialize-IngestionApi.ps1`, and the parameters file names its client ID.
- **Adapters.** The adapter function app signs in with its system-assigned identity (revision 1) and asks for a token for `api://<client ID>/.default`. In the client credentials flow a client must ask for this scope and gets every app role that it was given for the API[^ms-identity-default-scope]. It sends the token in the `Authorization` header with the scheme `Bearer`[^rfc-6750]. The adapter keeps the token until shortly before it expires: 5 minutes by default, set by the app setting `Ingress__TokenRefreshBeforeExpiry`. The identity exists only after the deployment, and an app role assignment is a Microsoft Graph object, which a deployment stack cannot create, so the owner runs the same script again after the deployment, and again whenever the app is created anew.
- **Owner.** The script also gives the role to the owner, so the owner can post a test tick through the gateway with a token of the Azure CLI (`Send-TestTick.ps1`). A token issued before the assignment has no role; the Azure CLI renews its token after about an hour.
- **Ingress.** App Service authentication on the ingress now accepts only tokens for *SignalLog Ingress* whose `oid` claim is the object ID of the identity of API Management: a token of any other identity gets HTTP 403, a request without a token HTTP 401[^ms-app-service-auth-entra]. The template knows that object ID, so this needs no step by the owner.

<a id="data-readers-revision-3"></a>

### Data readers (revision 3)

The keys of Cosmos DB and the shared access signatures of Service Bus are turned off (Confirmation), so the owner can't look at the data of prod in the portal with a key either: Data Explorer and Service Bus Explorer need a role for the owner's own account.

- **Roles.** The parameter `dataReaderPrincipalIds` of the environment template lists the object IDs of the people who read the data; `prod.bicepparam` lists the owner. Each of them gets two roles, both from the template, so the what-if of a pull request shows them:

  | Role | Scope | What it allows |
  |---|---|---|
  | Cosmos DB Built-in Data Reader | the Cosmos DB account | read metadata and items, run queries, read the change feed[^ms-cosmos-data-plane-roles] |
  | Azure Service Bus Data Receiver | the Service Bus namespace | receive operations, peek and purge included, in Service Bus Explorer with Microsoft Entra ID authentication[^ms-service-bus-explorer] |

  Service Bus has no built-in role that allows peek and nothing else. A data reader can therefore also receive and purge, which removes messages: the owner uses Peek Mode only, which leaves the messages where they are[^ms-service-bus-explorer]. The Cosmos DB role is a role of the account's data plane, which Contributor creates, like the role of the ingestion (revision 1).
- **Delegation to GitHub Actions.** The condition of revision 1 now has a rule for each principal type: service principals may get the four roles of the function apps, users only `Azure Service Bus Data Receiver`. GitHub Actions still can't give a group any role, nor a user any other role, itself included[^ms-delegate-role-conditions].
- **Manual assignments.** Before this revision the owner gave himself both roles by hand. He removes these assignments before the first deployment with the template, so that each role is given once, by the template, and a change of `dataReaderPrincipalIds` also takes it away.
- **Gateway requests.** For requests to the gateway by hand, `eng/azure/gateway.http` works in Visual Studio and in REST Client of Visual Studio Code. It reads the URL, the owner's token and a new event from `eng/azure/.env`, which `eng/azure/Update-GatewayToken.ps1` writes and Git ignores, so no token is ever in the repository[^ms-vs-http-files].

### Consequences

- Good, because no secret exists that could appear in a log, a repository or a leaked config file.
- Good, because each permission is a reviewable role assignment in IaC.
- Bad, because local development needs a developer identity (`DefaultAzureCredential` via Azure CLI sign-in) and per-developer role assignments in the dev environment.

### Confirmation

- IaC sets `disableLocalAuth` on Service Bus and on the Cosmos DB account, so key-based access is impossible rather than merely unused.[^ms-service-bus-disable-local-auth][^ms-cosmos-rbac]
- A threat model ([STRIDE](../standards/concepts-and-sources.md#stride)) for the ingestion path references this ADR.

## Pros and Cons of the Options

### Managed identities + federation
- Good, because it is secretless and least-privilege by construction.
- Bad, because it has a steeper initial setup and local-dev configuration.

### Client secrets in Key Vault
- Good, because it is simple and portable outside Azure.
- Bad, because secrets expire, must be rotated and can leak.

### SAS keys / connection strings
- Good, because it is the quickest to start.
- Bad, because shared keys carry broad rights and are not tied to an identity.

## More Information

[^ms-flex-deployment-settings]: [Microsoft Learn, Create and manage function apps in the Flex Consumption plan](../references/index.md#ms-flex-deployment-settings), section Configure deployment settings.
[^ms-functions-iac-flex]: [Microsoft Learn, Automate resource deployment for your function app in Azure Functions](../references/index.md#ms-functions-iac-flex), Flex Consumption plan, sections Create storage account, Deployment sources and Application configuration.
[^ms-delegate-role-conditions]: [Microsoft Learn, Examples to delegate Azure role assignment management with conditions](../references/index.md#ms-delegate-role-conditions), section Example: Constrain roles and principal types.
[^ms-app-service-auth-entra]: [Microsoft Learn, Configure your App Service or Azure Functions app to use Microsoft Entra sign-in](../references/index.md#ms-app-service-auth-entra), sections Allowed token audiences, Configure authentication settings and Authorize requests.
[^ms-entra-app-roles]: [Microsoft Learn, Add app roles to your application and receive them in the token](../references/index.md#ms-entra-app-roles), section Declare roles for an application.
[^ms-identity-default-scope]: [Microsoft Learn, Scopes and permissions in the Microsoft identity platform](../references/index.md#ms-identity-default-scope), section The .default scope.
[^rfc-6750]: [RFC 6750, The OAuth 2.0 Authorization Framework: Bearer Token Usage](../references/index.md#rfc-6750), section 2.1.

[^ms-cosmos-data-plane-roles]: [Microsoft Learn, Azure Cosmos DB for NoSQL data plane security reference](../references/index.md#ms-cosmos-data-plane-roles), section Built-in roles.
[^ms-service-bus-explorer]: [Microsoft Learn, Use Service Bus Explorer to run data operations on Service Bus](../references/index.md#ms-service-bus-explorer), sections Prerequisites, Switch authentication type and Peek a message.
[^ms-vs-http-files]: [Microsoft Learn, Use .http files in Visual Studio 2022](../references/index.md#ms-vs-http-files), sections Requests and .env files.

[^ms-workload-identity-federation]: [Microsoft Learn, Workload identity federation concepts](../references/index.md#ms-workload-identity-federation).
[^ms-service-bus-managed-identity]: [Microsoft Learn, Use managed identities to access Azure Service Bus](../references/index.md#ms-service-bus-managed-identity), sections Azure built-in roles for Azure Service Bus and Resource scope.
[^ms-service-bus-disable-local-auth]: [Microsoft Learn, Disable local or shared access key authentication with Azure Service Bus](../references/index.md#ms-service-bus-disable-local-auth).
[^ms-cosmos-rbac]: [Microsoft Learn, Connect to Azure Cosmos DB for NoSQL using role-based access control and Microsoft Entra ID](../references/index.md#ms-cosmos-rbac), section Disable key-based authentication.
[^ms-key-vault-rbac]: [Microsoft Learn, Azure role-based access control (Azure RBAC) vs. access policies (legacy)](../references/index.md#ms-key-vault-rbac).
