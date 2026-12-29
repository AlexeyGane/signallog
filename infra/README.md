# Infrastructure as code

The Azure resources of SignalLog in Bicep ([ADR 0016](../docs/adr/0016-environments-and-infrastructure-as-code.md)).

| Folder | Scope | Deployed by |
|---|---|---|
| `subscription` | the subscription: one resource group per environment, their tags, the monthly budget and the identities of GitHub Actions | the subscription owner, with `eng/azure/Deploy-AzureSubscription.ps1` |
| `environment` | one environment in `rg-signallog-<env>`: monitoring, storage, Service Bus, Cosmos DB, the function apps of the ingress, the ingestion, the adapters and the Query API, the APIs of the gateway, and the Static Web App of the web UI | GitHub Actions, with `.github/workflows/iac.yml`, which `deploy.yml` calls, after the owner approves the run; the code of the function apps with `.github/workflows/functions.yml` and the web UI with `.github/workflows/web.yml` ([ADR 0023](../docs/adr/0023-deployment-pipelines.md)) |

`bicepconfig.json` raises the linter rules that guard against mistakes to errors. CI compiles every `.bicep` and `.bicepparam` file under `infra` with a pinned Bicep version and fails on any error.

## Subscription baseline

What it creates is described in [ADR 0016, Subscription baseline](../docs/adr/0016-environments-and-infrastructure-as-code.md#subscription-baseline-revision-1). Today only `prod` is in the list of environments.

You need the Azure CLI, signed in as an owner of the subscription, and the GitHub CLI, signed in as an administrator of the repository:

```powershell
az login
az account set --subscription '<subscription name or id>'
gh auth status
```

The GitHub Environment of each environment must exist before the deployment, because the script writes the identifiers of its Azure identity there. The repository settings create it:

```powershell
pwsh -File eng/github/Initialize-GitHubSettings.ps1
```

See what would change, as a what-if of the stack `stack-signallog-subscription`, then deploy:

```powershell
pwsh -File eng/azure/Deploy-AzureSubscription.ps1 -WhatIf
pwsh -File eng/azure/Deploy-AzureSubscription.ps1
```

The script deploys the template as the deployment stack `stack-signallog-subscription` and lists what the stack manages. It is safe to run again. The budget alerts go to the address you are signed in with; pass `-BudgetEmail` to use another one. The address is handed to Bicep in the environment variable `SIGNALLOG_BUDGET_EMAIL` and is not stored in the repository. When the budget exists already, the script reads its first day and hands it over in `SIGNALLOG_BUDGET_START`, so a run in a later month never moves the start of the budget.

For each environment the script also deploys four identities in `rg-signallog-cicd` and writes `AZURE_CLIENT_ID`, `AZURE_TENANT_ID` and `AZURE_SUBSCRIPTION_ID` to their GitHub Environments as secrets: `id-signallog-github-<env>`, Contributor on `rg-signallog-<env>`, where it may also assign the roles of the function apps to their identities and no other role, for the GitHub Environment `<env>`, and `id-signallog-github-<env>-plan` for `<env>-plan`, which may only read there and write the what-if results of deployment stacks (the custom role `SignalLog stack what-if reader`), `id-signallog-github-<env>-code` for `<env>-code`, which may only publish the code of the function apps there, list their functions and read the state of their hosts (the custom role `SignalLog function code publisher`, [ADR 0023](../docs/adr/0023-deployment-pipelines.md)), and `id-signallog-github-<env>-web` for `<env>-web`, which may only read the Static Web App there and its deployment token (the custom role `SignalLog web publisher`). Why the identity lives apart, and which subject it trusts: [ADR 0016, GitHub Actions identity](../docs/adr/0016-environments-and-infrastructure-as-code.md#github-actions-identity-revision-2).

To check the sign-in, deploy the infrastructure by hand and watch the run:

```powershell
gh workflow run deploy.yml --ref main -f part=iac
gh run watch
```

The job asks you to approve it on the GitHub Environment `prod`, signs in as the identity, fails unless the identity sees exactly `rg-signallog-prod`, and deploys the environment template. If the sign-in fails with AADSTS700213, the error names the subject that GitHub sent; compare it with the subject that the script printed.

To check the result in the portal: **Resource groups** shows `rg-signallog-prod` with the tags `app`, `env` and `repo`; **Cost Management** > **Budgets** shows `budget-signallog-monthly` with four alert conditions; `rg-signallog-cicd` holds `id-signallog-github-prod`, `id-signallog-github-prod-plan`, `id-signallog-github-prod-code` and `id-signallog-github-prod-web`, whose **Federated credentials** list `github-environment-prod`, `github-environment-prod-plan`, `github-environment-prod-code` and `github-environment-prod-web`.

## Environment

What the template creates and how it is deployed is described in [ADR 0016, Environment template and pipeline](../docs/adr/0016-environments-and-infrastructure-as-code.md#environment-template-revision-3). Nobody deploys it by hand:

- A pull request that changes `infra/environment`, `infra/bicepconfig.json`, `contracts` or `iac.yml` runs the job `what-if (prod)` as the identity that only reads. It previews the deployment stack `stack-signallog-prod`, so the result leaves out what has not changed since the last deployment and names what would be detached. The what-if appears as a comment on the pull request and in the summary of the run.
- After the merge, `deploy.yml` runs `what-if (prod)` again, for the commit it deploys, and then the job `deploy (prod)`. The deployment waits until you approve it: open the run, read the what-if in its summary on the same page, and select **Review deployments**, then **Approve and deploy**. If the what-if fails, the run stops before it asks. If an earlier run of `deploy.yml` still waits for an approval, the new run waits for it: approve or reject the earlier run first ([ADR 0016, What-if before the approval](../docs/adr/0016-environments-and-infrastructure-as-code.md#what-if-before-approval-revision-4)). It deploys the template as the deployment stack `stack-signallog-prod`, which detaches, and never deletes, a resource that leaves the template, and lists the resources of the stack in the summary of the run. It deploys no code.

The code of the function apps and the web UI follow in the same run, if they changed ([ADR 0023, One run in order](../docs/adr/0023-deployment-pipelines.md#one-run-in-order-revision-2)). The summary of the job `plan` says what the run deploys and why.

To deploy the infrastructure again without a change, run the workflow by hand; `part=all` deploys everything:

```powershell
gh workflow run deploy.yml --ref main -f part=iac
```

### Code of the function apps

A merge that changes a function app, a project it references, `contracts/schemas`, `Directory.Build.props`, `Directory.Packages.props` or `global.json` runs `functions.yml`, after `iac.yml`, from the GitHub Environment `prod-code`, without an approval ([ADR 0023](../docs/adr/0023-deployment-pipelines.md)). It reads the apps from the output `functionApps` of the stack, builds each project, publishes the package to the app and checks that the app lists the functions of the package. A new resource or app setting goes in the same pull request as the code that needs it. To publish again without a change, run the workflow by hand; to roll back, name an earlier commit of `main` as well. The next push that deploys brings the apps back to `main`:

```powershell
gh workflow run deploy.yml --ref main -f part=functions
gh workflow run deploy.yml --ref main -f part=functions -f ref=<commit>
```

Service Bus Standard has a base charge of about USD 10 a month from the moment the namespace exists; it is the largest line of [ADR 0000](../docs/adr/0000-cost-optimization-strategy.md). Cosmos DB stays free: the account has the free tier and refuses any throughput above 1000 RU/s.

### Web UI

The template creates the Static Web App `stapp-signallog-<env>-<suffix>` on the Free plan, in East US 2, with no link to the repository and no preview environments ([ADR 0016, Web UI host](../docs/adr/0016-environments-and-infrastructure-as-code.md#web-ui-host-revision-6)). The site is public by design: visitors don't sign in ([ADR 0024](../docs/adr/0024-public-demo-and-cost-guard.md)). The output `webApp` of the stack holds the name and the default host name of the app. Until a site is deployed to it, the app shows the default page of Static Web Apps:

```powershell
$app = az stack group show --name stack-signallog-prod --resource-group rg-signallog-prod --query 'outputs.webApp.value' --output json | ConvertFrom-Json
Invoke-WebRequest -Uri "https://$($app.hostName)/" -Method Head
```

A merge that changes `src/SignalLog.Web`, `contracts/schemas` or `contracts/openapi` runs `web.yml`, after the other parts, from the GitHub Environment `prod-web`, without an approval ([ADR 0023, The web UI](../docs/adr/0023-deployment-pipelines.md#web-ui-revision-1)). It reads the app from the output `webApp` of the stack, builds the site with the commit as its version, reads the deployment token of the app, uploads the site and checks that `version.json` of the site names the commit. The token is stored nowhere in GitHub. To upload again without a change, run the workflow by hand; to roll back, add `-f ref=<commit>`. Then read the version that the site serves:

```powershell
gh workflow run deploy.yml --ref main -f part=web
Invoke-RestMethod -Uri "https://$($app.hostName)/version.json"
```

### Reference data

The container `business-calendars` holds the business day calendars of `contracts/reference/business-calendars`, one document per calendar, read by its ID ([ADR 0025](../docs/adr/0025-reference-data-and-market-calendars.md)). After the template, the deploy job of `iac.yml` runs `eng/azure/Import-ReferenceData.ps1`: it upserts every file and deletes the documents that no file holds any more. `prod.bicepparam` names the identity of that job, `id-signallog-github-prod`, in `referenceDataWriterPrincipalIds`; the template gives it Cosmos DB Built-in Data Contributor on the reference containers and on no other container. A change of `contracts/reference` alone runs `iac.yml` too, so it waits for your approval like a change of the resources.

### Data readers

Keys and shared access signatures are off, so you read the data in Data Explorer of Cosmos DB and in Service Bus Explorer with your own account. `prod.bicepparam` lists your object ID in `dataReaderPrincipalIds`, and the template gives you Cosmos DB Built-in Data Reader on the account and Azure Service Bus Data Receiver on the namespace ([ADR 0005, Data readers](../docs/adr/0005-identity-and-access.md#data-readers-revision-3)). Get the object ID of another person with `az ad user show --id <user principal name> --query id --output tsv`.

In Service Bus Explorer, switch the authentication to Microsoft Entra ID in **Settings** and use **Peek Mode**: the role also allows receive and purge, which remove messages.

### Function apps

Each app has its own Flex Consumption plan and a system-assigned identity with only the roles of [ADR 0005, Function apps in Azure](../docs/adr/0005-identity-and-access.md#function-apps-revision-1). Before the first deployment, create the app registration that the ingress accepts tokens for, once, as an owner of the directory:

```powershell
pwsh -File eng/azure/Initialize-IngressApplication.ps1
```

The script prints the client ID that `prod.bicepparam` names in `ingressClientId`.

The adapters read the business day calendars and the state of the live demo with Cosmos DB Built-in Data Reader on the containers `business-calendars` and `demo` only, which their app settings name with the endpoint and the database ([ADR 0025](../docs/adr/0025-reference-data-and-market-calendars.md), [ADR 0024](../docs/adr/0024-public-demo-and-cost-guard.md)).

The instance memory of each app is set in `main.bicep`: 512 MB for all four. The ingestion had 2,048 MB until its working set was measured ([ADR 0026, Cost](../docs/adr/0026-market-activity-model-and-load-targets.md#cost)); if 5 ticks per second need more memory or cores, set it back ([ADR 0016, Query API](../docs/adr/0016-environments-and-infrastructure-as-code.md#query-api-revision-7)).

### Query API

The function app `func-signallog-api-<env>-<suffix>` reads the prices for the web UI with Cosmos DB Built-in Data Reader on the database, on at most two instances of 512 MB. Visitors call it through API Management, under `query/v1`, without a key or a token: the gateway allows CORS only for the Static Web App and the local Vite server, caps the calls in flight and calls the app with its own identity, the only one that the app accepts ([ADR 0024](../docs/adr/0024-public-demo-and-cost-guard.md), [ADR 0016, Query API](../docs/adr/0016-environments-and-infrastructure-as-code.md#query-api-revision-7)). Before the first deployment, create its app registration, once, as an owner of the directory:

```powershell
pwsh -File eng/azure/Initialize-QueryApplication.ps1
```

The script prints the client ID that `prod.bicepparam` names in `queryClientId`. The output `queryUrl` of the stack holds the base URL of the API, and `functionApps` names the app, so `functions.yml` publishes `src/SignalLog.Api` to it. The API has three operations:

| Operation | Answer |
|---|---|
| `GET {queryUrl}/prices/latest` | The newest price of each type of each instrument (`contracts/schemas/query/latest-prices/v1.json`) |
| `GET {queryUrl}/instruments/{instrumentId}/bars?interval=1m&limit=120` | OHLC bars of the last trades of one instrument (`contracts/schemas/query/bars/v1.json`): `interval` is `1m`, `5m` or `15m`, `limit` from 1 to 500. The newest intervals that have ticks, oldest first, so the chart keeps its last bars when the adapters stop. An unknown instrument has no bars. A parameter that breaks `contracts/openapi/query-v1.json` gets HTTP 400 from the gateway, which imports the API from that document, before the app is called |
| `GET {queryUrl}/bars?instrumentIds={instrumentId},{instrumentId}&interval=1m&limit=120&since=2026-12-17T09:15:00.000Z` | The same bars for 1 to 4 instruments in one answer, one series each, in the order of the request (`contracts/schemas/query/bar-series/v1.json`); `limit` counts the bars of each instrument. With `since`, optional, a series has only the bar that contains this time, whole, and newer bars, so a client that polls reads only what is new. `isComplete` is false when older bars may be missing |

A request for bars reads the month partition of the newest price first and older months only while bars are missing, and stops at `Query__MaxTicksPerRequest` ticks (default 10,000). Several instruments of one request share this number equally. With `since`, the older ticks are neither read nor charged, and an instrument without a newer price costs one point read. Each call logs the request units it used (`Read … for … RU`), so the cost of a read shows in Application Insights. In Azure only the reads of bars write this record, not the poll of the latest prices ([Telemetry](#telemetry)).

### Telemetry

The function apps write warnings, errors and exceptions, a sample of their requests, and metrics; a tick writes no record of its own ([ADR 0007, revision 1](../docs/adr/0007-observability.md#telemetry-in-prod-revision-1)). The settings are in `modules/function-app.bicep`. The metrics are in the table `customMetrics`:

| Metric | Tag | Values |
|---|---|---|
| `signallog.adapter.ticks` | none | Ticks published and accepted by the ingress |
| `signallog.adapter.rejected_ticks` | none | Ticks of an adapter that break the contract; anything above 0 is a defect of the adapter |
| `signallog.ingress.ticks` | `outcome` | `Accepted`; `Rejected`, a bad tick in an accepted envelope, which goes to the dead-letter queue; `Invalid` and `UnsupportedMediaType`, which count refused requests |
| `signallog.ingestion.ticks` | `outcome` | `Stored`, `Duplicate` (the same message again), `Resent` (the tick in another message), `Invalid` (dead-lettered), `NotStored` (delivered again) |
| `signallog.ingestion.messages` | `settlement` | `Complete`, `DeadLetter`, `LeaveForRedelivery` |
| `signallog.tick.age_seconds` | `target` | The target that the age met: `warm`, `cold-start`, `over` |

Ticks per minute at each hop:

```kusto
customMetrics
| where name endswith ".ticks" and name startswith "signallog."
| summarize ticks = sum(valueSum) by bin(timestamp, 1m), name, outcome = tostring(customDimensions.outcome)
```

Share of ticks per target ([NFR-PERF-02](../docs/requirements/nfr.md#nfr-perf-02)):

```kusto
customMetrics
| where name == "signallog.tick.age_seconds"
| extend target = tostring(customDimensions.target)
| summarize ticks = sum(valueCount), inWarm = sumif(valueCount, target == "warm"), inColdStart = sumif(valueCount, target != "over")
| extend percentInWarm = round(100.0 * inWarm / ticks, 1), percentInColdStart = round(100.0 * inColdStart / ticks, 1)
```

The targets and the buckets are app settings of the ingestion:

| App setting | Value in `prod` | Meaning |
|---|---|---|
| `TickAge__WarmTarget` | `00:00:02` | The longest age with the tag `warm` |
| `TickAge__ColdStartTarget` | `00:00:10` | The longest age with the tag `cold-start`; an older tick gets `over` |
| `TickAge__BucketBounds` | `0.05, 0.1, 0.25, 0.5, 1, 5, 30, 60` | Upper bounds of the buckets in seconds, shown in the Aspire dashboard. Both targets are added to them. Application Insights does not keep buckets |

You may change them in the portal without a deployment. Each change restarts the app, and the next deployment of the infrastructure restores the values of `main.bicep`. The app does not start with a wrong value, and the ticks wait in the subscription. The tag of a tick stored before the change follows the old targets, so do not compare the shares across a change.

Size of the telemetry per day in MB, against the limit of 100 MB (`logDailyCapGb` in `prod.bicepparam`):

```kusto
union requests, traces, exceptions, customMetrics, performanceCounters, dependencies
| summarize megabytes = round(sum(_BilledSize) / 1000000.0, 1) by bin(timestamp, 1d), itemType
```

The path of one tick, from the trace ID in its `traceparent` (the 32 characters after `00-`). The ingestion takes several messages in one run, so its request is in another trace and names the traces of its messages in `_MS.links` ([ADR 0007](../docs/adr/0007-observability.md#one-trace-for-an-envelope-2026-12-27)):

```kusto
let trace = "6545cb8acde1440db8b32345f24b30d1";
let runs = requests
    | where operation_Id == trace or tostring(customDimensions["_MS.links"]) has trace
    | distinct operation_Id;
union requests, traces, exceptions
| where operation_Id in (runs)
| project timestamp, cloud_RoleName, itemType, name, message, success
| order by timestamp asc
```

To see every log record of one function for a while, add two app settings to its app in the portal, for example for `PersistTick`: `Logging__LogLevel__SignalLog.Ingestion` and `AzureFunctionsJobHost__logging__logLevel__Function.PersistTick.User`, both `Information`. Each change restarts the app. The next deployment of the infrastructure removes them.

### Alerts

Three alert rules watch Service Bus and send mail to the owners of the subscription: a message in a dead-letter queue, more than 5 MB in the topic `price-ticks`, and more than 10 messages that wait for 5 minutes ([ADR 0009, Alerts](../docs/adr/0009-event-driven-ingestion.md#alerts)). They cost nothing. The mail goes to the address in the Entra profile of each owner, so check that yours is filled in. The two thresholds are in `main.bicep`.

After a dead-letter alert, look at the ticks and keep a copy, signed in with the Azure CLI:

```powershell
pwsh -File eng/messages/Get-TickMessage.ps1 -SnapshotPath dead-letter.json
./eng/messages/Get-TickMessage.ps1 -Path dead-letter.json | Out-GridView
```

The script changes nothing in Service Bus. `Get-Help ./eng/messages/Get-TickMessage.ps1 -Full` has more examples.

### Live demo

"Start live demo" on the web UI runs the replay adapter for everyone with the link, within a quota ([ADR 0024, revision 1](../docs/adr/0024-public-demo-and-cost-guard.md)). The function app of the API keeps the lease in the container `demo` (one document, Cosmos DB Built-in Data Contributor on that container only) and schedules the next slot of 10 seconds on the Service Bus queue `replay-demo`. The function `ReplayDemo` of the adapters runs once per message for the whole slot, sends each tick at the time of its event and, while the lease lasts, schedules the next slot; the message ID names the slot, so duplicate detection keeps one message per slot. The adapters read the container `demo` and receive and send on the queue, nothing more. Visitors call the API through API Management, under `demo/v1`, as they call the Query API under `query/v1`; the output `demoUrl` of the stack holds its base URL, which `web.yml` builds into the site.

| Operation | What it does |
|---|---|
| `GET {demoUrl}/status` | Whether the demo runs, until when, the seconds of the quota left today and the idle time of the web UI (`contracts/schemas/demo/status/v1.json`) |
| `POST {demoUrl}/start` | Starts the demo, or joins the one that runs. HTTP 403 with the same body when the quota is spent or the demo is turned off |
| `POST {demoUrl}/heartbeat` | Keeps the running demo running for 3 more minutes. HTTP 409 when no demo runs |

The numbers are app settings of the API, which you may change without a deployment; each change restarts the app: `Demo__LinkMinutesPerDay` (60, the whole global cap), `Demo__GlobalMinutesPerDay` (60) and `Demo__IdleMinutes` (5, the minutes without activity after which the web UI stops its heartbeats; the status tells the web UI) in `main.bicep`, and `Demo__HeartbeatWindow` (00:03:00) and `Demo__LeaseLength` (01:00:00) by default in the code. The ticks are settings of the adapters in `main.bicep`: `Demo__TicksPerSecond` (5 for all instruments together, at most 80), `Demo__EnvelopeInterval` (00:00:00.250, how long the first tick of an envelope waits for others), `Demo__EnvelopeMaxTicks` (100, from the parameter `envelopeMaxTicks`, which the gateway checks too), `Demo__MaxInFlight` (4 envelopes that wait for their answer at once) and `Demo__MaxLateness` (00:00:02, after which a late tick is left out). `Demo__SlotLength` (00:00:10) is on the API and the adapters: change it on both. [ADR 0024](../docs/adr/0024-public-demo-and-cost-guard.md#demo-numbers) and [ADR 0026](../docs/adr/0026-market-activity-model-and-load-targets.md#packing-as-built) say why each number has its value. How often the page reads the prices is in `src/SignalLog.Web/.env`, and a change needs a deployment of the site. To turn the demo off at once, and on again:

```powershell
pwsh -File eng/azure/Set-LiveDemo.ps1 -State Off
pwsh -File eng/azure/Set-LiveDemo.ps1 -State On
```

The script sets `Demo__Enabled` on the API and the adapters. The next deployment turns the demo on again.

### Ingestion gateway

API Management on the Consumption tier is the only way in: it checks the token of the producer and its app role `Prices.Publish`, then the tick against the schema, or the shape of an envelope of ticks, and calls the ingress with its own identity, the only one that the ingress accepts ([ADR 0010, The gateway in Azure](../docs/adr/0010-api-management-ingestion-gateway.md#gateway-in-azure-revision-2)). As an owner of the directory, create the app registration *SignalLog Ingestion API*, which gives you the role too:

```powershell
pwsh -File eng/azure/Initialize-IngestionApi.ps1
```

The script prints the client ID that `prod.bicepparam` names in `ingestionApiClientId`. After the deployment, run it again: it then gives the role to the identity of the adapter function app, which exists only from then on.

To check the whole path, send two test ticks through the gateway with your own token, one in an envelope and one alone. The script reads both back through the Query API, which shows that they are stored in Cosmos DB. It also checks that the ingress refuses a direct call, that the gateway refuses a call without a token and a tick that doesn't match the schema, that it takes an envelope with one tick, and that Application Insights has the request of the ingress in the trace of the tick and the request of the ingestion with a link to it. Run it while the live demo is off: its prices could be newer than the test tick, and the sampling could leave out a request:

```powershell
pwsh -File eng/azure/Send-TestTick.ps1
```

The timer of the replay adapter is deployed disabled; the live demo runs the replay through its own function (see [Live demo](#live-demo)). Turn the timer on for a few minutes, here five; the next deployment turns it off as well:

```powershell
pwsh -File eng/azure/Set-ReplayAdapter.ps1 -State On -Minutes 5
```

To send requests to the gateway by hand, open `eng/azure/gateway.http` in Visual Studio or in Visual Studio Code with the REST Client extension. Write your token, the URL and a new event to `eng/azure/.env` first, which Git ignores; the token comes from `az account get-access-token`, as in `Send-TestTick.ps1`. Run the script again when the token expires, after about an hour, and before each new event:

```powershell
pwsh -File eng/azure/Update-GatewayToken.ps1
```
