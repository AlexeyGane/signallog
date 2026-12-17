# 0004 — CI/CD platform

| Field | Value |
|---|---|
| Status | Accepted 2026-11-05 (revision of original ADR-004) |
| Date | 2026-10-18 |
| Deciders | Solution Architect, Key Developer *(one person, see README)* |
| Supersedes | ADR-004 (original one-line version) |
| Related | [0002](0002-source-control-platform.md), [0005](0005-identity-and-access.md), [0016](0016-environments-and-infrastructure-as-code.md) |
| Traces to | NFR-SEC-03 (supply chain), NFR-DEL-01 (automated, repeatable deployment) |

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
| `ci.yml` | pull request, push to `main` | restore, build with analyzers (banned-API rule `RS0030` as error, [0012](0012-message-contract-and-versioning.md), [0017](0017-time-and-timezones.md)), unit tests, coverage gate, `dotnet format --verify-no-changes`, PR title lint ([Conventional Commits](../standards/concepts-and-sources.md#conventional-commits) + `AB#`) |
| `iac.yml` | changes under `infra/` | Bicep lint, `what-if` on PR, deploy on `main` ([0016](0016-environments-and-infrastructure-as-code.md)); until then a manual run that checks the Azure sign-in ([0016, GitHub Actions identity](0016-environments-and-infrastructure-as-code.md#github-actions-identity-revision-2)) |
| `deploy.yml` | push to `main`, manual for prod | build artefacts once, deploy to dev, then prod behind a GitHub Environment with required approval |
| `docs.yml` | changes under `docs/`, `zensical.toml`, `eng/docs/` | `zensical build --strict`, publish to GitHub Pages ([0020](0020-documentation-site.md), which superseded 0001 on 2026-11-05) |
| `codeql.yml` | schedule, pull request | CodeQL analysis for C# |

### Authentication to Azure

GitHub Actions authenticates with **[OpenID Connect](../standards/concepts-and-sources.md#oauth) workload identity federation** to a dedicated **user-assigned managed identity** per environment (`id-signallog-github-<env>`, declared in Bicep, [0016](0016-environments-and-infrastructure-as-code.md)), scoped by federated credential to the repository and GitHub Environment, and by the environment's deployment branch policy to `main`. No client secret is stored in GitHub ([0005](0005-identity-and-access.md)). How the identity is deployed and why it lives in a resource group of its own: [0016, GitHub Actions identity](0016-environments-and-infrastructure-as-code.md#github-actions-identity-revision-2).

A managed identity is chosen over an Entra ID app registration (decided 2026-11-05): it is an Azure resource that is created, role-assigned and removed with the environment's Bicep, needs no permission to register applications in the directory, and supports federated credentials for GitHub Actions.[^ms-uami-github-trust] An app registration remains the fallback if a scenario needs a multi-tenant application.

### Action pinning

Every action, including first-party `actions/*`, is referenced by its **full-length commit SHA** with the release in a trailing comment:

```yaml
- uses: actions/checkout@fbc6f3992d24b796d5a048ff273f7fcc4a7b6c09 # v5.1.0
```

- A tag such as `@v5` is a movable pointer: the maintainer moves it to each new release, and an attacker who compromises the action's repository can move it to malicious code (the `tj-actions/changed-files` incident, CVE-2025-30066, March 2025, printed runner secrets to public logs this way)[^gh-advisory-tj-actions]. A commit SHA identifies content and cannot be moved; GitHub's secure use reference recommends pinning to a full-length commit SHA[^gh-actions-secure-use]. Since 2026-10-14 the same page names workflow dependency lockfiles (public preview since 2026-10-14, generally available since 2026-10-28)[^gh-2026-10-28-workflow-lockfiles][^gh-2026-10-14-workflow-lockfiles][^gh-workflow-lockfiles] as the stronger option that supersedes per-file SHA pinning; see *More Information*.
- Updates arrive as Dependabot pull requests (`github-actions` ecosystem, weekly, prefix `ci(deps)`), which change the SHA and the version comment together. A major-version upgrade is a separate, reviewed pull request.
- Steps that must run the same version move together. The `init` and `analyze` steps of `github/codeql-action` refuse to run at different versions ("All steps in a workflow that use `github/codeql-action` must use the same version", seen in pull requests #33 and #34 on 2026-11-13, when Dependabot updated each step in its own pull request), so `.github/dependabot.yml` puts them in one Dependabot group[^gh-dependabot-options], `codeql-action`, and a Pester test fails when two steps of one action point at different commits.
- The repository's *Allowed actions and reusable workflows* policy has **Require actions to be pinned to a full-length commit SHA** enabled, so a workflow that references a tag or branch fails.[^gh-2025-08-15-sha-pinning-policy]
- The SHA is taken from the action's own repository (`git ls-remote --tags https://github.com/<owner>/<repo>`), never from a fork.

### Consequences

- Good, because fork pull requests run only on ephemeral GitHub-hosted machines.
- Good, because there are no cloud secrets to rotate or leak.
- Bad, because GitHub-hosted runners cannot reach private endpoints; deployments rely on the public management plane, and data-plane steps (e.g. database migrations) run from inside Azure (a deployment-time Function or a migration bundle executed by the app on startup).

### Confirmation

- Repository settings: no self-hosted runners registered; "Require approval for fork pull request workflows" enabled.
- No secrets of type client secret in repository or environment secrets.
- Repository Actions policy: "Require actions to be pinned to a full-length commit SHA" enabled; every `uses:` line in `.github/workflows` references a 40-character SHA.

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

- Review trigger: workflow dependency lockfiles reach general availability. Then decide whether the lockfile replaces SHA pinning in workflow files; until then, SHA pinning stays.

[^gh-self-hosted-runners]: [GitHub Docs, Adding self-hosted runners](../references/index.md#gh-self-hosted-runners).
[^ms-uami-github-trust]: [Microsoft Learn, Configure a user-assigned managed identity to trust an external identity provider](../references/index.md#ms-uami-github-trust), section GitHub Actions deploying Azure resources.
[^gh-advisory-tj-actions]: [GitHub Advisory Database, tj-actions changed-files through 45.0.7 allows remote attackers to discover secrets by reading actions logs (GHSA-mrrh-fwg8-r2c3, CVE-2025-30066)](../references/index.md#gh-advisory-tj-actions).
[^gh-actions-secure-use]: [GitHub, Secure use reference](../references/index.md#gh-actions-secure-use), section Using third-party actions.
[^gh-workflow-lockfiles]: [GitHub Docs, Workflow dependency lockfiles](../references/index.md#gh-workflow-lockfiles).
[^gh-2026-10-14-workflow-lockfiles]: [GitHub Changelog, 2026-10-14](../references/index.md#gh-2026-10-14-workflow-lockfiles).
[^gh-2026-10-28-workflow-lockfiles]: [GitHub Changelog, 2026-10-28](../references/index.md#gh-2026-10-28-workflow-lockfiles).
[^gh-2025-08-15-sha-pinning-policy]: [GitHub Changelog, GitHub Actions policy now supports blocking and SHA pinning actions](../references/index.md#gh-2025-08-15-sha-pinning-policy).
[^gh-dependabot-options]: [GitHub Docs, Dependabot options reference](../references/index.md#gh-dependabot-options), option `groups`.
