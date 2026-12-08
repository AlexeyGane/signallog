# Infrastructure as code

The Azure resources of SignalLog in Bicep ([ADR 0016](../docs/adr/0016-environments-and-infrastructure-as-code.md)).

| Folder | Scope | Deployed by |
|---|---|---|
| `subscription` | the subscription: one resource group per environment, their tags, the monthly budget and the identities of GitHub Actions | the subscription owner, with `eng/azure/Deploy-AzureSubscription.ps1` |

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

See what would change, then deploy:

```powershell
pwsh -File eng/azure/Deploy-AzureSubscription.ps1 -WhatIf
pwsh -File eng/azure/Deploy-AzureSubscription.ps1
```

The script deploys the template as the deployment stack `stack-signallog-subscription` and lists what the stack manages. It is safe to run again. The budget alerts go to the address you are signed in with; pass `-BudgetEmail` to use another one. The address is handed to Bicep in the environment variable `SIGNALLOG_BUDGET_EMAIL` and is not stored in the repository. When the budget exists already, the script reads its first day and hands it over in `SIGNALLOG_BUDGET_START`, so a run in a later month never moves the start of the budget.

For each environment the script also deploys the identity `id-signallog-github-<env>` in `rg-signallog-cicd`, makes it Contributor on `rg-signallog-<env>` and writes `AZURE_CLIENT_ID`, `AZURE_TENANT_ID` and `AZURE_SUBSCRIPTION_ID` to the GitHub Environment `<env>` as secrets. Why the identity lives apart, and which subject it trusts: [ADR 0016, GitHub Actions identity](../docs/adr/0016-environments-and-infrastructure-as-code.md#github-actions-identity-revision-2).

To check the sign-in, run the workflow `iac` on `main` and watch it:

```powershell
gh workflow run iac.yml --ref main
gh run watch
```

The job signs in as the identity, shows the account and fails unless the identity sees exactly `rg-signallog-prod`. If the sign-in fails with AADSTS700213, the error names the subject that GitHub sent; compare it with the subject that the script printed.

To check the result in the portal: **Resource groups** shows `rg-signallog-prod` with the tags `app`, `env` and `repo`; **Cost Management** > **Budgets** shows `budget-signallog-monthly` with four alert conditions; `rg-signallog-cicd` holds `id-signallog-github-prod`, whose **Federated credentials** list `github-environment-prod`.
