# Change workflow

| Field | Value |
|---|---|
| Status | Active |
| Owner | Solution Architect |
| Implements | [ADR 0002](../adr/0002-source-control-platform.md), [ADR 0003](../adr/0003-application-lifecycle-management.md), [ADR 0004](../adr/0004-ci-cd-platform.md), [ADR 0027](../adr/0027-agent-branches-and-local-folders.md) |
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

### Changes that deploy more than one part

One workflow, `deploy.yml`, deploys the parts of SignalLog to `prod` in a fixed order ([ADR 0023](../adr/0023-deployment-pipelines.md#one-run-in-order-revision-2)): first the resources and app settings (`iac.yml`, after a what-if and the owner's approval), then the code of the function apps (`functions.yml`), then the web UI (`web.yml`). It deploys only the parts that changed since their last deployment, and the summary of the run says which and why. The documentation site has its own workflow, `docs.yml`. Step 7 waits for the run of `deploy.yml`, and for `docs.yml` when the change touches the documentation.

- **Infrastructure and code go in one pull request.** The pipeline keeps the order: code that needs a new resource, a role, an app setting or an output of the stack is deployed only after the infrastructure has been approved and deployed. If the infrastructure fails or is rejected, the code waits as well.
- **A green run means that the function apps run.** `ci.yml` starts the worker of each published app before the merge, and `functions.yml` waits until the host of each app stays up after the deployment ([ADR 0023](../adr/0023-deployment-pipelines.md#start-check-revision-3)). If the second check fails, the broken package is already on `prod`: roll back as below. A new app setting whose value is computed in `main.bicep` needs a stand-in in `eng/github/function-apps.settings.psd1`, or `ci.yml` fails and says so.
- **Approve or reject soon.** A run that waits for the approval holds up every later deployment, also one of code alone.
- **A schema change reaches the parts one after another.** `contracts/schemas/**` belongs to all three parts. The old and the new code read the same messages for a while, so a schema only gains fields within a version ([ADR 0012](../adr/0012-message-contract-and-versioning.md)).
- **A change of `deploy.yml`, `functions.yml` or `web.yml` alone deploys nothing.** Try it out with a manual run.
- **By hand.** `gh workflow run deploy.yml --ref main -f part=all` deploys everything from the newest commit of `main`; `part` can also be `iac`, `functions` or `web`.
- **Rolling back.** `gh workflow run deploy.yml --ref main -f part=functions -f ref=<commit>` deploys a part from an earlier commit of `main`. The next push that deploys brings the part back to `main`, so merge the revert or the fix before anything else. Don't use **Re-run failed jobs** of an old run for this: it keeps the old plan and can put old code over newer code.

## 2. Work items

- The work item is created as soon as a change is agreed, before the first line of work. Its acceptance criteria are the checklist for steps 3, 7 and 8.
- The desired state of the backlog is code: `eng/azure-devops/boards.settings.psd1`. The entry for a new work item goes into the same pull request as the work; `Initialize-AzureBoards.ps1` finds the existing item by type and title and does not duplicate it. The title is therefore not renamed afterwards.
- A change that fits no existing Feature gets a new Feature first; a story is not attached to whatever Feature is at hand.
- Work items are closed only by hand. Neither an agent nor the GitHub integration closes them.

## 3. Linking pull requests to work items

- A link from a pull request to a work item is created only by `AB#<id>` in the pull request **description** or in a commit message; `AB#` in the pull request title or in a comment creates no link.[^ms-boards-link-github] The title keeps `AB#<id>` as well, because the CI title check requires it and the squash commit takes the title.
- The description ends with `Resolved AB#<id>`. A state name before `AB#` moves the work item to that state when the pull request is merged into `main`.[^ms-boards-link-github] Resolved is the state that the work item has from step 4 on, so the keyword only makes good a move that was forgotten.
- No other keyword precedes `AB#`: not `Closed` or `Done`, which would bypass step 9, and not `fix`, `fixes` or `fixed`, which leave the choice of the state to Azure Boards.
- The keyword is not relied on: in AB#99 it did not move the work item. Whoever opens the pull request moves the work item to Resolved and checks it.
- After the merge, the integration links the merge commit to the work item by itself.[^ms-boards-link-github-merge]

## 4. Pull request description

The description answers three questions: how it was before, how it is after, and how the change does it. The [pull request template](https://github.com/AlexeyGane/signallog/blob/main/.github/pull_request_template.md) carries these sections:

```markdown
## Before

<what was missing or wrong, as a user or a developer saw it>

## After

<what is different now, in the same terms>

## How

- **<file or area>**: <what changed and why, one line>.

Deployment: <what the merge deploys, and in what order>

Checks: <what was run, with the result; a link to the evidence comment in the work item>

Not checked: <what was not, and when it will be>

Resolved AB#<id>
```

The acceptance criteria stay in the work item, and its evidence comment answers them one by one; the description doesn't copy them.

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

## 6. Where a change is made

Every change is made on the branch of its story ([ADR 0027](../adr/0027-agent-branches-and-local-folders.md)). An agent writes only to that branch on GitHub: it commits, pushes and opens the pull request from its own environment, and never writes to a folder on the owner's machine. The owner fetches the branch when he wants to run, debug or edit the change; his edits reach the agent as commits on the same branch.

### Rules of a story branch

- **One story, one branch**, named as the [branching standard](branching-and-release.md#2-branches) says. A second task that comes up gets its own work item and its own branch.
- **One local folder.** The owner keeps one working copy, `D:\src\SignalLog`, and switches between the branches of stories in it.
- **Clean before a switch.** Git takes uncommitted changes along to the other branch when nothing conflicts,[^git-switch] and they can then end up in a commit of the wrong story. Commit unfinished work to its own branch as `wip: <what it is>` instead of a stash. The squash merge keeps such commits out of `main`. A stash is for minutes, not for leaving a story.
- **Never rewrite a published branch.** No force push and no rebase, by the agent or the owner: the other may have the branch checked out.
- **Pull before editing.** The agent may have pushed since the branch was last checked out.
- **Settings outside git only gain keys.** `local.settings.json` and `.env` stay from the previous branch. A key that a branch needs goes into the example files in the same pull request.

### Switching to a branch

In Visual Studio:

1. Stop debugging (**Debug** > **Stop Debugging**, Shift+F5). While Vite runs, `npm ci` cannot replace the files it holds.
2. Open **View** > **Git Changes**. If there are changes, commit them with a `wip:` message (**Commit All**).
3. Select **Fetch**, then choose the branch in the branch list at the top of the window; a branch that is not local yet is under **remotes/origin**.
4. Select **Pull** if the branch was already local.
5. Check the name of the branch in the status bar, then press F5.

In VS Code: stop debugging, commit in **Source Control** (Ctrl+Shift+G), and choose the branch by selecting the branch name in the status bar.

<a id="post-checkout-hook"></a>

### The post-checkout hook

[`eng/git-hooks/post-checkout`](https://github.com/AlexeyGane/signallog/blob/main/eng/git-hooks/post-checkout) makes two silent errors visible at the switch: edits that came along from the previous branch, and packages of the previous branch. Git runs it after a switch of branches.[^git-githooks] It:

1. prints `Now on:` and the branch;
2. prints a warning in red and the list of files if the working copy has uncommitted changes. The switch has already happened: go back, commit the changes there, and switch again;
3. runs `npm ci` in `src/SignalLog.Web` if its `package-lock.json` differs between the two commits;
4. runs `dotnet restore` if `Directory.Packages.props`, `Directory.Build.props`, `global.json` or a project file differs.

Enable it once per clone:

```powershell
Set-Location -LiteralPath 'D:\src\SignalLog'
git config core.hooksPath eng/git-hooks
```

`core.hooksPath` replaces `.git/hooks`, so a hook kept there no longer runs.

Limits:

- **A pull or merge does not run it.** Git has another hook for that.[^git-githooks] After a pull that changes `package-lock.json`, run `npm ci` in `src/SignalLog.Web`.
- **A branch without the file has no hook.** The path is inside the working copy, so on a branch that started before the hook reached `main`, git finds no hook and prints nothing. Merge `origin/main` into such a branch.
- **A new clone or worktree gets no packages from it.** There is no previous commit to compare with; the hook prints `fatal: bad object` and does no harm. Run `npm ci` and `dotnet restore` by hand there.
- **It does not stop a switch**, and it does not touch `bin` and `obj`, which the build before F5 updates.
- **Its output in an IDE is easy to miss.** In Visual Studio it is in **View** > **Output**, source **Source Control - Git** (tried on 2026-12-22; the documentation of Visual Studio does not say it). In VS Code, look at **View** > **Output**, source **Git**, which has not been tried. `git switch` in a terminal always shows it.

### Merging main into a branch

When `main` has moved on, the agent merges `origin/main` into the branch of its story and pushes; the checks run again. It resolves a conflict itself only when there is one right answer that needs no judgement: a generated file is generated again, or both new rows of a list are kept. A conflict that changes the meaning of code or text goes to the owner, with step-by-step instructions that name the branch, the files and the lines to choose. The job `build` of `ci.yml` fails while a file still holds a conflict marker of Git.[^git-gitattributes]

Two open stories should not change the same file. When they must, the second one merges `origin/main` after the first is merged.

### Checks before the pull request

The agent runs the checks of `ci.yml` and `docs.yml` that concern the change and that its environment allows. The evidence comment names what was checked and what was not. `ci.yml` runs on every pull request, whatever the agent has checked.

Steps that need the owner's machine, such as the emulators, debugging or the approval of the infrastructure in `deploy.yml`, stay with the owner. He gets complete instructions for them: every step, every command in full, and how to see that it worked.

### The change scripts

Until 2026-12-22, changes were written into the owner's working copy and published by scripts built on [`eng/scripts/SignalLog.Change.psm1`](https://github.com/AlexeyGane/signallog/blob/main/eng/scripts/SignalLog.Change.psm1). New changes do not use them. The module and its [tests](https://github.com/AlexeyGane/signallog/tree/main/eng/scripts/tests) stay in the repository until a separate change reduces it to the parts that are still useful, such as `Invoke-SolutionCheck`, which runs the build job of `ci.yml` on the owner's machine. The earlier description of the scripts is in the [history of this page](https://github.com/AlexeyGane/signallog/blob/e5f2fa4bf19985417d6503e6c0494f031f0a2b1e/docs/standards/change-workflow.md#6-change-script).

### Debugging beside a long script

Some scripts run for many minutes, for example one that waits for a deployment. Run such a script in a plain `pwsh` terminal of VS Code (the **+** button of the terminal panel), not with F5. F5 runs a script in the terminal of the PowerShell extension, which belongs to the debugger of the window; a second F5 there does not run beside the first script.

`.vscode/launch.json` has three PowerShell configurations; pick one in the Run and Debug view, and F5 uses it from then on:[^ms-powershell-vscode]

- **PowerShell: Current File** runs the active file in the terminal of the extension, as F5 does without a configuration.
- **PowerShell: Current File in a new process** runs it in a temporary extension terminal of its own (`createTemporaryIntegratedConsole`), so it can be debugged while the main extension terminal is busy. The extension keeps one temporary terminal at a time,[^gh-vscode-powershell-5208] and it runs only a saved file there: save a script before you debug it this way.
- **PowerShell: Attach to a pwsh process** attaches the debugger to a script started in another terminal; `Wait-Debugger` in the script stops it until the debugger is attached.[^ms-functions-debug-powershell] VS Code lists every `pwsh` process by its process ID: run `$PID` in the terminal of the script to know which one to pick. The configuration attaches to runspace 1, the one that runs what is typed into that terminal.

Personal VS Code settings, such as the default Azure Functions project (`azureFunctions.projectSubpath`) that the Azure Functions extension asks for when it finds several function apps, go into `.vscode/settings.json`, which Git ignores.

## 7. Safeguards

| Check | Protects against | When it fires |
|---|---|---|
| No work item, or not Active | Work without an agreed goal and acceptance criteria | Create the work item first, then prepare the change |
| The hook warns in red after a switch | An edit of one story committed to the branch of another | Go back to the previous branch, commit the edit there as `wip:`, switch again |
| The hook installs packages after a switch | F5 with the packages of the previous branch | If `npm ci` fails because a file is in use, stop debugging and run it again |
| `main` has moved on | An untested combination | The agent merges `origin/main` into the branch; the checks run again |
| No evidence comment before the pull request | A pull request with nothing checkable behind it | Write the comment first |
| GitHub does not show a commit of the agent as **Verified** | Commits without a verifiable author | Find out why the signature is missing before the review |
| Red CI check | Merging something broken | Fix in the same branch |
| A function app does not start after a deployment | A green deployment of an app that is down | Roll back with a manual run of `deploy.yml` ([section 1](#deployment-order)), then fix |
| A review thread still open | Merging a file nobody read | Read the file and resolve its thread; a push that changes a reviewed file opens a new one |
| Result check fails after deployment | "Merged" taken for "works" | Wait for the Pages CDN and check by hand; the work item stays open |

Two rules hold by the split of roles rather than by a check:

- No agent writes to a folder on the owner's machine or runs a git command there that writes.
- The owner's credentials (`az login`, his signing key, `gh auth`) stay on his machine. An agent signs its commits with the key of its own environment, and changes a work item in a browser session that the owner has signed in to.

[^ms-boards-link-github]: [Microsoft Learn, Link GitHub commits, pull requests, branches, and issues to work items](../references/index.md#ms-boards-link-github), section "Use AB# to link from GitHub to Azure Boards work items".
[^ms-boards-link-github-merge]: [Microsoft Learn, Link GitHub commits, pull requests, branches, and issues to work items](../references/index.md#ms-boards-link-github), section "Automatic link updates".
[^pope-2008]: [T. Pope, A Note About Git Commit Messages](../references/index.md#pope-2008).
[^ms-powershell-vscode]: [Microsoft Learn, Using Visual Studio Code for PowerShell Development](../references/index.md#ms-powershell-vscode), section "Workspace debugging".
[^gh-vscode-powershell-5208]: [PowerShell/vscode-powershell, pull request #5208, changed files](../references/index.md#gh-vscode-powershell-5208), `src/session.ts`.
[^ms-functions-debug-powershell]: [Microsoft Learn, Debug PowerShell Azure Functions locally](../references/index.md#ms-functions-debug-powershell), section "Set the attach point".
[^git-switch]: [Git, git-switch](../references/index.md#git-switch), section Description.
[^git-githooks]: [Git, githooks](../references/index.md#git-githooks), sections post-checkout and post-merge.
[^git-gitattributes]: [Git, gitattributes](../references/index.md#git-gitattributes), section conflict-marker-size.
