# Change workflow

| Field | Value |
|---|---|
| Status | Active |
| Owner | Solution Architect |
| Implements | [ADR 0002](../adr/0002-source-control-platform.md), [ADR 0003](../adr/0003-application-lifecycle-management.md), [ADR 0004](../adr/0004-ci-cd-platform.md) |
| Related | [Branching and release standard](branching-and-release.md) (branch names, commit format, releases), [Documentation standard](documentation.md) |

This standard describes how one change travels from an agreed idea to a closed work item. Branch names, commit format and releases are in the [branching and release standard](branching-and-release.md); this page adds what happens around them: the work item, the evidence, the review and the closure. It changes through a normal pull request without a new ADR.

## 1. Lifecycle

A change starts as a work item on the board **before** any work is done and ends when the owner closes it by hand. Automation prepares and checks; the owner makes the three decisions: the review, the merge and the closure.

```mermaid
flowchart TB
    S["1. Work item<br/>Active, acceptance criteria"] --> B["2. Implementation<br/>build, tests"]
    B --> E["3. Evidence<br/>in the work item"]
    E --> C{"4. Pull request:<br/>CI green?"}
    C -- no: fix in the same branch --> B
    C -- yes --> R["5. Review<br/>a resolved thread per file"]
    R --> M["6. Squash and merge"]
    M --> D["7. Deployment<br/>result checked"]
    D --> X["8. Result<br/>in the work item"]
    X --> Z["9. Close<br/>by hand"]
    classDef owner stroke-width:3px
    class R,M,Z owner
```

Steps 5, 6 and 9 (thick border) are the owner's; nothing automates them.

| Step | What happens | Work item state | Board column |
|---|---|---|---|
| 1. Work item | User Story (or Feature, when no existing Feature fits) with title, area, tags (ADR, NFR) and acceptance criteria | Active | In Progress |
| 2. Implementation | Code, documentation, tests; everything named in the acceptance criteria is checked | Active | In Progress |
| 3. Evidence | A comment in the work item's Discussion: for each criterion, how it was checked and what came out; screenshots as attachments | Active | In Progress |
| 4. Pull request | Branch and title carry the work item id; `AB#<id>` in the description; CI runs | Resolved | Review |
| 5. Review | The owner reads every file of the pull request and resolves the review thread the workflow opened for it (section 5) | Resolved | Review |
| 6. Merge | The owner presses **Squash and merge** | Resolved | Review |
| 7. Deployment | The workflow for the merge commit runs; the published result is checked against the acceptance criteria | Resolved | Review |
| 8. Result | A second comment: pull request, merge commit, deployment run, result checks | Resolved | Review |
| 9. Close | The owner moves the work item to Closed when satisfied | Closed | Done |

A red check sends the work back to the same branch; the evidence is updated with the fix.

<a id="deployment-order"></a>

### Changes that deploy in more than one workflow

Each part of SignalLog reaches `prod` through its own workflow ([ADR 0023](../adr/0023-deployment-pipelines.md)): the resources and app settings through `iac.yml`, after a what-if and the owner's approval; the code of the function apps through `functions.yml` and the web UI through `web.yml`, without an approval; the documentation site through `docs.yml`. Step 7 waits for the workflow of the part that the change deploys.

- **Infrastructure first.** When new code needs a resource, a role or an app setting that `prod` does not have yet, the change is two pull requests. The first changes the template and is deployed and approved; the second brings the code, which then finds what it needs. Code that reaches `prod` first fails there until the infrastructure follows and `functions.yml` runs again.
- **A schema change reaches the parts at different times.** `contracts/schemas/**` starts `iac.yml`, `functions.yml` and `web.yml`. The old and the new code read the same messages for a while, so a schema only gains fields within a version ([ADR 0012](../adr/0012-message-contract-and-versioning.md)).
- **A change of `functions.yml` or `web.yml` alone deploys nothing.** Run it by hand (`gh workflow run functions.yml --ref main`, `gh workflow run web.yml --ref main`) after the `iac.yml` run of the same merge has finished, so the two never deploy at once.
- **Rolling back code.** Run the last good run of `functions.yml` or `web.yml` again, or revert the commit; Flex Consumption keeps no earlier package. `version.json` of the site names the commit that it serves.

