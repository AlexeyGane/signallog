# 0016 — Environments and infrastructure as code

| Field | Value |
|---|---|
| Status | Proposed; revision 1, 2026-12-04 |
| Date | 2026-10-18 |
| Deciders | Solution Architect, Key Developer *(one person, see README)* |
| Related | [0000](0000-cost-optimization-strategy.md), [0004](0004-ci-cd-platform.md), [0005](0005-identity-and-access.md), [0008](0008-data-storage.md) |
| Traces to | NFR-DEL-01 (repeatable environments), NFR-SEC-02 |

**Revision 1** (2026-12-04): the decision is unchanged. The first Azure story deploys `prod` alone and adds `dev` later, and records how the subscription itself is prepared: the resource groups, their tags and the budget of [0000](0000-cost-optimization-strategy.md) ([Subscription baseline](#subscription-baseline-revision-1)).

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
- Region: **Sweden Central** for every environment resource (checks in [0006](0006-compute-hosting.md) and [0010](0010-api-management-ingestion-gateway.md)). Exception: Static Web Apps offers few regions; its region only hosts the managed Functions API and staging environments, while static assets are distributed globally ([Static Web Apps FAQ](https://learn.microsoft.com/azure/static-web-apps/faq#how-do-i-ensure-my-app-is-deployed-to-a-specific-azure-region)), so the closest offered region (West Europe) is used ([0015](0015-ui-and-real-time-push.md)).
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

### Pipeline integration

- PR: `az deployment group what-if` output posted as a PR comment ([0004](0004-ci-cd-platform.md)).
- `main`: deploy `dev`; `prod` deploys after manual approval on the GitHub Environment.

### Consequences

- Good, because it is first-party, supports new resource types and API versions as soon as they are published, and keeps no state file ([Bicep overview](https://learn.microsoft.com/azure/azure-resource-manager/bicep/overview), [Terraform and Bicep compared](https://learn.microsoft.com/azure/developer/terraform/comparing-terraform-and-bicep)).
- Good, because what-if in PRs makes infrastructure changes reviewable like code.
- Bad, because the skills are less portable than Terraform; acceptable given D3.

### Confirmation

- Deleting and recreating `dev` from `main` succeeds with no manual steps (quarterly exercise).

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
