# 0016 — Environments and infrastructure as code

| Field | Value |
|---|---|
| Status | Accepted 2026-12-23 (revision 9, 2026-12-27) |
| Date | 2026-10-18 |
| Deciders | Solution Architect, Key Developer *(one person, see README)* |
| Related | [0000](0000-cost-optimization-strategy.md), [0004](0004-ci-cd-platform.md), [0005](0005-identity-and-access.md), [0008](0008-data-storage.md), [0015](0015-ui-and-real-time-push.md), [0022](0022-web-ui-framework.md), [0023](0023-deployment-pipelines.md), [0024](0024-public-demo-and-cost-guard.md) |
| Traces to | NFR-DEL-01 (repeatable environments), NFR-SEC-02 |

**Revision 1** (2026-12-04): the decision is unchanged. The first Azure story deploys `prod` alone and adds `dev` later, and records how the subscription itself is prepared: the resource groups, their tags and the budget of [0000](0000-cost-optimization-strategy.md) ([Subscription baseline](#subscription-baseline-revision-1)).

**Revision 2** (2026-12-08): the decision is unchanged. The subscription baseline also deploys the identity that GitHub Actions signs in with for each environment, in a resource group of its own, `rg-signallog-cicd`, and the GitHub Environment that the identity trusts admits only `main` ([GitHub Actions identity](#github-actions-identity-revision-2)).

**Revision 3** (2026-12-08): the decision is unchanged. The platform resources of an environment are one template that GitHub Actions deploys as a deployment stack after the owner approves the run; a pull request gets its what-if from a second identity that only reads ([Environment template and pipeline](#environment-template-revision-3)).

**Revision 4** (2026-12-10): the decision is unchanged. A run on `main` also computes the what-if of the commit it deploys and asks for the approval only after it, so the owner approves with the preview on the same page ([What-if before the approval](#what-if-before-approval-revision-4)).

**Revision 5** (2026-12-15): the decision is unchanged. `iac.yml` deploys the resources and their app settings only; the code of the function apps reaches an environment with its own workflow and identity, as [0023](0023-deployment-pipelines.md) decides. The subscription baseline deploys that identity, `id-signallog-github-<env>-code`, beside the other two ([Code of the function apps](#code-of-the-function-apps-revision-5)).

**Revision 6** (2026-12-16): the decision is unchanged. The environment template also holds the Static Web App of the web UI: on the Free plan, in East US 2, with no link to a repository and no preview environments. It stays public until the web UI gets its sign-in ([Web UI host](#web-ui-host-revision-6)); since [0024](0024-public-demo-and-cost-guard.md) it stays public by design.

**Revision 7** (2026-12-16): the decision is unchanged. The environment template also holds the function app of the Query API and its public route through API Management, and it sets the instance memory of each function app, as [0024](0024-public-demo-and-cost-guard.md) decides ([Query API](#query-api-revision-7)).

**Revision 8** (2026-12-23, AB#105): the owner accepted this ADR; the decision itself is unchanged. On `main`, `iac.yml` no longer starts by itself: `deploy.yml` deploys the infrastructure, then the code of the function apps, then the web UI, as [0023](0023-deployment-pipelines.md#one-run-in-order-revision-2) decides. The section [One run in order](#one-run-in-order-revision-8) says what this changes in the earlier revisions, whose text stays as it was written.

**Revision 9** (2026-12-27, AB#112): the decision is unchanged. The environment template also holds the alerts on Service Bus and the group of people who get them, and the subscription `live-push` leaves it ([0009](0009-event-driven-ingestion.md#alerts)). The stack keeps `detachAll`, so the owner deletes `live-push` in Azure by hand. *Confirmation* named an exercise on `dev`, which does not exist; it now says what is checked on `prod` until then, and lists the manual steps of a rebuild as debt.

## Context and Problem Statement

Every Azure resource, role assignment and alert must be reproducible from the repository, and changes must be reviewable before they are applied. How many environments exist, and which tool defines them?

## Decision Drivers

- D1 — Everything in code, including RBAC, budgets and alerts.
- D2 — Preview of changes in pull requests.
- D3 — Azure-only platform; no multi-cloud requirement.
- D4 — Minimal cost for a second environment.

## Considered Options

1. Bicep with Azure Verified Modules where they fit; deployment stacks per environment
2. Terraform (azurerm / azapi)
3. Portal configuration with exported templates

## Decision Outcome

**Chosen option:** Option 1, Bicep.

### Environments

| Environment | Scope | Purpose | Data source |
|---|---|---|---|
| `local` | developer machine | inner loop | Cosmos DB emulator, Azurite, Service Bus emulator or a dev namespace |
| `dev` | resource group `rg-signallog-dev` | integration, PR previews of IaC | Replay adapter |
| `prod` | resource group `rg-signallog-prod` | public demo | Replay + permitted live adapters ([0011](0011-market-data-sourcing-and-licensing.md)) |

- One subscription, two resource groups. The single free-tier Cosmos DB account is shared: databases `signallog-dev` and `signallog-prod` under database-level throughput, or `dev` uses the emulator only ([0008](0008-data-storage.md)).
- `dev` resources that carry a fixed charge (Service Bus Standard) are shared with `prod` through separate topics, or `dev` is deployed on demand and torn down; the choice is recorded in [0000](0000-cost-optimization-strategy.md).
- Region: **Sweden Central** for every environment resource (checks in [0006](0006-compute-hosting.md) and [0010](0010-api-management-ingestion-gateway.md)). Exception: Static Web Apps offers few regions, and Sweden Central is not among them; the region of an app only places its managed functions, while static assets are distributed globally, so the Static Web App is in East US 2 ([Web UI host](#web-ui-host-revision-6), [0015](0015-ui-and-real-time-push.md)).
- The resource group `rg-signallog-cicd` holds the identities of GitHub Actions and nothing else; it belongs to no environment ([GitHub Actions identity](#github-actions-identity-revision-2)).
- The resource group `VisualStudioOnline-<id>` in the subscription belongs to the Azure DevOps organization's billing link ([0003](0003-application-lifecycle-management.md)); it is not managed by SignalLog's IaC and must not be deleted.
- Naming: `<type>-signallog-<env>[-<qualifier>]` following the Cloud Adoption Framework abbreviations.
- **Order (revision 1).** `prod` is deployed first and alone, so that one Service Bus Standard namespace stays within the budget of [0000](0000-cost-optimization-strategy.md). `dev` follows on the same templates: one more entry in the list of environments and one more parameters file.

<a id="subscription-baseline-revision-1"></a>

### Subscription baseline (revision 1)

What exists before any environment is deployed is defined in `infra/subscription` and deployed by the subscription owner with `eng/azure/Deploy-AzureSubscription.ps1`. The pipelines never deploy at subscription scope: their identity is limited to the resource group of its environment ([0005](0005-identity-and-access.md)).

- **Deployment stack.** The template is deployed as the stack `stack-signallog-subscription` at subscription scope, which may create resource groups[^ms-deployment-stacks]. `detachAll`: a resource that leaves the template stays in Azure and is only no longer managed, so removing an environment from the list never deletes its resource group. No deny settings: the owner keeps full control.
- **Resource groups.** One per environment of `main.bicepparam`, named `rg-signallog-<env>`, in Sweden Central, with three functional tags of the Cloud Adoption Framework[^ms-caf-resource-tagging]: `app = signallog`, `env = <env>` and `repo` with the repository URL. Resources inside take the tags of their resource group in later stories.
- **Budget.** `budget-signallog-monthly` on the subscription: USD 20 per month, alerts at 50, 80 and 100 % of actual cost and at 100 % of forecast cost ([0000](0000-cost-optimization-strategy.md)). The owner created this budget by hand before the template existed; the template keeps its name and the names and operator (`GreaterThan`) of its four alerts, so the stack takes it over unchanged instead of adding a second budget. At subscription scope each alert needs at least one email address or action group, and the start date is the first day of a month; a past start date must lie within the time grain[^ms-budgets-template]. So a new budget starts in the current month, and the script reads the first day of an existing budget and passes it back unchanged (`SIGNALLOG_BUDGET_START`): running the script again in a later month never moves the start. The address is not kept in the repository: the script passes the signed-in owner's address (or `-BudgetEmail`) in the environment variable `SIGNALLOG_BUDGET_EMAIL`, which `main.bicepparam` reads when it is compiled[^ms-bicep-parameters-file-functions].
- **Resource providers** are not registered ahead. Microsoft advises registering a provider only when it is used, and a deployment registers the providers of the types in its template; only a provider of a supporting resource that is not in the template must be registered by hand[^ms-resource-providers].
- **Checks.** CI compiles every Bicep file and parameters file and fails on the linter rules that `infra/bicepconfig.json` raises to errors; `-WhatIf` shows the changes of a deployment before it is made.

<a id="github-actions-identity-revision-2"></a>

### GitHub Actions identity (revision 2)

GitHub Actions signs in to Azure as one user-assigned managed identity per environment, with OpenID Connect and no secret ([0004](0004-ci-cd-platform.md), [0005](0005-identity-and-access.md)). The subscription baseline deploys it, so the owner creates the identity and its rights, and a workflow cannot change either.

- **Identity.** `id-signallog-github-<env>` with one federated credential, `github-environment-<env>`: issuer `https://token.actions.githubusercontent.com`, audience `api://AzureADTokenExchange`, and the subject of the jobs of the GitHub Environment `<env>`[^ms-uami-github-trust]. Microsoft Entra ID issues a token only when the subject of the job matches exactly; wildcards are not supported, and a wrong subject is accepted when the credential is created and fails only at sign-in[^ms-federated-credential-considerations].
- **Immutable subject.** GitHub gives repositories created after 15 July 2026, SignalLog among them, a subject that keeps the owner and repository names and adds their numeric IDs: `repo:AlexeyGane@30959257/signallog@1428019590:environment:prod`[^gh-actions-oidc-reference]. GitHub never reuses these IDs, so a repository deleted and created again under the same name does not match the credential[^ms-github-immutable-subjects]. `main.bicepparam` holds the names and the IDs.
- **Branch.** The credential names the GitHub Environment, not a branch. The environment `prod` admits only `main` through a deployment branch policy, managed with the other repository settings in `eng/github/repository.settings.psd1`; a job of another branch cannot enter the environment, so it gets no token with its subject.
- **Rights.** Contributor on `rg-signallog-<env>` and nothing else, as [0005](0005-identity-and-access.md) decides. Contributor may write any resource in its scope, including the federated credentials of an identity in that scope; a workflow could then add a credential for another repository. So the identities live in `rg-signallog-cicd`, where no workflow has rights. The role assignment is made in a module, because the name of a role assignment must be known when the deployment starts and the object ID of a new identity is not, and it sets the principal type, as Microsoft advises for managed identities[^ms-bicep-rbac].
- **Identifiers in GitHub.** After the deployment, the script writes `AZURE_CLIENT_ID`, `AZURE_TENANT_ID` and `AZURE_SUBSCRIPTION_ID` to the GitHub Environment as secrets, as the Learn page of the Azure Login action does; the page also gives the job the permission `id-token: write`, which lets it request the OIDC token[^ms-azure-login-oidc]. The values are identifiers, not credentials: no one can sign in with them without a token whose subject the credential accepts. But the repository is public, and so are the logs of its workflows; GitHub masks secrets in the logs, so the tenant, the subscription and the identity are not published for anyone who looks for a target. The cost is that a sign-in error shows `***` in place of the client ID; the deployment script prints the subject to compare with.
- **Check.** The workflow `iac.yml` (manual run) signs in with `azure/login` and that permission, shows the account and fails unless the identity sees exactly the resource group of its environment. The what-if and deployment of an environment are added by the story that deploys its platform resources, together with the right to assign the data roles of [0005](0005-identity-and-access.md), which Contributor does not include.

<a id="environment-template-revision-3"></a>

### Environment template and pipeline (revision 3)

The platform resources of an environment are one template, `infra/environment/main.bicep`, with one parameters file per environment (`prod.bicepparam`). Since 2026-12-09 it also holds the function apps with their identities and roles ([0005](0005-identity-and-access.md) revision 1); from 2026-12-09 to revision 5 the deployment job published their code after the stack.

- **Resources.** Log Analytics with a daily cap and a workspace-based Application Insights component ([0007](0007-observability.md)); a storage account for the function apps ([0006](0006-compute-hosting.md)); a Service Bus Standard namespace with the topic `price-ticks` and the subscriptions `persist` and `live-push` ([0009](0009-event-driven-ingestion.md)); a Cosmos DB for NoSQL account on the free tier with the database `signallog` and the containers `price-ticks` and `latest-prices`, as the local emulator has them ([0008](0008-data-storage.md)). Names follow `<type>-signallog-<env>`; names that must be unique in all of Azure end with six characters derived from the resource group.
- **Sign-in.** Shared keys are off on the storage account, Service Bus and Cosmos DB, so only Microsoft Entra ID can sign in ([0005](0005-identity-and-access.md)).
- **Cost guardrails.** The Cosmos DB account is created with the free tier, which a subscription can have on one account only and only when the account is created, and with a total throughput limit of 1000 RU/s, so any request for more throughput fails[^ms-cosmos-manage-account][^ms-cosmos-throughput-limit]. The workspace stops ingestion for the day at 0.1 GB. The effective cap of a workspace-based Application Insights component is the lower of its own cap and the workspace cap[^ms-monitor-daily-cap], and the cap of the component cannot be set from a template[^ms-appinsights-resource], so the workspace cap is the one in IaC.
- **Resource providers.** A deployment registers the providers of its template only for a deployer that may register them, which Contributor and Owner may do on the subscription (see [revision 1](#subscription-baseline-revision-1)); GitHub Actions has its roles on a resource group, and registration is an action on the subscription. So the subscription owner registers the five providers that the template uses when deploying the subscription baseline, and no others, so only what is used is registered, as Microsoft advises.
- **Deployment.** The workflow `iac.yml` deploys the template on `main` as the deployment stack `stack-signallog-<env>` with `detachAll` and no deny settings, like the subscription baseline. The job runs in the GitHub Environment `prod`, which waits for the owner to approve it; the owner is the only reviewer, so self-review is allowed. GitHub offers required reviewers on the free plan for public repositories, and a job does not get the secrets of the environment before it is approved[^gh-actions-environments].
- **Preview.** A pull request that changes the template gets the what-if of the stack `stack-signallog-prod` as a comment. The job runs in the GitHub Environment `prod-plan`, which admits any branch, as a second identity, `id-signallog-github-prod-plan`. Its only role on `rg-signallog-prod` is the custom role `SignalLog stack what-if reader`: read every resource, run the what-if of a deployment, and create and read the what-if results of deployment stacks. It can't deploy, and it can't delete the results; Azure does that itself. A pull request can therefore read `prod` but never change it; Microsoft describes the same split into a read-only identity for the plan and a read-write identity for the environment with approvers[^ms-iac-github-actions]. Reader alone isn't enough: a what-if of a stack is not an operation but a resource of type `Microsoft.Resources/deploymentStacksWhatIfResults`, so it needs `deploymentStacksWhatIfResults/write`[^ms-stack-what-if]. The article names only that action and says that Reader with `ProviderNoRbac` is enough; it isn't. On 2026-12-09 the first pull request (#73) failed with AuthorizationFailed on `Microsoft.Resources/deployments/whatIf/action`: the stack what-if runs the what-if of a deployment named after the result. That action is the one the what-if of a deployment needs; it predicts changes and deploys nothing, so the role grants it, and not `deployments/write`. With the validation level `ProviderNoRbac`, what-if checks read rights on the resources of the template instead of write rights[^ms-deploy-what-if]. The what-if of a stack is chosen over the what-if of a deployment for three reasons[^ms-stack-what-if]: it names the resources the stack would detach; it leaves out properties that haven't changed since the stack was last deployed, for stacks deployed on or after 2026-08-13; and it works before the stack exists, when it reports the stack as new. The result is kept for one hour (`PT1H`) and Azure then deletes it. A scope holds at most 800 what-if results, apart from the limits on deployments and stacks[^ms-stack-what-if]; with one result per run, kept for an hour, `rg-signallog-prod` stays far below that. The sources disagree on the retention interval: the Learn article on stack what-if allows `PT1H` to `PT3H`[^ms-stack-what-if], while the Azure CLI reference says from 1 to 30 days and uses `P5D` in its examples[^ms-cli-stack-whatif-group]. The decision follows the article, and Azure confirmed it: on 2026-12-09 the what-if of the subscription stack ran with `PT1H`. What-if can't show role assignments: their names come from `guid()` over the principal ID of an identity, which Azure knows only during the deployment. It reports them as Unsupported, warns that the result is not deterministic, and lists the assignments that the stack already manages as possibly detached. The deployment computes the same names, so nothing is detached; and with `detachAll` a detached assignment would stay in Azure. After a deployment, the list of resources of the stack shows the assignments. The script `Deploy-AzureSubscription.ps1 -WhatIf` uses the what-if of the subscription stack in the same way.

<a id="what-if-before-approval-revision-4"></a>

### What-if before the approval (revision 4)

Until revision 4 the job `what-if (prod)` ran only on a pull request, so the run on `main` that waited for the approval showed it as skipped (run 48540871077, 2026-12-10). The owner approved without a preview of what the run would deploy. The what-if of the pull request doesn't replace it: it previews the head of the branch against Azure at that moment, another merge can change `main` before the deployment, and a pull request that changes only the code of the function apps gets no what-if at all.

- **Every run.** The job `what-if (prod)` runs on a pull request, on a push to `main` and on a manual run, always in the GitHub Environment `prod-plan` as the identity that only reads ([revision 3](#environment-template-revision-3)). `prod-plan` admits any branch, so `main` needs no new identity and no new role.
- **Summary.** The job writes the what-if to its summary on every run, with the commit it previews; a pull request still gets it as a comment as well. When a job finishes, GitHub shows its summary on the summary page of the run[^gh-actions-workflow-commands].
- **Order.** The job `deploy (prod)` needs `what-if (prod)`. A job that references an environment proceeds only after its protection rules pass[^gh-actions-environments], and it starts only after the jobs it needs, so the request to approve appears on the page of the run after the what-if, next to its summary. A failed what-if fails the run before the request.
- **Concurrency.** On `main` the what-if joins the concurrency group `iac-prod` of the deployment, so it doesn't run while a deployment of an earlier run is still running, and it previews what that deployment left in Azure. A deployment that waits for its approval holds the group too: on 2026-12-11 the what-if of run 48631695807 stayed pending until the owner cancelled run 48575884588, whose deployment had waited for an approval since the day before. This is intended, since the newer what-if can't know whether the older run will deploy; approve or reject the older run first. The publish script of the change workflow names the run that holds the group, with its link. A group has at most one running job, and a newly queued job replaces the pending one[^gh-actions-concurrency]: of two runs that wait, only the newer deploys, and it deploys the newer commit. On a pull request a new push still cancels the older what-if.

<a id="code-of-the-function-apps-revision-5"></a>

### Code of the function apps (revision 5)

- **Resources only.** `iac.yml` runs for the template, `infra/bicepconfig.json`, `contracts/schemas/**` (the schema that API Management validates against) and itself. It no longer builds or publishes code, so a change of code alone needs no approval.
- **Third identity.** The subscription baseline deploys `id-signallog-github-<env>-code` in `rg-signallog-cicd`, trusted by the GitHub Environment `<env>-code`, with the custom role `SignalLog function code publisher` on `rg-signallog-<env>`; [0023](0023-deployment-pipelines.md) gives its actions and why. `Deploy-AzureSubscription.ps1` checks the GitHub Environment `<env>-code` and writes its secrets, as it does for `<env>` and `<env>-plan`.
- **The stack names the apps.** The output `functionApps` of the stack still lists each app and its project; `functions.yml` reads it with the role, so the names live in one place.

<a id="web-ui-host-revision-6"></a>

### Web UI host (revision 6)

[0015](0015-ui-and-real-time-push.md) hosts the web UI on Azure Static Web Apps Free, and [0023](0023-deployment-pipelines.md) deploys the site with its own workflow, `web.yml`. The app itself is a resource of the environment, so `iac.yml` deploys it with the others, after the approval.

- **Resource.** `stapp-signallog-<env>-<suffix>` in `rg-signallog-<env>`, in the module `static-web-app.bicep`, with the tags of the environment. The stack outputs its name and default host name as `webApp`, so `web.yml` finds the app in one place, as `functions.yml` finds the function apps in `functionApps`.
- **Plan.** Free. An app gets 3 preview environments, 250 MB of storage per environment and 2 custom domains; a subscription gets 10 apps and 100 GB of bandwidth a month, with no overage on Free[^ms-swa-quotas]. The built site is far below these limits, and the cost line of [0000](0000-cost-optimization-strategy.md) stays at 0. Free has no SLA; the plan can be raised to Standard at any time[^ms-swa-faq].
- **Region.** Static Web Apps is a global service: the static assets are distributed globally, and the region of the app only places its managed functions[^ms-swa-faq]. SignalLog uses no managed functions, so the region doesn't change what readers of the site get. The template takes it as the parameter `webLocation`, East US 2. The closest region that Static Web Apps offers, West Europe, was the first choice; on 2026-12-16 the what-if of the first pull request (#96) failed with `RequestDisallowedByAzure`: "The selected region is currently not accepting new customers". Access to a restricted region takes a support request[^ms-region-access], which a free site doesn't justify. East US 2 is another region that Static Web Apps offers; its distance matters only to managed functions, which SignalLog doesn't use. If it refuses the app too, the what-if of the pull request says so before anything is deployed.
- **No link to a repository.** The template sets no `repositoryUrl` and no `repositoryToken`, a user's GitHub token that Azure uses to write the workflow and its secrets to the repository[^ms-swa-template]. `web.yml` deploys the built files with the deployment token of the app, which it reads when it runs ([0023](0023-deployment-pipelines.md)). The template never outputs the token: `bicepconfig.json` raises the linter rule `outputs-should-not-contain-secrets` to an error.
- **No preview environments.** `stagingEnvironmentPolicy` is `Disabled`[^ms-swa-template]. A pull request would otherwise get its own copy of the site at a temporary URL, which anyone can open[^ms-swa-preview-environments][^ms-swa-review-pull-requests]. To deploy it, a job of the pull request would need the deployment token, which deploys to production as well, from a GitHub Environment that admits every branch. The job `web` of `ci.yml` already builds, checks and tests every pull request, and the site runs locally with Vite. Previews later take this one property and that environment.
- **Public.** The page shows only the samples of the contract until the web UI reads data from the Query API, so the site is public. [0024](0024-public-demo-and-cost-guard.md) keeps it public by design: visitors are anonymous, and only the Admin signs in, with MSAL against Microsoft Entra ID rather than the built-in sign-in of the site. On Free, custom roles of the built-in sign-in are assigned by invitation, up to 25[^ms-swa-quotas].
- **Rights.** Contributor on the resource group creates the app, and the role of the what-if identity reads it with `*/read` ([revision 3](#environment-template-revision-3)). The provider `Microsoft.Web` is already registered for the function apps, so the list of providers doesn't change.

<a id="query-api-revision-7"></a>

### Query API (revision 7)

[0024](0024-public-demo-and-cost-guard.md) shows the prices to everyone, without a sign-in. The resources come first, in their own pull request; the code of the API follows in another, as the deployment order of the change workflow asks.

- **Function app.** `func-signallog-api-<env>-<suffix>` in the module `function-app.bicep`, like the others: its own Flex Consumption plan, a system-assigned identity, at most two instances. Its identity has Cosmos DB Built-in Data Reader on the database, a data-plane role of the account like the contributor role of the ingestion[^ms-cosmos-data-plane-roles]: it reads and can't write. The module takes the role as a parameter, `contributor` or `reader`.
- **Instance memory.** The module takes the memory of an instance as a parameter, one of the sizes that Flex Consumption offers, 512, 2,048 or 4,096 MB; the size of an app can change at any time[^ms-flex-consumption-plan]. The ingress, the adapters and the Query API run on 512 MB; the ingestion kept 2,048 MB until its working set was measured, and runs on 512 MB since 2026-12-26 ([0026](0026-market-activity-model-and-load-targets.md#cost)). Before revision 7 the module set 2,048 MB for every app.
- **Only through the gateway.** App Service authentication on the app accepts only tokens for the app registration *SignalLog Query* from the identity of API Management, as at the ingress ([0005](0005-identity-and-access.md)); `Initialize-QueryApplication.ps1` creates the registration, and `prod.bicepparam` names its client ID. The gateway gets the token with its managed identity[^ms-apim-authentication-managed-identity].
- **Public route.** The API `query-v1` of API Management, under the path `query/v1` because `v1` belongs to the ticks, has two `GET` operations, `prices/latest` and `instruments/{instrumentId}/bars`, with no subscription key and no token. Its policy allows CORS only for the origin of the Static Web App and the local Vite server[^ms-apim-cors-policy] and wraps the call of the backend in `limit-concurrency`, which answers HTTP 429 when the calls in flight exceed the limit and is available on the Consumption tier[^ms-apim-limit-concurrency]; limits per caller live in the functions ([0024](0024-public-demo-and-cost-guard.md)). The stack outputs the base URL as `queryUrl`.
- **No code yet.** The output `functionApps` gets the project of the API in the pull request that adds its code, so `functions.yml` doesn't publish an empty project.

<a id="one-run-in-order-revision-8"></a>

### One run in order (revision 8)

`deploy.yml` is the only workflow that deploys to `prod`. It starts on a push to `main` or by hand, plans which parts to deploy, and calls `iac.yml`, `functions.yml` and `web.yml` in this order; [0023](0023-deployment-pipelines.md#one-run-in-order-revision-2) has the reasons and the details. The template, the identities, the GitHub Environments, the what-if of a pull request and the approval stay as the earlier revisions describe them. These statements of the earlier revisions no longer hold:

| Where | What it says | Since revision 8 |
|---|---|---|
| [Revision 2](#github-actions-identity-revision-2), *Check* | A manual run of `iac.yml` checks the sign-in | `iac.yml` can't be started by hand. A manual run of `deploy.yml` with `part=iac` checks the sign-in, and deploys the template after the approval |
| [Revision 3](#environment-template-revision-3), *Deployment* | `iac.yml` deploys the template on `main` | It still does, but only when `deploy.yml` calls it, and it deploys the commit that `deploy.yml` names. In a rollback this is an earlier commit of `main` |
| [Revision 4](#what-if-before-approval-revision-4), *Every run* and *Order* | The what-if runs on a pull request, on a push to `main` and on a manual run; a failed what-if stops the run before the request to approve | On `main` the what-if runs only when the plan of `deploy.yml` includes the infrastructure. A failed what-if or a rejected approval also stops the function apps and the web UI of the same run |
| [Revision 4](#what-if-before-approval-revision-4), *Concurrency* | A deployment that waits for its approval holds the group `iac-prod`, so only the what-if of a newer run waits; the publish script names the run that holds the group | The whole run holds the group `deploy-prod`, so a newer run doesn't start at all, not even for code alone. `iac-prod` stays inside `iac.yml`. The publish script is no longer used ([0027](0027-agent-branches-and-local-folders.md)); the page of `deploy.yml` on GitHub shows the run that waits |
| [Revision 5](#code-of-the-function-apps-revision-5), *Resources only* | `iac.yml` runs for the template, `infra/bicepconfig.json`, `contracts/schemas/**` and itself; a change of code alone needs no approval | `contracts/openapi/**` and `contracts/reference/**` belong to the infrastructure too. A change of code alone needs no approval unless the last deployment of the infrastructure failed or was rejected: the plan then includes the infrastructure again |
| [Revision 7](#query-api-revision-7), introduction | The resources come first, in their own pull request | Resources and the code that needs them go in one pull request, and `deploy.yml` keeps the order |

### Pipeline integration

- PR: the what-if of the stack posted as a PR comment ([0004](0004-ci-cd-platform.md), [revision 3](#environment-template-revision-3)).
- `main`: deploy `dev`; `prod` deploys after manual approval on the GitHub Environment. Until `dev` exists, `main` deploys `prod` after the approval ([revision 3](#environment-template-revision-3)), and the approval follows the what-if of the same commit ([revision 4](#what-if-before-approval-revision-4)).

### Consequences

- Good, because it is first-party, supports new resource types and API versions as soon as they are published, and keeps no state file ([Bicep overview](https://learn.microsoft.com/azure/azure-resource-manager/bicep/overview), [Terraform and Bicep compared](https://learn.microsoft.com/azure/developer/terraform/comparing-terraform-and-bicep)).
- Good, because what-if in PRs makes infrastructure changes reviewable like code.
- Bad, because the skills are less portable than Terraform; acceptable given D3.

### Confirmation

- **Until `dev` exists (revision 9):** `deploy.yml` deploys `prod` from `main` without a manual step apart from the approval, and a what-if after the deployment shows no change.
- **When `dev` exists:** deleting and recreating it from `main` succeeds with no manual steps (quarterly exercise).

**Debt: a rebuild from nothing still has manual steps.** The owner has to run them once, before or after the first deployment:

| Step | Why the pipeline cannot do it |
|---|---|
| `eng/azure/Deploy-AzureSubscription.ps1`: the resource groups, the budget, the identities of GitHub Actions and the resource providers | The identities of the pipeline are limited to a resource group |
| `eng/azure/Initialize-IngressApplication.ps1`, `Initialize-IngestionApi.ps1` and `Initialize-QueryApplication.ps1`: the app registrations and their roles; then their client IDs in `prod.bicepparam` | A deployment stack cannot create app registrations ([0005](0005-identity-and-access.md)) |
| Deleting a resource that left the template | `detachAll` keeps it in Azure on purpose |

## Pros and Cons of the Options

### Bicep
- Good, because it is native, stateless and well integrated with what-if.
- Bad, because it is Azure-only.

### Terraform
- Good, because it is multi-cloud and widely used (author's assessment); its AzAPI provider also reaches new Azure features immediately.
- Bad, because a state backend must be secured and maintained; multi-cloud is not a requirement.

### Portal + export
- Good, because it is fast to start.
- Bad, because it is not reviewable or repeatable.

## More Information

Sources (checked 2026-11-04):

- What is Bicep (support for all resource types and API versions): https://learn.microsoft.com/azure/azure-resource-manager/bicep/overview
- Comparing Terraform and Bicep (state, Azure coverage, what-if versus plan): https://learn.microsoft.com/azure/developer/terraform/comparing-terraform-and-bicep
- Bicep what-if: https://learn.microsoft.com/azure/azure-resource-manager/bicep/deploy-what-if
- Deployment stacks: https://learn.microsoft.com/azure/azure-resource-manager/bicep/deployment-stacks
- Azure Verified Modules: https://azure.github.io/Azure-Verified-Modules/
- Cloud Adoption Framework, resource abbreviations: https://learn.microsoft.com/azure/cloud-adoption-framework/ready/azure-best-practices/resource-abbreviations

[^ms-deployment-stacks]: [Microsoft Learn, Create and deploy Azure deployment stacks in Bicep](../references/index.md#ms-deployment-stacks), sections Create deployment stacks and Detach managed resources.
[^ms-caf-resource-tagging]: [Microsoft Learn, Define your tagging strategy](../references/index.md#ms-caf-resource-tagging), section Tag examples.
[^ms-budgets-template]: [Microsoft Learn, Microsoft.Consumption budgets](../references/index.md#ms-budgets-template), property values `timePeriod` and `contactEmails`.
[^ms-bicep-parameters-file-functions]: [Microsoft Learn, Bicep functions for Bicep parameters files](../references/index.md#ms-bicep-parameters-file-functions), function `readEnvironmentVariable`.
[^ms-resource-providers]: [Microsoft Learn, Azure resource providers and types](../references/index.md#ms-resource-providers), section Register resource provider.
[^ms-uami-github-trust]: [Microsoft Learn, Configure a user-assigned managed identity to trust an external identity provider](../references/index.md#ms-uami-github-trust), section GitHub Actions deploying Azure resources.
[^ms-federated-credential-considerations]: [Microsoft Learn, Important considerations and restrictions for federated identity credentials](../references/index.md#ms-federated-credential-considerations), section General federated identity credential considerations.
[^gh-actions-oidc-reference]: [GitHub Docs, OpenID Connect reference](../references/index.md#gh-actions-oidc-reference), sections Filtering for a specific environment and Immutable subject claims.
[^ms-github-immutable-subjects]: [Microsoft Learn, Migrate GitHub Actions federated credentials to immutable subjects](../references/index.md#ms-github-immutable-subjects), section Understand the immutable subject format.
[^ms-bicep-rbac]: [Microsoft Learn, Use Bicep to create Azure RBAC resources](../references/index.md#ms-bicep-rbac), sections Role assignments and Principal.
[^ms-azure-login-oidc]: [Microsoft Learn, Use the Azure Login action with OpenID Connect](../references/index.md#ms-azure-login-oidc), sections Create GitHub secrets and The workflow sample to only run Azure CLI.
[^ms-cosmos-manage-account]: [Microsoft Learn, Manage an Azure Cosmos DB account by using the Azure portal](../references/index.md#ms-cosmos-manage-account), section Create an account.
[^ms-cosmos-throughput-limit]: [Microsoft Learn, Limit the total throughput provisioned on your Azure Cosmos DB account](../references/index.md#ms-cosmos-throughput-limit), section Set the total throughput limit programmatically.
[^ms-monitor-daily-cap]: [Microsoft Learn, Set daily cap on Log Analytics workspace](../references/index.md#ms-monitor-daily-cap), section Application Insights.
[^ms-appinsights-resource]: [Microsoft Learn, Create and configure Application Insights resources](../references/index.md#ms-appinsights-resource), section Set the daily cap.
[^gh-actions-environments]: [GitHub Docs, Deployments and environments](../references/index.md#gh-actions-environments), sections Required reviewers and Environment secrets.
[^ms-iac-github-actions]: [Microsoft Learn, Deploy to Azure infrastructure with GitHub Actions](../references/index.md#ms-iac-github-actions), sections Architecture and Prerequisites.
[^ms-stack-what-if]: [Microsoft Learn, Preview deployment stack changes by using what-if](../references/index.md#ms-stack-what-if), sections How stack what-if results differ from deployment what-if, Limitations, Noise reduction and Run what-if before you create or update a stack.
[^ms-cli-stack-whatif-group]: [Microsoft Learn, az stack-whatif group](../references/index.md#ms-cli-stack-whatif-group), parameter `--retention-interval` of `az stack-whatif group create`.
[^ms-deploy-what-if]: [Microsoft Learn, Bicep what-if: preview changes before deployment](../references/index.md#ms-deploy-what-if), section What-if commands.
[^gh-actions-workflow-commands]: [GitHub Docs, Workflow commands for GitHub Actions](../references/index.md#gh-actions-workflow-commands), section Adding a job summary.
[^gh-actions-concurrency]: [GitHub Docs, Control the concurrency of workflows and jobs](../references/index.md#gh-actions-concurrency), the passages on running and pending jobs and on `cancel-in-progress`.
[^ms-swa-quotas]: [Microsoft Learn, Quotas in Azure Static Web Apps](../references/index.md#ms-swa-quotas), sections Subscription limits and App limits.
[^ms-swa-faq]: [Microsoft Learn, Azure Static Web Apps frequently asked questions](../references/index.md#ms-swa-faq), questions How do I ensure my app is deployed to a specific Azure region?, What are the limitations of the Free plan? and Can I change the hosting plan after I create my app?
[^ms-swa-template]: [Microsoft Learn, Microsoft.Web staticSites](../references/index.md#ms-swa-template), property values of `StaticSite`.
[^ms-swa-preview-environments]: [Microsoft Learn, Preview environments in Azure Static Web Apps](../references/index.md#ms-swa-preview-environments), sections Limitations and Deployment types.
[^ms-swa-review-pull-requests]: [Microsoft Learn, Review pull requests in pre-production environments](../references/index.md#ms-swa-review-pull-requests), section Limitations.
[^ms-region-access]: [Microsoft Learn, Azure region access request process](../references/index.md#ms-region-access), introduction and section Reserved access regions.
[^ms-flex-consumption-plan]: [Microsoft Learn, Azure Functions Flex Consumption plan hosting](../references/index.md#ms-flex-consumption-plan), section Instance sizes.
[^ms-apim-authentication-managed-identity]: [Microsoft Learn, Authenticate with managed identity](../references/index.md#ms-apim-authentication-managed-identity).
[^ms-apim-cors-policy]: [Microsoft Learn, CORS](../references/index.md#ms-apim-cors-policy), sections Usage and Common configuration issues.
[^ms-apim-limit-concurrency]: [Microsoft Learn, Limit concurrency](../references/index.md#ms-apim-limit-concurrency), sections Usage and Example.
[^ms-cosmos-data-plane-roles]: [Microsoft Learn, Azure Cosmos DB for NoSQL data plane security reference](../references/index.md#ms-cosmos-data-plane-roles), section Built-in roles.
