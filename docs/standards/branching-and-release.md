# Branching and release standard

| Field | Value |
|---|---|
| Status | Active |
| Owner | Solution Architect |
| Implements | [ADR 0002](../adr/0002-source-control-platform.md), [ADR 0003](../adr/0003-application-lifecycle-management.md), [ADR 0004](../adr/0004-ci-cd-platform.md) |
| Related | [Change workflow](change-workflow.md) (work item, evidence, review gate, closure), [ADR 0013](../adr/0013-adapter-control-plane.md) (feature flags via App Configuration), [ADR 0016](../adr/0016-environments-and-infrastructure-as-code.md) (environments) |

This standard describes **how** code moves from a work item to production. The decision **that** SignalLog uses trunk-based development is recorded in ADR 0002; this document is the operating procedure and can change through a normal pull request without a new ADR.

## 1. Model: [trunk-based development](concepts-and-sources.md#trunk-based-development)

- `main` is the only long-lived branch. It is always releasable.
- All changes reach `main` through short-lived branches and pull requests.
- There are no `develop`, `release/*`, `hotfix/*` or environment branches (`dev`, `staging`, `prod`).

### Why not the alternatives

| Strategy | Why not for SignalLog |
|---|---|
| GitFlow | Built for products with several supported versions in parallel. SignalLog is a continuously delivered service with one running version; `develop` and `release/*` would add merge overhead and delay without benefit. The author of GitFlow added a note in 2020 recommending simpler workflows such as GitHub Flow for continuously delivered software. |
| Environment branches | Environments drift apart, and the build deployed to production is not the build that was tested. Environments are promoted by the pipeline instead (section 5). |
| Long-lived feature branches | Integration cost grows with branch age. Unfinished work is hidden behind feature flags instead (section 4). |

```mermaid
gitGraph
  commit id: "chore: initial repo"
  branch feature/AB12-replay-adapter
  commit id: "wip"
  commit id: "tests"
  checkout main
  merge feature/AB12-replay-adapter id: "feat(adapters): replay adapter AB#12" type: HIGHLIGHT
  branch fix/AB15-dst-session
  commit id: "fix"
  checkout main
  merge fix/AB15-dst-session id: "fix(domain): DST session boundary AB#15" type: HIGHLIGHT
  commit id: "v0.1.0" tag: "v0.1.0"
```

## 2. Branches