## 2. Work items

- The work item is created as soon as a change is agreed, before the first line of work. Its acceptance criteria are the checklist for steps 3, 7 and 8.
- The desired state of the backlog is code: `eng/azure-devops/boards.settings.psd1`. The entry for a new work item goes into the same pull request as the work; `Initialize-AzureBoards.ps1` finds the existing item by type and title and does not duplicate it. The title is therefore not renamed afterwards.
- A change that fits no existing Feature gets a new Feature first; a story is not attached to whatever Feature is at hand.
- Work items are closed only by hand. Neither the scripts nor the GitHub integration close them.

## 3. Linking pull requests to work items

- A link from a pull request to a work item is created only by `AB#<id>` in the pull request **description** or in a commit message; `AB#` in the pull request title or in a comment creates no link.[^ms-boards-link-github] The title keeps `AB#<id>` as well, because the CI title check requires it and the squash commit takes the title.
- No transition keyword precedes `AB#`: not `fix`, `fixes`, `fixed`, and no state or category name (`Resolved`, `Closed`, `Done`). Such a keyword moves the work item to another state on merge, which would bypass step 9.[^ms-boards-link-github]
- After the merge, the integration links the merge commit to the work item by itself.[^ms-boards-link-github-merge]

## 4. Pull request description

The description answers three questions: what changed, which acceptance criteria it meets, and how that was checked. The [pull request template](https://github.com/AlexeyGane/signallog/blob/main/.github/pull_request_template.md) carries these sections:

```markdown
## What

- **<file or area>**: <what changed and why, one line>.

Work item: AB#<id>

## Acceptance criteria

- [x] <criterion copied from the work item>

## Checks

- `<command>`: <result>.
- Evidence: <link to the evidence comment in the work item>.
```

A commit message body is wrapped at about 72 characters and its subject kept to about 50;[^pope-2008] the squash commit takes the pull request title as its subject.

## 5. Review gate: a resolved thread per file

A pull request is merged only after the owner has read every changed file. GitHub does not let authors approve their own pull requests, so the gate is built from two things GitHub enforces on its own, for every pull request, Dependabot's included ([ADR 0002, revision 3](../adr/0002-source-control-platform.md#review-gate-revision-3)):

- **A thread per file.** The workflow `review-threads` runs on every push to a pull request and opens a file-level review comment on each changed file: "Review this file as of `<commit>`, then resolve this conversation."
- **Every conversation resolved.** The ruleset `main-protection` requires conversation resolution before merging, and requires the check `review-threads` next to the CI checks `pr-title`, `build` and `web`. Until the check is green and every thread is resolved, the merge button stays disabled.

The owner reads a file on the **Files changed** tab and resolves its thread there or on **Conversation**. A later push re-opens the review only where it is needed:

| Since the file's thread was opened | The workflow |
|---|---|
| The file did not change | does nothing; a resolved thread stays resolved |
| The file changed and its thread is still open | replies in that thread: "Changed again in `<commit>`" |
| The file changed after its thread was resolved | opens a new thread: "Changed in `<commit>` after your review" |
| The file left the pull request | resolves its open thread with a note |

Each workflow comment carries a hidden marker with the git blob id of the file it asks to review, so the workflow compares content, not commits: a merge from `main`, a force push or a run that was skipped cannot leave a changed file without a thread, and a file whose content is back to what was reviewed still gets a new thread, because the latest review was of something else. Threads opened by people are never touched. Anyone with write access can resolve a thread, which in a single-owner repository is the owner: the gate guards against forgetting a file, not against deliberate bypass.

The workflow uses only its own `GITHUB_TOKEN` with `pull-requests: write`; there is no personal access token and no script on the owner's machine. The plan is made by [`eng/github/SignalLog.ReviewThreads.psm1`](https://github.com/AlexeyGane/signallog/blob/main/eng/github/SignalLog.ReviewThreads.psm1), tested with Pester in CI, and carried out by `eng/github/Update-ReviewThreads.ps1`.

The ruleset itself is kept as code in [`eng/github/repository.settings.psd1`](https://github.com/AlexeyGane/signallog/blob/main/eng/github/repository.settings.psd1); `./eng/github/Initialize-GitHubSettings.ps1 -Check` lists every difference between that file and GitHub without changing anything, and without `-Check` the script applies the file.

## 6. Change script

Every change is applied on the owner's machine by scripts that never merge and never close a work item; each is safe to run again, skipping steps already done. There are two ways to bring the files of a change in:

- **Branch mode** (the default): a start script makes the work item Active, updates `main` and creates the change branch from `origin/main`. The files of the change are then written straight into the working copy on that branch, where the owner can read them in the editor before anything is committed, and a publish script takes it from there.
- **Staging mode**: the files are prepared in a staging folder (`<staging>\tree`, with `.github` as `github`) and the publish script copies them in. It remains for files that cannot be written into the working copy directly, such as `.github`.

The publish script runs these steps:

1. **Work item.** The work item exists and is Active (step 1 is done before the change is prepared).
2. **Base.** Branch mode: the change branch is checked out and carries no commits beyond `origin/main`. Staging mode: the working copy is brought to the newest `main` (`Update-MainBranch`, see Two working copies below); files left by an interrupted run are restored only if they are byte-identical to the staged copies, and any other uncommitted change stops the script.
3. **Baseline.** Each file the change touches must have, on `main` (`origin/main` in branch mode), the git blob id the change was verified against; a new file must be absent.
4. **Files and evidence.** Branch mode: the working copy must hold exactly the files of the change, each hashing (`git hash-object`) to its verified blob id, and nothing else. A file the change deletes may be deleted only on disk or also in the index, as staging a deletion in Visual Studio or VS Code leaves it. Staging mode: the staged files are copied in. Then the evidence comment and screenshots go into the work item.
5. **Commit and pull request.** Added and changed files are staged with `git add` and deleted files with `git rm --cached` (`Add-ChangeFile`): `git add` stops on a path that is in neither the working copy nor the index. The staged blob ids are checked again, the commit is signed (an unsigned commit stops the script), pushed, and the pull request is created; the work item moves to Resolved. When a run finds its pull request already open, steps 2–5 are skipped, and the script first checks that the branch carries exactly the files of the change with their verified blob ids; any difference stops it before the CI wait.
6. **CI.** The script polls `gh pr checks` until every check, `review-threads` included, has finished. A run cancelled by a newer run of the same check does not count: the Azure Boards app edits the pull request description right after it is created, which starts a new run and cancels the first. A red check stops the script.
7. **Review.** The pull request opens in the browser; the script reports how many review threads are still open (section 5).
8. **Merge.** The owner merges; the script waits for the pull request to be `MERGED` and stops if it is closed unmerged.
9. **Deployment and result.** The script waits until the workflow run for the merge commit appears, then watches it to the end; the published result is checked against the acceptance criteria; the result comment goes into the work item.
10. **Clean-up.** The staging folder (in branch mode it holds only the scripts and the screenshots) is removed.

Before the publish script commits anything, it usually runs `Invoke-SolutionCheck`: the build job of `ci.yml` on the owner's machine (restore, Release build with warnings as errors, tests, format check, banned API fitness function, PowerShell tooling tests), with the result in the evidence. The build runs with `--disable-build-servers`, so no MSBuild or compiler process stays behind holding build output locked.

### Two working copies

Two changes can run at the same time in two working copies of one repository, made with `git worktree` and sharing one `.git` folder. Each copy has its own change scripts, its own staging folder and one change at a time.

- **One copy owns `main`.** Git checks out a branch in one worktree only. Between changes, `Update-MainBranch` fetches `origin/main`; the copy that has `main` switches to it and pulls, and the other copy switches to `origin/main` with a detached HEAD. Either way a new change branch starts from `origin/main`.
- **No shared files.** Two open changes must not touch the same file. If they do, the second one waits for the first to be merged and is rebuilt on the new `main`. Step 3 (baseline) stops a change whose files `main` has changed since they were verified, so a missed overlap cannot overwrite the other change.
- **Locks.** Both copies write to the same `.git`. When two scripts fetch at the same moment, one can fail on a lock file of a ref; the scripts are safe to run again.
- **Merge order.** If GitHub requires a branch to be up to date before merging, the second pull request is updated from `main` after the first one is merged, and its checks run again.

The second copy is created once from the first: `git worktree add <path> --detach origin/main`.

The tooling tests (Pester, `eng/scripts/tests` and `eng/github/tests`) always run in a new `pwsh` process without the profile (`Invoke-ToolingTest`). Change scripts run one after another in the same session, and what an earlier script loaded stays there: a module imported inside a `Precheck` becomes a nested module of `SignalLog.Change`, and a test that mocks that module then finds two copies of it ("Multiple script or manifest modules named ... are currently loaded"). In a new process the result depends only on the files. A change in staging mode tests a copy of the working copy with the staged files applied (`Copy-ChangeTestTree`, in `<staging>/build`), so the tests see the change before it is committed.

The steps live in one PowerShell module, [`eng/scripts/SignalLog.Change.psm1`](https://github.com/AlexeyGane/signallog/blob/main/eng/scripts/SignalLog.Change.psm1), tested with Pester in CI ([tests](https://github.com/AlexeyGane/signallog/tree/main/eng/scripts/tests)). A change script holds only what is specific to the change: the work item, the branch and title, the files with their blob ids, the evidence, the texts of the commit and the pull request, and the result checks. In branch mode the start script holds the work item and the branch:

```powershell
Import-Module ./eng/scripts/SignalLog.Change.psm1
Initialize-ChangeContext -Staging 'D:\src\_staging\example' | Out-Null
Start-Change @{
    StoryItem   = @{ Type = 'User Story'; Title = 'Example change'; Area = 'Platform'; AcceptanceCriteria = '...' }
    FeatureItem = @{ Type = 'Feature'; Title = 'Documentation site'; Area = 'Platform' }
    EpicId      = 1
    Branch      = 'docs/AB{id}-example'
}
```

and the publish script the rest:

```powershell
Import-Module ./eng/scripts/SignalLog.Change.psm1
Initialize-ChangeContext -Staging 'D:\src\_staging\example' | Out-Null
Invoke-Change @{
    Story           = 42
    FromWorkingTree = $true
    Branch          = 'docs/AB{id}-example'
    Title           = 'docs(domain): example change AB#{id}'
    Files           = [ordered]@{ 'docs/domain/glossary.md' = @('<blob before>', '<blob after>') }
    Evidence        = @{ Items = '<li><b>Criterion:</b> how it was checked.</li>'; Images = @('page.png') }
    CommitBody      = 'Why the change was made, wrapped at about 72 characters.'
    PrBody          = "## What`n`n- ...`n`nWork item: AB#{id}`n`n## Acceptance criteria`n`n- [x] ...`n`n## Checks`n`n- Evidence: {evidence}"
    Published       = 'https://alexeygane.github.io/signallog/domain/glossary/'
    ResultChecks    = { [ordered]@{ 'page opens' = { (Invoke-WebRequest 'https://alexeygane.github.io/signallog/domain/glossary/').StatusCode -eq 200 } } }
}
```

`{id}` becomes the work item id and `{evidence}` the link to it. Without `FromWorkingTree` the files come from the staging folder (staging mode), and a change can name `StoryItem` (and `FeatureItem` with `EpicId`) instead of `Story` to find or create the work item in the same run. `Workflow` names the workflow that deploys the merge (default `docs.yml`; `$null` when nothing deploys).

### Debugging beside a long script

A publish script runs for many minutes while it waits for the checks, the merge and the deployment. Run it in a plain `pwsh` terminal of VS Code (the **+** button of the terminal panel), not with F5. F5 runs a script in the terminal of the PowerShell extension, which belongs to the debugger of the window; a second F5 there does not run beside the first script.

`.vscode/launch.json` has three PowerShell configurations; pick one in the Run and Debug view, and F5 uses it from then on:[^ms-powershell-vscode]

- **PowerShell: Current File** runs the active file in the terminal of the extension, as F5 does without a configuration.
- **PowerShell: Current File in a new process** runs it in a temporary extension terminal of its own (`createTemporaryIntegratedConsole`), so it can be debugged while the main extension terminal is busy. The extension keeps one temporary terminal at a time,[^gh-vscode-powershell-5208] and it runs only a saved file there: save a script before you debug it this way.
- **PowerShell: Attach to a pwsh process** attaches the debugger to a script started in another terminal; `Wait-Debugger` in the script stops it until the debugger is attached.[^ms-functions-debug-powershell] VS Code lists every `pwsh` process by its process ID: run `$PID` in the terminal of the script to know which one to pick. The configuration attaches to runspace 1, the one that runs what is typed into that terminal.

Personal VS Code settings, such as the default Azure Functions project (`azureFunctions.projectSubpath`) that the Azure Functions extension asks for when it finds several function apps, go into `.vscode/settings.json`, which Git ignores; a change script stops on any other file in the working copy (step 4).

## 7. Safeguards

| Check | Protects against | When it fires |
|---|---|---|
| No work item, or not Active | Work without an agreed goal and acceptance criteria | Create the work item first, then prepare the change |
| Blob id on `main` differs from the verified one | Overwriting someone else's change; an untested combination | Rebuild the change on the new `main` |
| Staged blob id differs after `git add` | A damaged copy or stray edits in the working tree | Stage the files again |
| Branch mode: another branch or a detached HEAD is checked out, the branch already has commits, or the working copy holds other files or other content than the change | Committing something nobody verified, or an edit made by hand in the editor that the evidence does not cover | Put the working copy right (or have the files written again) and run again |
| A run finds its pull request already open, but the branch carries other blobs or other files than the change | Merging an earlier version of the change while the staged files have moved on (AB#26: PR #29 was merged without the review follow-ups prepared after it was opened) | Do not merge; close the pull request and delete the branch, then run again, or put the difference into a new work item |
| No evidence comment before the pull request | A pull request with nothing checkable behind it | The script writes the comment before it pushes |
| Unsigned commit | Commits without a verifiable author | Check `gpg.format`, `user.signingkey`, `gpg.ssh.allowedSignersFile` |
| Red CI check | Merging something broken | Fix in the same branch and run the script again |
| A review thread still open | Merging a file nobody read | Read the file and resolve its thread; a push that changes a reviewed file opens a new one |
| Azure DevOps token expires while the script waits for the merge | Evidence or result comments failing hours into a run | The module takes a new token when the old one is 30 minutes old, and once more if Azure DevOps answers with a sign-in page instead of JSON |
| Result check fails after deployment | "Merged" taken for "works" | Wait for the Pages CDN and check by hand; the work item stays open |

Two rules hold by the split of roles rather than by the script: nothing outside the owner's machine runs git commands that write to the owner's working copy, and credentials (`az login`, the signing key, `gh auth`) exist only on the owner's machine.

[^ms-boards-link-github]: [Microsoft Learn, Link GitHub commits, pull requests, branches, and issues to work items](../references/index.md#ms-boards-link-github), section "Use AB# to link from GitHub to Azure Boards work items".
[^ms-boards-link-github-merge]: [Microsoft Learn, Link GitHub commits, pull requests, branches, and issues to work items](../references/index.md#ms-boards-link-github), section "Automatic link updates".
[^pope-2008]: [T. Pope, A Note About Git Commit Messages](../references/index.md#pope-2008).
[^ms-powershell-vscode]: [Microsoft Learn, Using Visual Studio Code for PowerShell Development](../references/index.md#ms-powershell-vscode), section "Workspace debugging".
[^gh-vscode-powershell-5208]: [PowerShell/vscode-powershell, pull request #5208, changed files](../references/index.md#gh-vscode-powershell-5208), `src/session.ts`.
[^ms-functions-debug-powershell]: [Microsoft Learn, Debug PowerShell Azure Functions locally](../references/index.md#ms-functions-debug-powershell), section "Set the attach point".
