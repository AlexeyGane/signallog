# 0016 — Environments and infrastructure as code

| Field | Value |
|---|---|
| Status | Proposed; revision 2, 2026-12-08 |
| Date | 2026-10-18 |
| Deciders | Solution Architect, Key Developer *(one person, see README)* |
| Related | [0000](0000-cost-optimization-strategy.md), [0004](0004-ci-cd-platform.md), [0005](0005-identity-and-access.md), [0008](0008-data-storage.md) |
| Traces to | NFR-DEL-01 (repeatable environments), NFR-SEC-02 |

**Revision 1** (2026-12-04): the decision is unchanged. The first Azure story deploys `prod` alone and adds `dev` later, and records how the subscription itself is prepared: the resource groups, their tags and the budget of [0000](0000-cost-optimization-strategy.md) ([Subscription baseline](#subscription-baseline-revision-1)).

**Revision 2** (2026-12-08): the decision is unchanged. The subscription baseline also deploys the identity that GitHub Actions signs in with for each environment, in a resource group of its own, `rg-signallog-cicd`, and the GitHub Environment that the identity trusts admits only `main` ([GitHub Actions identity](#github-actions-identity-revision-2)).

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
[^ms-uami-github-trust]: [Microsoft Learn, Configure a user-assigned managed identity to trust an external identity provider](../references/index.md#ms-uami-github-trust), section GitHub Actions deploying Azure resources.
[^ms-federated-credential-considerations]: [Microsoft Learn, Important considerations and restrictions for federated identity credentials](../references/index.md#ms-federated-credential-considerations), section General federated identity credential considerations.
[^gh-actions-oidc-reference]: [GitHub Docs, OpenID Connect reference](../references/index.md#gh-actions-oidc-reference), sections Filtering for a specific environment and Immutable subject claims.
[^ms-github-immutable-subjects]: [Microsoft Learn, Migrate GitHub Actions federated credentials to immutable subjects](../references/index.md#ms-github-immutable-subjects), section Understand the immutable subject format.
[^ms-bicep-rbac]: [Microsoft Learn, Use Bicep to create Azure RBAC resources](../references/index.md#ms-bicep-rbac), sections Role assignments and Principal.
[^ms-azure-login-oidc]: [Microsoft Learn, Use the Azure Login action with OpenID Connect](../references/index.md#ms-azure-login-oidc), sections Create GitHub secrets and The workflow sample to only run Azure CLI.
