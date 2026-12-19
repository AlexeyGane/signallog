# 0023 — Deployment pipelines: the infrastructure and the code of each part apart

| Field | Value |
|---|---|
| Status | Accepted 2026-12-15; revision 1, 2026-12-16 |
| Date | 2026-12-15 |
| Deciders | Solution Architect, Key Developer *(both roles held by one person — see README)* |
| Supersedes | — |
| Related | [0004](0004-ci-cd-platform.md), [0005](0005-identity-and-access.md), [0006](0006-compute-hosting.md), [0012](0012-message-contract-and-versioning.md), [0016](0016-environments-and-infrastructure-as-code.md), [0020](0020-documentation-site.md), [0022](0022-web-ui-framework.md) |
| Traces to | NFR-DEL-01 (repeatable deployment), NFR-SEC-02 (least privilege); Azure Boards Feature "Change workflow" |

**Revision 1** (2026-12-16): the decision is unchanged. `web.yml` exists: it uploads the web UI with a fourth identity per environment, reads the deployment token of the Static Web App when it runs, and checks the version of the build that the site serves ([The web UI](#web-ui-revision-1)).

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

| Part | Workflow | Runs on a push to `main` that changes | Signs in from | Gate |
|---|---|---|---|---|
| Resources and app settings | `iac.yml` | `infra/environment/**`, `infra/bicepconfig.json`, `contracts/schemas/**`, the workflow | `prod` (deploys), `prod-plan` (what-if) | What-if, then the owner's approval |
| Code of the function apps | `functions.yml` | `src/**` except `src/SignalLog.Web/**`, `contracts/schemas/**`, `Directory.Build.props`, `Directory.Packages.props`, `global.json` | `prod-code` | None: CI on the pull request and the check after the publish |
| Web UI | `web.yml` ([revision 1](#web-ui-revision-1)) | `src/SignalLog.Web/**`, `contracts/schemas/**` | `prod-web` | None: CI on the pull request and the check of the version after the upload |
| Documentation site | `docs.yml` | `docs/**` and the sources it checks | — | None |

### The code of the function apps

- **Identity.** The subscription baseline deploys a third identity per environment, `id-signallog-github-<env>-code`, with a federated credential for the GitHub Environment `<env>-code`, as it does for `<env>` and `<env>-plan` ([0016](0016-environments-and-infrastructure-as-code.md) revision 2). `prod-code` admits only `main` and has no reviewers.
- **Role.** The custom role `SignalLog function code publisher` on `rg-signallog-<env>` allows five actions: read the resource group, the deployment stack and the sites, `Microsoft.Web/sites/publish/Action`, and list the functions of a site. Microsoft names the publish action as the one a role needs to reach Kudu, the deployment endpoint of an app, with Microsoft Entra authentication[^ms-kudu-rbac]. Website Contributor would allow it too, but it also allows any write on the sites, their configuration and their app settings[^ms-website-contributor].
- **Publish.** A Flex Consumption app runs from a package that a client sends to `/api/publish` on the `scm` host of the app; the deployment service stores it in the deployment container[^ms-functions-package-deployment]. The workflow sends the package there itself, with a token for App Service, and reads `/api/deployments/latest` until the deployment ends. `az functionapp deployment source config-zip` does the same, but on a Flex Consumption app it then reads the master key of the host to check the app[^azure-cli-2-94-1-appservice]; that key gives admin access to every function of the app, so the role leaves it out.
- **Check.** After the publish, each app must list the functions that its package declares in `functions.metadata`; the list comes from Azure Resource Manager, which the role may read.
- **Order.** Only one publish runs at a time and none is cancelled midway; a newer merge that waits replaces an older one that waits[^gh-actions-concurrency], and it carries that code as well.
- **Rollback.** Flex Consumption keeps no history of packages and has no deployment slots; Microsoft advises running the last good workflow run again, or reverting the commit[^ms-functions-rollback].

<a id="web-ui-revision-1"></a>

### The web UI (revision 1)

The Static Web App is a resource of the environment and comes from `iac.yml` ([0016](0016-environments-and-infrastructure-as-code.md) revision 6). `web.yml` builds the site and uploads it.

- **Identity.** The subscription baseline deploys a fourth identity per environment, `id-signallog-github-<env>-web`, trusted by the GitHub Environment `<env>-web`, which admits only `main` and has no reviewers, as `<env>-code` does.
- **Role.** The custom role `SignalLog web publisher` on `rg-signallog-<env>` allows four actions: read the resource group, the deployment stack and the Static Web Apps, and `Microsoft.Web/staticSites/listsecrets/action`, which lists the secrets of an app[^ms-permissions-web]. It doesn't allow `resetapikey`, `zipdeploy` or any write.
- **Token at run time.** An app that isn't linked to a repository accepts a deployment with its deployment token; the Azure CLI returns the token with `az staticwebapp secrets list`, and Microsoft warns against storing it in a public repository[^ms-swa-cli-deploy]. The job reads the token after it signs in, masks it in the log[^gh-actions-workflow-commands] and hands it to the upload step. It is never a secret of the repository or of an environment: whoever holds a token can upload to the app, while the token in the job lives only as long as the job.
- **Upload.** The job builds the site with `npm ci` and the build script, then uploads `dist` with the branch `v1-self-hosted` of `Azure/static-web-apps-deploy`, locked to its commit ([0004](0004-ci-cd-platform.md)), with `skip_app_build: true` and `app_location` set to the build output, as Microsoft describes for an app built in an earlier step[^ms-swa-build-configuration]. The action runs a container image that Microsoft publishes under the tag `stable`[^gh-swa-deploy-action][^gh-swa-deploy-action-self-hosted]; the commit of the action fixes the tag, not the image, so the upload step can change without a change in the repository. The Static Web Apps CLI has the same gap: it downloads the uploading client when it runs. The image is accepted because it comes from the same publisher as the service.
- **Version of a build.** The job passes the commit that it builds as `VITE_BUILD_COMMIT`. The build writes it, with the build time, to `version.json` at the root of the site, to the meta tag `build` of `index.html` and to the footer of the page, which links the short commit to the repository; a build on a developer machine says `dev`. After the upload the job reads `version.json` from the default host name, with a query string and `Cache-Control: no-cache`, until it names the commit of the run, and fails after five minutes. The check proves that the site serves this build, not the default page of Static Web Apps or an older upload.
- **Order and rollback.** One upload runs at a time, in the concurrency group `web-prod`, as `functions.yml` does. To roll back, run an earlier good run again, or revert the commit.

### Changes that touch two parts

- **App settings belong to the resources.** They are in the template, so `iac.yml` applies them; Microsoft describes the same split, with the settings applied before the code[^ms-functions-rollback].
- **Infrastructure first.** A change of code that needs a new resource, role or app setting goes as two pull requests: the infrastructure, deployed and approved, then the code. The change workflow standard describes it.
- **The contract.** `contracts/schemas/**` starts `iac.yml` (API Management validates ticks against the schema), `functions.yml` and `web.yml`. The three reach `prod` at different times, so a change of a schema must be read by the old and the new code alike: v1 only gains fields, readers ignore what they do not know, and a breaking change is a new version beside the old one ([0012](0012-message-contract-and-versioning.md)).
- **No run beside another.** A change of `functions.yml` alone deploys nothing on its merge, because the workflow does not list its own file; it runs by hand after the `iac.yml` run of the same merge.

### Consequences

- Good, because a change of code no longer waits for an approval, and the approval keeps its weight: it appears only when resources may change.
- Good, because the identity that runs most often can change no resource and read no secret of an app.
- Good, because a Dependabot update of a NuGet package deploys the apps without touching the stack.
- Bad, because a change that needs both a resource and code is two pull requests, and the order is a rule that review has to keep.
- Bad, because the workflow calls the publish API itself instead of a command that Microsoft maintains; if the API changes, the workflow fails and must follow it.
- Bad, because the upload of the web UI runs a container image under a tag that can change, and the job holds a deployment token for the length of the run ([revision 1](#web-ui-revision-1)).

### Confirmation

- After the merge of the story that introduces this ADR, the `iac.yml` run deploys the stack alone, and `eng/azure/Send-TestTick.ps1` still passes: the deployed packages survive a deployment of the stack.
- A run of `functions.yml` publishes the three apps without an approval, and each app lists the functions of its package.
- Pester tests fail if the role gains an action, if `iac.yml` publishes code again, or if `functions.yml` uses `config-zip` or the host keys.
- A run of `web.yml` uploads the site, and `version.json` of the site names the commit of the run. Pester tests fail if the role of the web publisher gains an action or if the token becomes a secret of GitHub.
- Review trigger: deployment slots or a built-in rollback for Flex Consumption, or a built-in role that allows publishing and nothing more; for the web UI, a deployment to Static Web Apps with Microsoft Entra ID alone, without the token.

## Pros and Cons of the Options

### One pipeline for everything
- Good, because a change of resources and code deploys in one run, in order.
- Bad, because every change of code waits for the approval of a deployment of resources.
- Bad, because the identity that publishes code is Contributor on the resource group.

### One pipeline per deployable part
- Good, because each part gets the gate and the rights that fit its risk.
- Bad, because a change of two parts needs two pull requests in order.

### One pipeline per part, with an approval on the code as well
- Good, because nothing reaches `prod` without the owner.
- Bad, because the approval of a package adds a wait and checks nothing that CI and the check after the publish do not check.

## More Information

- [0016](0016-environments-and-infrastructure-as-code.md) revision 5 points here; its environments, stacks and the what-if stay as they are.
- [0004](0004-ci-cd-platform.md) planned one `deploy.yml` with an approval for prod; for the function apps `functions.yml` takes its place, without an approval.
- `paths` of a workflow accepts a pattern with `!` after a positive one to leave a folder out[^gh-actions-workflow-syntax].

[^ms-kudu-rbac]: [Microsoft Learn, Kudu service overview](../references/index.md#ms-kudu-rbac), section RBAC permissions required to access Kudu.
[^ms-website-contributor]: [Microsoft Learn, Azure built-in roles for Web and Mobile](../references/index.md#ms-website-contributor), section Website Contributor.
[^ms-functions-package-deployment]: [Microsoft Learn, Package-based deployment for Azure Functions](../references/index.md#ms-functions-package-deployment), section Deploy a package.
[^azure-cli-2-94-1-appservice]: [Azure CLI 2.94.1, appservice/custom.py](../references/index.md#azure-cli-2-94-1-appservice), functions `enable_zip_deploy_flex` and `check_flex_app_after_deployment`.
[^gh-actions-concurrency]: [GitHub Docs, Control the concurrency of workflows and jobs](../references/index.md#gh-actions-concurrency).
[^ms-functions-rollback]: [Microsoft Learn, Recover from a bad Flex Consumption plan app deployment](../references/index.md#ms-functions-rollback), sections Why you need CI/CD to recover a deployment and Define settings in a Bicep deployment.
[^gh-actions-workflow-syntax]: [GitHub Docs, Workflow syntax for GitHub Actions](../references/index.md#gh-actions-workflow-syntax), section on.<push|pull_request|pull_request_target>.<paths|paths-ignore>.
[^ms-permissions-web]: [Microsoft Learn, Azure permissions for Web and Mobile](../references/index.md#ms-permissions-web), section microsoft.web, `Microsoft.Web/staticSites/listsecrets/action`.
[^ms-swa-cli-deploy]: [Microsoft Learn, Deploy a static web app with Azure Static Web Apps CLI](../references/index.md#ms-swa-cli-deploy), section Deployment token.
[^gh-actions-workflow-commands]: [GitHub Docs, Workflow commands for GitHub Actions](../references/index.md#gh-actions-workflow-commands), section Masking a value in a log.
[^ms-swa-build-configuration]: [Microsoft Learn, Build configuration for Azure Static Web Apps](../references/index.md#ms-swa-build-configuration), sections Security and Skip building front-end app.
[^gh-swa-deploy-action]: [Azure/static-web-apps-deploy on GitHub](../references/index.md#gh-swa-deploy-action), files `action.yml` and `Dockerfile` of the tag v1.
[^gh-swa-deploy-action-self-hosted]: [Azure/static-web-apps-deploy, branch v1-self-hosted](../references/index.md#gh-swa-deploy-action-self-hosted), file `action.yml`.
