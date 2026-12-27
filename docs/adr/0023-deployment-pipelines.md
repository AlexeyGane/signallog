# 0023 — Deployment pipelines: the infrastructure and the code of each part apart

| Field | Value |
|---|---|
| Status | Accepted 2026-12-15; revision 1, 2026-12-16; revision 2, 2026-12-23; revision 3, 2026-12-26 |
| Date | 2026-12-15 |
| Deciders | Solution Architect, Key Developer *(both roles held by one person — see README)* |
| Supersedes | — |
| Related | [0004](0004-ci-cd-platform.md), [0005](0005-identity-and-access.md), [0006](0006-compute-hosting.md), [0012](0012-message-contract-and-versioning.md), [0016](0016-environments-and-infrastructure-as-code.md), [0020](0020-documentation-site.md), [0022](0022-web-ui-framework.md) |
| Traces to | NFR-DEL-01 (repeatable deployment), NFR-SEC-02 (least privilege); Azure Boards Feature "Change workflow" |

**Revision 1** (2026-12-16): the decision is unchanged. `web.yml` exists: it uploads the web UI with a fourth identity per environment, reads the deployment token of the Static Web App when it runs, and checks the version of the build that the site serves ([The web UI](#web-ui-revision-1)).

**Revision 2** (2026-12-23, AB#105): the parts keep their identities and gates, but no longer start on their own. One workflow, `deploy.yml`, calls `iac.yml`, `functions.yml` and `web.yml` in this order, so infrastructure and the code that needs it go in one pull request. What to deploy is decided by a comparison with the last commit that reached `prod` ([One run in order](#one-run-in-order-revision-2)).

**Revision 3** (2026-12-26, AB#111): the decision is unchanged. A deployment proved that an app lists its functions, not that it runs. `ci.yml` now starts each published app before the merge, and `functions.yml` waits after the publish until the host of each app stays up; its identity gains one read action ([The start of an app](#start-check-revision-3)).

## Context and Problem Statement

Until this decision one workflow, `iac.yml`, deployed the resources of `prod` as a deployment stack and then published the code of the three function apps in the same job ([0016](0016-environments-and-infrastructure-as-code.md) revision 3). It ran on any change of the template, of the code of the apps or of what builds it, and each run waited for the owner to approve it. A change of code only, or a Dependabot update of a package, therefore needed the approval of an infrastructure deployment, and a change of the template republished every app. A change of the web UI started the same run, though the UI has no part in it ([0022](0022-web-ui-framework.md)).

The parts change at different rates and carry different risks. A wrong template can delete or reconfigure a resource; the what-if and the approval exist for that. A wrong package is replaced by the previous one. The documentation site already deploys on its own, without an approval ([0020](0020-documentation-site.md)).

The question is: **how do the resources, the code of the function apps and the web UI reach `prod`?**

## Decision Drivers

- D1 — Risk: each kind of change gets the gate that fits its risk, and no more.
- D2 — Least privilege: what deploys code cannot change a resource (NFR-SEC-02).
- D3 — Repeatable and reversible: every deployment comes from a commit of `main`, and the previous state is one run away (NFR-DEL-01).
- D4 — Little to maintain for one person.

## Considered Options

1. One pipeline for everything (the state before this decision)
2. One pipeline per deployable part, each with its own identity and gate
3. One pipeline per part, with an approval on the code as well

## Decision Outcome

**Chosen option:** "One pipeline per deployable part", because only a change of the resources then needs the approval (D1), the code is published by an identity that can change no resource (D2), and a bad package is undone by running the workflow again on a good commit (D3).

| Part | Workflow | Deployed when these change | Signs in from | Gate |
|---|---|---|---|---|
| Resources and app settings | `iac.yml` | `infra/environment/**`, `infra/bicepconfig.json`, `contracts/schemas/**`, `contracts/openapi/**`, `contracts/reference/**`, the workflow | `prod` (deploys), `prod-plan` (what-if) | What-if, then the owner's approval |
| Code of the function apps | `functions.yml` | `src/**` except `src/SignalLog.Web/**`, `contracts/schemas/**`, `Directory.Build.props`, `Directory.Packages.props`, `global.json` | `prod-code` | None: CI on the pull request and the check after the publish |
| Web UI | `web.yml` ([revision 1](#web-ui-revision-1)) | `src/SignalLog.Web/**`, `contracts/schemas/**`, `contracts/openapi/**` | `prod-web` | None: CI on the pull request and the check of the version after the upload |
| Documentation site | `docs.yml` | `docs/**` and the sources it checks | — | None |

Since [revision 2](#one-run-in-order-revision-2), `deploy.yml` calls the first three; `docs.yml` still runs by itself.

### The code of the function apps

- **Identity.** The subscription baseline deploys a third identity per environment, `id-signallog-github-<env>-code`, with a federated credential for the GitHub Environment `<env>-code`, as it does for `<env>` and `<env>-plan` ([0016](0016-environments-and-infrastructure-as-code.md) revision 2). `prod-code` admits only `main` and has no reviewers.
- **Role.** The custom role `SignalLog function code publisher` on `rg-signallog-<env>` allows six actions: read the resource group, the deployment stack and the sites, `Microsoft.Web/sites/publish/Action`, list the functions of a site and, since [revision 3](#start-check-revision-3), read the state of its host. Microsoft names the publish action as the one a role needs to reach Kudu, the deployment endpoint of an app, with Microsoft Entra authentication[^ms-kudu-rbac]. Website Contributor would allow it too, but it also allows any write on the sites, their configuration and their app settings[^ms-website-contributor].
- **Publish.** A Flex Consumption app runs from a package that a client sends to `/api/publish` on the `scm` host of the app; the deployment service stores it in the deployment container[^ms-functions-package-deployment]. The workflow sends the package there itself, with a token for App Service, and reads `/api/deployments/latest` until the deployment ends. `az functionapp deployment source config-zip` does the same, but on a Flex Consumption app it then reads the master key of the host to check the app[^azure-cli-2-94-1-appservice]; that key gives admin access to every function of the app, so the role leaves it out.
- **Check.** After the publish, each app must list the functions that its package declares in `functions.metadata`; the list comes from Azure Resource Manager, which the role may read. Since [revision 3](#start-check-revision-3) the host of each app must also stay up.
- **Order.** Only one publish runs at a time and none is cancelled midway.
- **Rollback.** Flex Consumption keeps no history of packages and has no deployment slots; Microsoft advises running the last good workflow run again, or reverting the commit[^ms-functions-rollback]. Since revision 2, a manual run of `deploy.yml` with an earlier commit does the first.

<a id="web-ui-revision-1"></a>

### The web UI (revision 1)

The Static Web App is a resource of the environment and comes from `iac.yml` ([0016](0016-environments-and-infrastructure-as-code.md) revision 6). `web.yml` builds the site and uploads it.

- **Identity.** The subscription baseline deploys a fourth identity per environment, `id-signallog-github-<env>-web`, trusted by the GitHub Environment `<env>-web`, which admits only `main` and has no reviewers, as `<env>-code` does.
- **Role.** The custom role `SignalLog web publisher` on `rg-signallog-<env>` allows four actions: read the resource group, the deployment stack and the Static Web Apps, and `Microsoft.Web/staticSites/listsecrets/action`, which lists the secrets of an app[^ms-permissions-web]. It doesn't allow `resetapikey`, `zipdeploy` or any write.
- **Token at run time.** An app that isn't linked to a repository accepts a deployment with its deployment token; the Azure CLI returns the token with `az staticwebapp secrets list`, and Microsoft warns against storing it in a public repository[^ms-swa-cli-deploy]. The job reads the token after it signs in, masks it in the log[^gh-actions-workflow-commands] and hands it to the upload step. It is never a secret of the repository or of an environment: whoever holds a token can upload to the app, while the token in the job lives only as long as the job.
- **Upload.** The job builds the site with `npm ci` and the build script, then uploads `dist` with the branch `v1-self-hosted` of `Azure/static-web-apps-deploy`, locked to its commit ([0004](0004-ci-cd-platform.md)), with `skip_app_build: true` and `app_location` set to the build output, as Microsoft describes for an app built in an earlier step[^ms-swa-build-configuration]. The action runs a container image that Microsoft publishes under the tag `stable`[^gh-swa-deploy-action][^gh-swa-deploy-action-self-hosted]; the commit of the action fixes the tag, not the image, so the upload step can change without a change in the repository. The Static Web Apps CLI has the same gap: it downloads the uploading client when it runs. The image is accepted because it comes from the same publisher as the service.
- **Version of a build.** The job passes the commit that it builds as `VITE_BUILD_COMMIT`. The build writes it, with the build time, to `version.json` at the root of the site, to the meta tag `build` of `index.html` and to the footer of the page, which links the short commit to the repository; a build on a developer machine says `dev`. After the upload the job reads `version.json` from the default host name, with a query string and `Cache-Control: no-cache`, until it names the commit of the run, and fails after five minutes. The check proves that the site serves this build, not the default page of Static Web Apps or an older upload.
- **Order and rollback.** One upload runs at a time, in the concurrency group `web-prod`, as `functions.yml` does. To roll back, run `deploy.yml` by hand with an earlier commit, or revert the commit.

### Changes that touch two parts

- **App settings belong to the resources.** They are in the template, so `iac.yml` applies them; Microsoft describes the same split, with the settings applied before the code[^ms-functions-rollback].
- **Infrastructure first.** The run deploys the resources before the code, so a change of code that needs a new resource, role or app setting goes in one pull request with it. Until revision 2 it took two pull requests.
- **The contract.** A change of `contracts/schemas/**` deploys all three parts: API Management validates ticks against the schema. They reach `prod` one after another, so a change of a schema must be read by the old and the new code alike: v1 only gains fields, readers ignore what they do not know, and a breaking change is a new version beside the old one ([0012](0012-message-contract-and-versioning.md)).
- **A change of the pipeline.** A change of `deploy.yml`, `functions.yml` or `web.yml` alone deploys nothing on its merge; a manual run of `deploy.yml` tries it out.

<a id="one-run-in-order-revision-2"></a>

### One run in order (revision 2)

Until revision 2 a merge started `iac.yml`, `functions.yml` and `web.yml` at the same moment. `iac.yml` waits for the approval, so the code went first. In AB#97 `web.yml` failed, because the output `demoUrl` that the build reads was not deployed yet, and had to be started again by hand; in AB#104 `functions.yml` published an operation before API Management had it. The rule *Infrastructure first* prevented this only when a change was split into two pull requests.

**Options.** (1) One workflow that calls the three as reusable workflows, with `needs`. (2) `workflow_run`: each workflow starts when the one before it has ended. (3) The code workflows poll until the infrastructure is deployed. The choice is (1): the order, the reasons and the approval are on one page, and one run is one deployment. With (2) the order is spread over three files and three runs, and a part that has no change has to run anyway to start the next one. With (3) a job on a runner of GitHub ends after 6 hours[^gh-actions-limits], while an approval may take days.

**What a run does.** `deploy.yml` runs on a push to `main` that changes a path of any part, or by hand:

```mermaid
flowchart LR
    P["plan<br/>which parts, and why"] --> I["iac<br/>what-if, approval, stack"]
    I --> F["functions<br/>publish, check"]
    F --> W["web<br/>upload, check"]
    W --> R["record<br/>what reached prod"]
```

- **Order.** A part that the plan leaves out doesn't hold up the parts after it. If a planned part fails, is cancelled or is rejected, or if its approval doesn't come in time, the parts after it are not deployed. GitHub by itself skips a job when a job that it needs was skipped[^gh-actions-workflow-syntax-needs], so the condition of a job says for each part above it: the plan left the part out, or the part succeeded.
- **What changed.** The plan compares the commit with the last commit that reached `prod`, for each part. The previous commit isn't enough: a run that waits in the queue is cancelled when a newer one arrives[^gh-actions-concurrency], and its changes would never be deployed. A part whose last attempt did not succeed is deployed again even if nothing changed, because the attempt may have stopped midway. The summary of the run lists each part with the reason.
- **By hand.** `gh workflow run deploy.yml` takes `part` (`all`, `iac`, `functions` or `web`) and `ref`, a commit of `main`. It deploys the part whether it changed or not, so it also repeats a deployment and rolls back. The plan refuses a commit that isn't on `main`: the branch rule of a GitHub Environment is matched against the branch that the run started from[^gh-actions-environments-branches], so that rule would let a run on `main` deploy a commit of any branch.

**Where the last deployed commit is kept.** As a GitHub deployment on the environment of the part (`prod`, `prod-code`, `prod-web`), which the job `record` creates with the task `signallog-record`, the deployed commit and the result[^gh-rest-deployments]. The alternatives:

| Store | Why not |
|---|---|
| The deployments that GitHub creates for each job of an environment | They name the commit that the run started from. A rollback runs on the newest commit of `main` and deploys an earlier one, so the record would be wrong exactly then |
| A tag per part | Moving a tag needs `contents: write`, with which a job can also push code; a deployment needs `deployments: write` only. A tag holds no result |
| The last successful run of the workflow | A run can succeed for one part and fail for the next, and the API doesn't return the inputs of a manual run, so it doesn't say which commit was deployed |
| The stack or the site in Azure | Only the site names its commit, and `plan` would need to sign in to Azure |

The page of an environment on GitHub therefore shows two deployments for each run: the one of the job and the record.

**Limits of GitHub Actions that shape the workflow** (checked 2026-12-23):

- **Approval.** A job that isn't approved within 30 days fails[^gh-actions-control-deployments], and a run ends after 35 days, waiting included[^gh-actions-limits]. The parts after it don't run, and the next run plans the part again.
- **Queue.** The runs share the group `deploy-prod`, which never cancels a running deployment. A group has at most one running and one waiting run by default; `queue: max` would keep up to 100[^gh-actions-concurrency]. The default is right here: when both runs come from a push, the newer one also deploys what the cancelled one would have deployed, with one approval instead of two. The order of waiting runs is not guaranteed[^gh-actions-concurrency], so a push that is older than the recorded commit deploys nothing.
- **No deadlock.** The called workflows keep their groups `iac-prod`, `functions-prod` and `web-prod`. With `deploy-prod` or `github.workflow`, which in a called workflow is the name of the caller[^gh-actions-reusing-workflows], a job would wait for the run that it belongs to. A Pester test checks the names.
- **Environments and secrets.** A job that calls a workflow can't name an environment; the jobs of the called workflow do, as before. The caller has to pass the secrets on, or a secret of the environment is empty without an error[^gh-actions-reuse-workflows], hence `secrets: inherit`.
- **Permissions.** A called workflow can only lower the permissions of the job that calls it[^gh-actions-reusing-workflows], so that job grants `id-token: write`, and for `iac.yml` also `pull-requests: write`, which its what-if uses on a pull request. The subject of the OpenID Connect token still names the environment of the job[^gh-actions-oidc-reusable], so the federated credentials don't change.
- **Nesting.** Ten levels and 50 called workflows are allowed[^gh-actions-reusing-workflows]; `deploy.yml` uses one level and three workflows.

<a id="start-check-revision-3"></a>

### The start of an app (revision 3)

**What happened.** On 2026-12-25 a package update (#132) left the ingress on `prod` unable to start from 14:16 to 20:46, Istanbul time. `SignalLog.Observability.dll` referred to version 11 of `Microsoft.Extensions.Configuration.Abstractions`, which was not in the package of the ingress. Every check was green: the build and the tests don't start the published app, and the list of functions comes from the package, not from a running worker.

**What Azure does with a broken package.** On Flex Consumption, Azure starts a new package on a temporary instance before it makes the package active. If this validation fails, is skipped or times out, Azure deploys the package in the earlier way, and the deployment can still succeed.[^ms-flex-consumption-plan] **Observed** in Application Insights for the three deployments of code from 2026-12-23 to 2026-12-25: 11 of 12 packages passed, and the ingress of #132 did not. Its deployment ended with status 4, success, after 62 seconds instead of 4, and only the deployment log told of the fallback.

**Before the merge.** `Test-FunctionAppStart.ps1`, a step of the job `build` in `ci.yml`, publishes the four apps as `functions.yml` does and starts the worker of each one. A listener on a local port takes the place of the Functions host, and the worker gets the arguments that the host would give it.[^azure-functions-host-worker-context] A worker that connects has loaded its assemblies, built its services and checked its options; a worker that can't start ends first, and the error names the app and the assembly. The app settings are those of `main.bicep`, so the worker takes the code paths of `prod`, among them the export of the metrics to Azure Monitor, and a wrong literal value fails the check too. Values that Azure computes at the deployment have stand-ins in `function-apps.settings.psd1`, with host names under `.invalid`, which never resolve.[^rfc-2606] The check needs no emulator and no secret, so it also covers the pull requests of Dependabot.

**After the deployment.** `Wait-FunctionAppStart.ps1`, the last step of `functions.yml`, asks the Functions host of each app for its state, `admin/host/status` through Azure Resource Manager. The request wakes an app that has no instance and invokes no function: it stores no tick and doesn't start the live demo. One answer *Running* is not enough. The host starts beside its worker and gives up only after the worker has failed three times,[^azure-functions-host-dispatcher] and in 6 minutes 35 seconds the host of the broken ingress restarted 65 times and once reported that it had started (**observed**, 2026-12-25). An app has started after three answers *Running* in a row, 10 seconds apart, without a restart in between; the step fails after 3 minutes and names each app and the last answer of its host. The numbers and their reasons are in `function-apps.settings.psd1`. The script comes from the commit of the workflow and not from the deployed commit, because a rollback may deploy a commit that is older than the script.

**Options for the check after the deployment:**

| Option | Assessment |
|---|---|
| State of the host through Azure Resource Manager | Chosen: the same question for all four apps, whatever their triggers; one more read action |
| Deployment log of Kudu | Needs no new right, but its wording is not documented, Azure drops it with the instance, and a fallback also follows a validation that was skipped or timed out. It is quoted when the check fails |
| Records in Application Insights | They arrive minutes later, the identity would read all telemetry, and no error is no proof of a start |
| HTTP request to the app | App Service authentication answers for the ingress and the Query API with HTTP 401 before their code runs, and the ingestion and the adapters have no HTTP function |

**The new right.** `Microsoft.Web/sites/hostruntime/host/read` lets the identity send GET requests to the host. A `read` action enables GET only,[^ms-role-definitions] so the identity can't change the app or invoke a function: that is `Microsoft.Web/sites/hostruntime/host/action`. The keys have actions of their own as well, `Microsoft.Web/sites/hostruntime/host/_master/read`, `Microsoft.Web/sites/hostruntime/functions/keys/read` and `Microsoft.Web/sites/host/listkeys/action`.[^ms-permissions-web] The documentation doesn't say what the host answers to a GET request for `admin/host/keys` on this path; the code of the host refuses it with HTTP 401, as it refuses every resource that contains secrets.[^azure-functions-host-arm-filter] Each deployment therefore checks that the identity doesn't get the keys, and never writes the answer.

**Limits.** Both checks prove a start, not a working function: an assembly that only one function loads, a missing role or a wrong address appears with the first call. The answers of the host don't name the package that it runs. The check relies on Azure, which restarts all instances with the new package by default.[^ms-functions-site-updates] A failure doesn't roll anything back; the owner does, as before.

### Consequences

- Good, because a change of code no longer waits for an approval, and the approval keeps its weight: it appears only when resources may change.
- Good, because the identity that runs most often can change no resource and read no secret of an app.
- Good, because a Dependabot update of a NuGet package deploys the apps without touching the stack.
- Good, because infrastructure and the code that needs it are one pull request, and the pipeline keeps the order ([revision 2](#one-run-in-order-revision-2)).
- Bad, because a run that waits for the approval holds up every later deployment, also one of code alone. After a rejection the next run can start, but every later run on a push plans the infrastructure again and deploys no code until the owner approves the infrastructure. A manual run with `part=functions` or `part=web` deploys code without it (revision 2).
- Bad, because a rollback lasts only until the next push that deploys: the plan then finds the difference between the earlier commit and `main` and deploys `main`. Merge the revert or the fix first (revision 2).
- Bad, because a manual run that starts while a push waits cancels that push, and the parts that it doesn't deploy wait for the next push or for a manual run with `all` (revision 2).
- Good, because a green run now means that the four apps run ([revision 3](#start-check-revision-3)).
- Bad, because `functions.yml` takes about half a minute longer when the apps start and up to 3 minutes when one does not (an estimate until the first deployment). `ci.yml` takes 16 seconds longer (**observed** in pull request #141, revision 3).
- Bad, because the workflow calls the publish API itself instead of a command that Microsoft maintains; if the API changes, the workflow fails and must follow it.
- Bad, because the upload of the web UI runs a container image under a tag that can change, and the job holds a deployment token for the length of the run ([revision 1](#web-ui-revision-1)).

### Confirmation

- After the merge of the story that introduces this ADR, the `iac.yml` run deploys the stack alone, and `eng/azure/Send-TestTick.ps1` still passes: the deployed packages survive a deployment of the stack.
- A run of `functions.yml` publishes the three apps without an approval, and each app lists the functions of its package.
- Pester tests fail if the role gains an action, if `iac.yml` publishes code again, or if `functions.yml` uses `config-zip` or the host keys.
- A run of `web.yml` uploads the site, and `version.json` of the site names the commit of the run. Pester tests fail if the role of the web publisher gains an action or if the token becomes a secret of GitHub.
- The first run of `deploy.yml` finds no record and deploys all three parts in order; the next run on a push compares its commit with the records of the first run. Pester tests cover the plan, the refused commits, the conditions of the jobs and the names of the groups (revision 2).
- `Test-FunctionAppStart.ps1` fails on the commit of #132 and names the ingress and the assembly; it passes on the commit before this revision. The first deployment after the merge shows the four apps in its summary. Pester tests cover both scripts, the actions of the role and the steps of the workflows (revision 3).
- Review trigger: a deployment on Flex Consumption that fails when the validation of its package fails (revision 3); deployment slots or a built-in rollback for Flex Consumption, or a built-in role that allows publishing and nothing more; for the web UI, a deployment to Static Web Apps with Microsoft Entra ID alone, without the token.

## Pros and Cons of the Options

### One pipeline for everything
- Good, because a change of resources and code deploys in one run, in order.
- Bad, because every change of code waits for the approval of a deployment of resources.
- Bad, because the identity that publishes code is Contributor on the resource group.

### One pipeline per deployable part
- Good, because each part gets the gate and the rights that fit its risk.
- Bad, because the parts start at the same moment, so a change of two parts needs two pull requests in order, until one workflow calls them ([revision 2](#one-run-in-order-revision-2)).

### One pipeline per part, with an approval on the code as well
- Good, because nothing reaches `prod` without the owner.
- Bad, because the approval of a package adds a wait and checks nothing that CI and the check after the publish do not check.

## More Information

- [0016](0016-environments-and-infrastructure-as-code.md) revision 5 points here; its environments, stacks and the what-if stay as they are.
- [0004](0004-ci-cd-platform.md) planned one `deploy.yml` with an approval for prod. Since revision 2 it exists, but only the infrastructure in it needs the approval.
- `paths` of a workflow accepts a pattern with `!` after a positive one to leave a folder out[^gh-actions-workflow-syntax].

[^ms-kudu-rbac]: [Microsoft Learn, Kudu service overview](../references/index.md#ms-kudu-rbac), section RBAC permissions required to access Kudu.
[^ms-website-contributor]: [Microsoft Learn, Azure built-in roles for Web and Mobile](../references/index.md#ms-website-contributor), section Website Contributor.
[^ms-flex-consumption-plan]: [Microsoft Learn, Azure Functions Flex Consumption plan hosting](../references/index.md#ms-flex-consumption-plan), section Deployment validation for code-package apps.
[^azure-functions-host-dispatcher]: [Azure Functions host, RpcFunctionInvocationDispatcher.cs](../references/index.md#azure-functions-host-dispatcher), `ErrorEventsThreshold` and `StartWorkerChannel`.
[^rfc-2606]: [RFC 2606](../references/index.md#rfc-2606), section 2.
[^azure-functions-host-worker-context]: [Azure Functions host, RpcWorkerContext.cs](../references/index.md#azure-functions-host-worker-context), `GetFormattedArguments`.
[^ms-role-definitions]: [Microsoft Learn, Understand Azure role definitions](../references/index.md#ms-role-definitions), section Actions format.
[^azure-functions-host-arm-filter]: [Azure Functions host, ArmExtensionResourceFilter.cs](../references/index.md#azure-functions-host-arm-filter), with the attribute `ResourceContainsSecrets` of `KeysController`.
[^ms-functions-site-updates]: [Microsoft Learn, Site update strategies in Flex Consumption](../references/index.md#ms-functions-site-updates), Recreate, the default.
[^ms-functions-package-deployment]: [Microsoft Learn, Package-based deployment for Azure Functions](../references/index.md#ms-functions-package-deployment), section Deploy a package.
[^azure-cli-2-94-1-appservice]: [Azure CLI 2.94.1, appservice/custom.py](../references/index.md#azure-cli-2-94-1-appservice), functions `enable_zip_deploy_flex` and `check_flex_app_after_deployment`.
[^gh-actions-concurrency]: [GitHub Docs, Control the concurrency of workflows and jobs](../references/index.md#gh-actions-concurrency).
[^gh-actions-limits]: [GitHub Docs, Actions limits](../references/index.md#gh-actions-limits), section Existing system limits.
[^gh-actions-workflow-syntax-needs]: [GitHub Docs, Workflow syntax for GitHub Actions](../references/index.md#gh-actions-workflow-syntax), section jobs.<job_id>.needs.
[^gh-actions-environments-branches]: [GitHub Docs, Deployments and environments](../references/index.md#gh-actions-environments), section Deployment branches and tags.
[^gh-rest-deployments]: [GitHub Docs, REST API endpoints for deployments](../references/index.md#gh-rest-deployments), section Create a deployment.
[^gh-actions-control-deployments]: [GitHub Docs, Deploying with GitHub Actions](../references/index.md#gh-actions-control-deployments), section Using required reviews in workflows.
[^gh-actions-reusing-workflows]: [GitHub Docs, Reusing workflow configurations](../references/index.md#gh-actions-reusing-workflows).
[^gh-actions-reuse-workflows]: [GitHub Docs, Reuse workflows](../references/index.md#gh-actions-reuse-workflows), section Using inputs and secrets in a reusable workflow.
[^gh-actions-oidc-reusable]: [GitHub Docs, Using OpenID Connect with reusable workflows](../references/index.md#gh-actions-oidc-reusable).
[^ms-functions-rollback]: [Microsoft Learn, Recover from a bad Flex Consumption plan app deployment](../references/index.md#ms-functions-rollback), sections Why you need CI/CD to recover a deployment and Define settings in a Bicep deployment.
[^gh-actions-workflow-syntax]: [GitHub Docs, Workflow syntax for GitHub Actions](../references/index.md#gh-actions-workflow-syntax), section on.<push|pull_request|pull_request_target>.<paths|paths-ignore>.
[^ms-permissions-web]: [Microsoft Learn, Azure permissions for Web and Mobile](../references/index.md#ms-permissions-web), section microsoft.web, `Microsoft.Web/staticSites/listsecrets/action`.
[^ms-swa-cli-deploy]: [Microsoft Learn, Deploy a static web app with Azure Static Web Apps CLI](../references/index.md#ms-swa-cli-deploy), section Deployment token.
[^gh-actions-workflow-commands]: [GitHub Docs, Workflow commands for GitHub Actions](../references/index.md#gh-actions-workflow-commands), section Masking a value in a log.
[^ms-swa-build-configuration]: [Microsoft Learn, Build configuration for Azure Static Web Apps](../references/index.md#ms-swa-build-configuration), sections Security and Skip building front-end app.
[^gh-swa-deploy-action]: [Azure/static-web-apps-deploy on GitHub](../references/index.md#gh-swa-deploy-action), files `action.yml` and `Dockerfile` of the tag v1.
[^gh-swa-deploy-action-self-hosted]: [Azure/static-web-apps-deploy, branch v1-self-hosted](../references/index.md#gh-swa-deploy-action-self-hosted), file `action.yml`.
