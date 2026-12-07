# Infrastructure as code

The Azure resources of SignalLog in Bicep ([ADR 0016](../docs/adr/0016-environments-and-infrastructure-as-code.md)).

| Folder | Scope | Deployed by |
|---|---|---|
| `subscription` | the subscription: one resource group per environment, their tags and the monthly budget | the subscription owner, with `eng/azure/Deploy-AzureSubscription.ps1` |

`bicepconfig.json` raises the linter rules that guard against mistakes to errors. CI compiles every `.bicep` and `.bicepparam` file under `infra` with a pinned Bicep version and fails on any error.

## Subscription baseline

What it creates is described in [ADR 0016, Subscription baseline](../docs/adr/0016-environments-and-infrastructure-as-code.md#subscription-baseline-revision-1). Today only `prod` is in the list of environments.

You need the Azure CLI, signed in as an owner of the subscription:

```powershell
az login
az account set --subscription '<subscription name or id>'
```

See what would change, then deploy:

```powershell
pwsh -File eng/azure/Deploy-AzureSubscription.ps1 -WhatIf
pwsh -File eng/azure/Deploy-AzureSubscription.ps1
```

The script deploys the template as the deployment stack `stack-signallog-subscription` and lists what the stack manages. It is safe to run again. The budget alerts go to the address you are signed in with; pass `-BudgetEmail` to use another one. The address is handed to Bicep in the environment variable `SIGNALLOG_BUDGET_EMAIL` and is not stored in the repository. When the budget exists already, the script reads its first day and hands it over in `SIGNALLOG_BUDGET_START`, so a run in a later month never moves the start of the budget.

To check the result in the portal: **Resource groups** shows `rg-signallog-prod` with the tags `app`, `env` and `repo`; **Cost Management** > **Budgets** shows `budget-signallog-monthly` with four alert conditions.