| Rule | Value |
|---|---|
| Scope | One branch per Azure Boards User Story or Bug |
| Name | `<type>/AB<id>-short-kebab-description` |
| Types | `feature`, `fix`, `refactor`, `docs`, `chore`, `ci`, `test` |
| Base | Always `main` |
| Lifetime | Target ≤ 1 working day, hard limit 2 working days |
| Sync | Merge `origin/main` into the branch before the merge; no rebase or force push of a published branch ([change workflow, section 6](change-workflow.md#6-where-a-change-is-made)) |

Examples: `feature/AB12-replay-adapter`, `fix/AB15-dst-session-boundary`, `docs/AB20-nfr-catalogue`.

A branch that cannot be merged within two days signals that the story is too large. Split the story on the board; do not extend the branch.

## 3. Commits and pull requests

- **Merge method:** squash merge only (enforced by repository settings and the `main-protection` ruleset).
- **PR title** becomes the single commit on `main`, so it must follow Conventional Commits[^conventional-commits-1-0-0] and reference the work item:

  ```text
  <type>(<scope>): <summary> AB#<id>
  ```

  Examples: `feat(adapters): add replay adapter AB#12`, `fix(domain): handle DST fall-back in session check AB#15`.
- **PR description** ends with `Resolved AB#<id>`: only the description or a commit message links the pull request to the work item, and no keyword that closes the work item (`Closed`, `Done`) precedes it ([change workflow, section 3](change-workflow.md#3-linking-pull-requests-to-work-items)).
- **Scopes** follow the solution layout: `adapters`, `ingress`, `ingestion`, `api`, `web`, `domain`, `contracts`, `infra`, `docs`, `ci`.
- **Breaking changes** to the message contract or public API use `!` (`feat(contracts)!: ...`) and require a contract-version decision ([ADR 0012](../adr/0012-message-contract-and-versioning.md)).
- **Commits inside a branch** may be informal (`wip`, `fix typo`); they are squashed away.
- **Review:** the PR template's self-review checklist is mandatory; required status checks must pass (ADR 0002 explains why approvals are set to 0 in a solo project). Every changed file gets a review thread, resolved by the owner before the merge ([review gate](change-workflow.md#5-review-gate-a-resolved-thread-per-file)).
- **After merge** the head branch is deleted automatically.

## 4. Unfinished work: feature flags

Work that cannot be completed within the branch lifetime is merged **disabled**, not kept on a branch.

- Flags live in Azure App Configuration (free tier, already part of [ADR 0013](../adr/0013-adapter-control-plane.md)) and are read through `Microsoft.FeatureManagement`.
- Naming: `<area>:<feature>:enabled`, for example `adapters:eex-live:enabled`.
- Every flag has an owner work item and is removed after the feature is fully enabled; a flag older than one release is a tech-debt item on the board.

## 5. Environments and promotion

- Each merge to `main` builds **one set of artefacts**.
- The same artefacts deploy automatically to `dev`, then to `prod` after manual approval on the GitHub Environment `prod` ([ADR 0004](../adr/0004-ci-cd-platform.md)).
- Infrastructure changes follow the same path, with `what-if` output reviewed in the PR ([ADR 0016](../adr/0016-environments-and-infrastructure-as-code.md)).

## 6. Versioning and releases

- Semantic Versioning:[^semver-2-0-0] tags are `vMAJOR.MINOR.PATCH`, the semantic version with the usual `v` prefix, which is not itself part of the version. The project stays on `0.x`, the major version zero that the specification reserves for initial development, until the first employer-facing demo, which becomes `v1.0.0`.
- A release is an annotated tag on a commit of `main` plus a GitHub Release.
- Release notes are generated from Conventional Commits: `feat` → Features, `fix` → Bug Fixes, `!` → Breaking Changes.
- Version bump rule: `feat` → MINOR, `fix`/`perf` → PATCH, breaking change → MAJOR, as Conventional Commits maps them;[^conventional-commits-1-0-0-semver] `perf` → PATCH and a breaking change → MINOR while on `0.x` are this project's choices.
- The traceability chain from [ADR 0003](../adr/0003-application-lifecycle-management.md) closes at the release: User Story → PR → commit on `main` → tag → deployment.

## 7. Hotfixes and rollback

- **Fix forward:** a production defect is fixed by a normal short-lived `fix/AB<id>-...` branch and PR, deployed by the regular pipeline.
- **Rollback:** run `deploy.yml` by hand with the earlier commit or tag as `ref` ([change workflow](change-workflow.md#deployment-order)). Do not revert history on `main` to roll back an environment.
- If a fix must bypass `dev`, the reason is recorded on the Bug work item.

## 8. Exceptions

| Case | Rule |
|---|---|
| Dependabot branches (`dependabot/...`) | Same flow; the PR-title check exempts the `dependabot[bot]` author from the `AB#` requirement. |
| Documentation and ADR changes | Same flow (`docs/` type). ADR status changes are reviewed like code. |
| Emergency change to repository settings or rulesets | Recorded as a Bug or Issue work item with the reason; no bypass actors are configured in the ruleset. |

## 9. Enforcement

The ruleset and the repository settings are kept as code in [`eng/github/repository.settings.psd1`](https://github.com/AlexeyGane/signallog/blob/main/eng/github/repository.settings.psd1) and checked for drift with `eng/github/Initialize-GitHubSettings.ps1 -Check` ([ADR 0002, revision 2](../adr/0002-source-control-platform.md#ruleset-on-main-revision-2)).

| Rule | Enforced by |
|---|---|
| No direct pushes, no force pushes, no deletion of `main` | Ruleset `main-protection` |
| Linear history, squash only | Ruleset + repository merge settings |
| PR title format and `AB#` | Required check `pr-title` (`ci.yml`) |
| Build, analyzers, tests, format, fitness functions | Required check `build` (`ci.yml`) |
| Every changed file read before the merge | A review thread per file from the workflow `review-threads`, its required check, and the ruleset's conversation resolution ([change workflow](change-workflow.md#5-review-gate-a-resolved-thread-per-file)) |
| Work item, evidence, merge and closure by the owner | [Change workflow](change-workflow.md) |
| Branch name format | Not enforced automatically; checked in self-review |
| Branch age ≤ 2 days | Visible on the Scrumban board (story cycle time) |

[^conventional-commits-1-0-0]: [Conventional Commits 1.0.0](../references/index.md#conventional-commits-1-0-0), specification: `<type>[optional scope]: <description>`; `!` before the colon marks a breaking change.
[^semver-2-0-0]: [Semantic Versioning 2.0.0](../references/index.md#semver-2-0-0), rule 4 and the FAQ entry on the `v` prefix.
[^conventional-commits-1-0-0-semver]: [Conventional Commits 1.0.0](../references/index.md#conventional-commits-1-0-0), section on the relation to SemVer: `fix` → PATCH, `feat` → MINOR, a breaking change → MAJOR.
