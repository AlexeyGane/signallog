# 0004 — CI/CD platform

| Field | Value |
|---|---|
| Status | Accepted 2026-11-05 (revision of original ADR-004); revision 1, 2026-12-17 |
| Date | 2026-10-18 |
| Deciders | Solution Architect, Key Developer *(one person, see README)* |
| Supersedes | ADR-004 (original one-line version) |
| Related | [0002](0002-source-control-platform.md), [0005](0005-identity-and-access.md), [0016](0016-environments-and-infrastructure-as-code.md) |
| Traces to | NFR-SEC-03 (supply chain), NFR-DEL-01 (automated, repeatable deployment) |

**Revision 1** (2026-12-17): the choice of GitHub Actions is unchanged. Actions are no longer pinned by a commit SHA in each workflow file: every workflow is onboarded to the workflow dependency lockfile `.github/workflows/actions.lock`, which also locks the actions that other actions use, and the repository refuses to run a workflow that is not onboarded ([Action locking](#action-locking-revision-1)).

## Context and Problem Statement

Build, test, quality gates, infrastructure deployment and application deployment must be automated and repeatable. The original ADR allowed self-hosted runners. The repository is public ([0002](0002-source-control-platform.md)). GitHub recommends self-hosted runners only for private repositories, because a fork of a public repository can run code on the runner's machine through a pull request.[^gh-self-hosted-runners]

## Decision Drivers

- D1 — No code from untrusted pull requests may execute on infrastructure we own.
- D2 — No long-lived cloud credentials stored in CI.
- D3 — Quality gates enforced before merge.
- D4 — Free for a public repository.

## Considered Options

1. GitHub Actions with GitHub-hosted runners and OIDC to Azure
2. GitHub Actions with self-hosted runners
3. Azure Pipelines

## Decision Outcome

**Chosen option:** Option 1.

### Pipelines

| Workflow | Trigger | Steps |
|---|---|---|
| `ci.yml` | pull request, push to `main` | no conflict markers in a tracked file, lockfile check (`gh actions-lock --verify`, [Action locking](#action-locking-revision-1)), restore, build with analyzers (banned-API rule `RS0030` as error, [0012](0012-message-contract-and-versioning.md), [0017](0017-time-and-timezones.md)), unit tests, start of the four published function apps ([0023](0023-deployment-pipelines.md#start-check-revision-3)), coverage gate, `dotnet format --verify-no-changes`, PR title lint ([Conventional Commits](../standards/concepts-and-sources.md#conventional-commits) + `AB#`) |
| `iac.yml` | changes under `infra/`; on `main`, called by `deploy.yml` | Bicep lint, `what-if` on PR, deploy on `main` ([0016](0016-environments-and-infrastructure-as-code.md)); until then a manual run that checks the Azure sign-in ([0016, GitHub Actions identity](0016-environments-and-infrastructure-as-code.md#github-actions-identity-revision-2)) |
| `deploy.yml` | push to `main`, manual | deploys the parts that changed, in order: `iac.yml` behind a GitHub Environment with required approval, `functions.yml`, `web.yml` ([0023](0023-deployment-pipelines.md#one-run-in-order-revision-2)). Planned here as one build that goes to dev and then to prod; `dev` does not exist yet |
| `docs.yml` | changes under `docs/`, `zensical.toml`, `eng/docs/` | `zensical build --strict`, publish to GitHub Pages ([0020](0020-documentation-site.md), which superseded 0001 on 2026-11-05) |
| `codeql.yml` | schedule, pull request | CodeQL analysis for C# |

### Authentication to Azure

GitHub Actions authenticates with **[OpenID Connect](../standards/concepts-and-sources.md#oauth) workload identity federation** to a dedicated **user-assigned managed identity** per environment (`id-signallog-github-<env>`, declared in Bicep, [0016](0016-environments-and-infrastructure-as-code.md)), scoped by federated credential to the repository and GitHub Environment, and by the environment's deployment branch policy to `main`. No client secret is stored in GitHub ([0005](0005-identity-and-access.md)). How the identity is deployed and why it lives in a resource group of its own: [0016, GitHub Actions identity](0016-environments-and-infrastructure-as-code.md#github-actions-identity-revision-2).

A managed identity is chosen over an Entra ID app registration (decided 2026-11-05): it is an Azure resource that is created, role-assigned and removed with the environment's Bicep, needs no permission to register applications in the directory, and supports federated credentials for GitHub Actions.[^ms-uami-github-trust] An app registration remains the fallback if a scenario needs a multi-tenant application.

### Action locking (revision 1)

Every workflow is onboarded to the workflow dependency lockfile `.github/workflows/actions.lock`. A `uses:` line names a release tag with its full version; the lockfile records the commit that the tag pointed at, and the runner runs that commit:

```yaml
- uses: actions/checkout@v7.0.1
```

```yaml
# .github/workflows/actions.lock (excerpt)
'actions/checkout@v7.0.1':
    ref: 'v7.0.1'
    commit: 'sha1-3d3c42e5aac5ba805825da76410c181273ba90b1'
```

- A tag such as `@v5` is a movable pointer: the maintainer moves it to each new release, and an attacker who compromises the action's repository can move it to malicious code (the `tj-actions/changed-files` incident, CVE-2025-30066, March 2025, printed runner secrets to public logs this way)[^gh-advisory-tj-actions]. For an onboarded workflow, every action dependency must be in the lockfile and the locked commit is what runs; the commit must be reachable from the recorded tag or branch in the action's own repository, so a commit that exists only in a fork is rejected.[^gh-workflow-lockfiles] GitHub's secure use reference calls the lockfile the strongest protection, which supersedes SHA pinning in each workflow file.[^gh-actions-secure-use] Lockfiles became generally available on 2026-10-28, also on the Free plan.[^gh-2026-10-28-workflow-lockfiles][^gh-2026-10-14-workflow-lockfiles]
- The lockfile also locks transitive dependencies: the actions that a composite action uses. A SHA in a workflow file fixes only the action it names. On 2026-12-17 the lockfile recorded `actions/upload-artifact`, which `actions/upload-pages-artifact` uses.
- `.github/workflows/actions.lock` is generated by the GitHub CLI extension `gh actions-lock` and is never edited by hand.[^gh-workflow-lockfiles] Run `gh actions-lock` after adding a workflow or changing a `uses:` line; the extension writes the lockfile and rewrites the `uses:` lines to the full version of each tag.[^gh-lock-workflow-dependencies]
- The `build` job of `ci.yml` runs the verify action of `gh-actions-lock` (`github/gh-actions-lock@verify/v0.5.1`). It downloads the release binary, checks it against the checksums recorded in the action and runs `gh actions-lock --verify`, which fails when the lockfile is out of sync with the workflows or a locked commit no longer verifies in its repository.[^gh-actions-lock] `build` is a required check, so a stale lockfile blocks the merge.
- The repository has the Actions policy **Require lockfile**, which blocks runs of workflows that use actions but are not onboarded.[^gh-enforce-workflow-lockfiles] Workflow execution protections are available to every public repository; only the evaluate mode needs GitHub Enterprise Cloud, so the policy is active from the start.[^gh-workflow-execution-protections] GitHub features such as Dependabot, code scanning and Pages are exempt from the policy. *Observed on 2026-12-17 in the settings page of the policy.*
- The policy **Require actions to be pinned to a full-length commit SHA** is also on. A workflow onboarded to the lockfile satisfies it with tags[^gh-workflow-lockfiles]; a workflow that is not onboarded still fails on a tag or a branch.[^gh-2025-08-15-sha-pinning-policy] Until this revision the policy was off, although the original text of this ADR said it was on (`sha_pinning_required: false`, *observed on 2026-12-17*); the SHAs in the workflow files were the only guard.
- Both policies are kept as code in `eng/github/repository.settings.psd1` and checked for drift with `eng/github/Initialize-GitHubSettings.ps1 -Check`: `ActionsPermissions` (`sha_pinning_required`)[^gh-rest-actions-permissions] and `ActionsPolicies`, which uses the repository endpoints for Actions policies.[^gh-rest-actions-policies] The REST reference does not document a rule for Require lockfile; the rule `require_lockfile` with the target `~ALL` is what the API returned for the policy created in the settings page (*observed on 2026-12-17*).
- Updates arrive as Dependabot pull requests (`github-actions` ecosystem, weekly, prefix `ci(deps)`). For an onboarded workflow, Dependabot updates the tag and its lockfile entry in the same pull request; it does not onboard a new workflow, so whoever adds a workflow runs `gh actions-lock`.[^gh-enforce-workflow-lockfiles] A major-version upgrade is a separate, reviewed pull request.
- Steps that must run the same version move together. The `init` and `analyze` steps of `github/codeql-action` refuse to run at different versions ("All steps in a workflow that use `github/codeql-action` must use the same version", seen in pull requests #33 and #34 on 2026-11-13, when Dependabot updated each step in its own pull request), so `.github/dependabot.yml` puts them in one Dependabot group[^gh-dependabot-options], `codeql-action`. A Pester test checks every workflow: each `uses:` line names a tag, all steps of one action use the same version, and every action is in the lockfile entry of its workflow.
- One exception names a branch (2026-12-19, AB#95): `Azure/static-web-apps-deploy` publishes only the tag `v1`, and its repository also has a branch `v1` at another commit, so the runner refuses the reference (`Lockfile ref v1 for azure/static-web-apps-deploy is ambiguous: a branch and a tag with that name point to different commits`). The first run of `web.yml` after the lockfile already failed this way (run 50175619734 on 2026-12-17 22:42 UTC, unnoticed until run 50487249524); without a lockfile the runner took the tag. Naming the commit of the tag `v1` in the `uses:` line did not help: `gh actions-lock` still records `ref: 'v1'` for the commit, and the runner checks that ref (run 50490192168). The issue is reported to Microsoft[^gh-swa-issue-1828] and to `gh-actions-lock`, which plans fully qualified refs such as `refs/tags/v1`[^gh-actions-lock-334]; neither had an answer on 2026-12-19. `web.yml` names the branch `v1-self-hosted`, which no tag shares, so `gh actions-lock` runs without flags; the lockfile pins its commit `bb3e082`, which runs the same image as the tag `v1`, `mcr.microsoft.com/appsvc/staticappsclient:stable`, and takes the same inputs[^gh-swa-deploy-action-self-hosted]. Back to a tag when the repository of the action has no branch `v1`, publishes a full version tag, or the lockfile accepts `refs/tags/v1`. The Pester test allows this branch for this action only.

**Options weighed for revision 1:**

| Option | Locks transitive dependencies | Readable `uses:` lines | Chosen |
|---|---|---|---|
| A commit SHA in every workflow file (the original decision) | no | no: a SHA with the version in a comment | no |
| A commit SHA in the workflow files and the lockfile | yes | no | no: two records of the same commit; the lockfile already pins every action and makes the SHA policy pass |
| A release tag in the workflow files and the lockfile | yes | yes | yes |

**Known gaps:**

- Container images are not locked.[^gh-actions-lock] The branch `v1-self-hosted` of `Azure/static-web-apps-deploy` runs the image `mcr.microsoft.com/appsvc/staticappsclient:stable` by its tag, so the image can change without a change in the repository. [ADR 0023](0023-deployment-pipelines.md) already accepts the image because it comes from the same publisher as the service.
- `gh-actions-lock` is before version 1.0; its README says that the lockfile format, flags and behavior can change between releases.[^gh-actions-lock]
- A reusable workflow called from another repository is not locked; this repository calls none.[^gh-workflow-lockfiles]

### Consequences

- Good, because fork pull requests run only on ephemeral GitHub-hosted machines.
- Good, because there are no cloud secrets to rotate or leak.
- Bad, because GitHub-hosted runners cannot reach private endpoints; deployments rely on the public management plane, and data-plane steps (e.g. database migrations) run from inside Azure (a deployment-time Function or a migration bundle executed by the app on startup).

### Confirmation

- Repository settings: no self-hosted runners registered; "Require approval for fork pull request workflows" enabled.
- No secrets of type client secret in repository or environment secrets.
- Repository Actions policies: "Require lockfile" active and "Require actions to be pinned to a full-length commit SHA" enabled; `eng/github/Initialize-GitHubSettings.ps1 -Check` reports no difference.
- Every workflow in `.github/workflows` is onboarded to `actions.lock`, and the lockfile check in the `build` job of `ci.yml` passes on `main`.

## Pros and Cons of the Options

### GitHub-hosted runners + OIDC
- Good, because they are isolated, ephemeral and free for public repositories.
- Bad, because there is no network line of sight to private resources.

### Self-hosted runners
- Good, because they offer private network access and faster cached builds.
- Bad, because they are a code-execution vector for public repositories; GitHub recommends them only for private repositories.

### Azure Pipelines
- Good, because it has a mature release model.
- Bad, because it splits CI from the code platform without a clear benefit here.

## More Information

- Review triggers: `gh-actions-lock` reaches version 1.0 or changes the lockfile format; GitHub documents the rule `require_lockfile` in the REST reference or changes it; the lockfile starts to lock container images or reusable workflows from other repositories.

[^gh-self-hosted-runners]: [GitHub Docs, Adding self-hosted runners](../references/index.md#gh-self-hosted-runners).
[^ms-uami-github-trust]: [Microsoft Learn, Configure a user-assigned managed identity to trust an external identity provider](../references/index.md#ms-uami-github-trust), section GitHub Actions deploying Azure resources.
[^gh-advisory-tj-actions]: [GitHub Advisory Database, tj-actions changed-files through 45.0.7 allows remote attackers to discover secrets by reading actions logs (GHSA-mrrh-fwg8-r2c3, CVE-2025-30066)](../references/index.md#gh-advisory-tj-actions).
[^gh-actions-secure-use]: [GitHub, Secure use reference](../references/index.md#gh-actions-secure-use), section Using third-party actions.
[^gh-workflow-lockfiles]: [GitHub Docs, Workflow dependency lockfiles](../references/index.md#gh-workflow-lockfiles).
[^gh-2026-10-14-workflow-lockfiles]: [GitHub Changelog, 2026-10-14](../references/index.md#gh-2026-10-14-workflow-lockfiles).
[^gh-2026-10-28-workflow-lockfiles]: [GitHub Changelog, 2026-10-28](../references/index.md#gh-2026-10-28-workflow-lockfiles).
[^gh-2025-08-15-sha-pinning-policy]: [GitHub Changelog, GitHub Actions policy now supports blocking and SHA pinning actions](../references/index.md#gh-2025-08-15-sha-pinning-policy).
[^gh-dependabot-options]: [GitHub Docs, Dependabot options reference](../references/index.md#gh-dependabot-options), option `groups`.
[^gh-lock-workflow-dependencies]: [GitHub Docs, Locking action dependencies in a repository's workflows](../references/index.md#gh-lock-workflow-dependencies).
[^gh-enforce-workflow-lockfiles]: [GitHub Docs, Enforcing lockfiles for action dependencies](../references/index.md#gh-enforce-workflow-lockfiles).
[^gh-workflow-execution-protections]: [GitHub Docs, Workflow execution protections](../references/index.md#gh-workflow-execution-protections).
[^gh-rest-actions-policies]: [GitHub Docs, REST API endpoints for GitHub Actions policies](../references/index.md#gh-rest-actions-policies).
[^gh-rest-actions-permissions]: [GitHub Docs, REST API endpoints for GitHub Actions permissions](../references/index.md#gh-rest-actions-permissions), field `sha_pinning_required`.
[^gh-actions-lock]: [GitHub, gh-actions-lock](../references/index.md#gh-actions-lock), README and `verify/README.md`.
[^gh-actions-lock-334]: [GitHub, gh-actions-lock issue #334, Support fully qualified refs for tags and branches that share a name](../references/index.md#gh-actions-lock-334).
[^gh-swa-issue-1828]: [Azure on GitHub, static-web-apps issue #1828, v1 is both a tag and a branch](../references/index.md#gh-swa-issue-1828).
[^gh-swa-deploy-action-self-hosted]: [Azure/static-web-apps-deploy, branch v1-self-hosted](../references/index.md#gh-swa-deploy-action-self-hosted), file `action.yml`.
