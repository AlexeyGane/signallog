# 0027 — Where a change is made: agent branches on GitHub and one local folder per story

| Field | Value |
|---|---|
| Status | Accepted |
| Date | 2026-12-22 |
| Deciders | Solution Architect, Key Developer *(both roles held by one person — see README)* |
| Supersedes | — (removes the working-copy modes of the [change workflow](../standards/change-workflow.md), section 6) |
| Related | [0002](0002-source-control-platform.md), [0003](0003-application-lifecycle-management.md), [0023](0023-deployment-pipelines.md) |
| Traces to | NFR-GOV-01 (requirement-to-release traceability); Azure Boards Feature "Change workflow" |

"One local folder per story" in the title is the question that this ADR started from. The answer is one local folder for all stories, with a branch per story.

## Context and Problem Statement

AI agents prepare the changes of SignalLog; the owner reviews, runs and merges them. Until now an agent wrote files straight into the owner's working copy, and scripts on the owner's machine committed, pushed and opened the pull request. That mode needed many guard rules: compare the baseline of every file with `origin/main`, write CRLF line endings, never run `git status` from the agent, never ask for a command that replaces files while the owner has edits that the agent has not seen. In AB#96 a delivery script ran `git stash` in the owner's copy and hid his edits. Only two changes could run at once, one per working copy.

The questions are: **(1) where does an agent write a change, and (2) how does the owner get a story onto his machine to run, debug and edit it?**

## Decision Drivers

- D1 — Safety of the owner's edits: no action of an agent can overwrite or hide them.
- D2 — Parallel work: several stories in progress at once.
- D3 — Simplicity: few rules and scripts to remember and maintain.
- D4 — Cost: few agent steps per story, little disk space and setup.
- D5 — The owner keeps three decisions: the review, the merge and the closure ([change workflow, section 1](../standards/change-workflow.md#1-lifecycle)).
- D6 — One IDE, Visual Studio or VS Code: the owner switches between the branches of stories inside it, presses F5 and runs the solution of that branch.

## Considered Options

**Part 1 — where an agent writes**

1. The agent writes into the owner's working copy; scripts on the owner's machine commit and publish (the mode until now).
2. The agent writes to a branch on GitHub: commits, push and pull request come from the agent's own environment. The owner fetches the branch only when he wants to run, debug or edit it.

**Part 2 — local folders**

- A. A branch per story in one folder; the owner switches branches in the IDE.
- B. Worktrees inside the main working copy.
- C. A bare repository and sibling worktrees: one folder for the repository, one for `main`, one for each story.
- D. A separate full clone per story.

A hosted development environment per branch was not scored. The local platform needs Visual Studio and the Cosmos DB emulator for Windows, so it would have to be a hosted Windows machine, which does not fit the budget of [0000](0000-cost-optimization-strategy.md) in the author's assessment.

## Decision Outcome

**Chosen options:** Part 1, **option 2**, and Part 2, **option A**.

- **Part 1.** An agent writes only to the branch of its story on GitHub. It never writes to a folder on the owner's machine. This removes the cause of the guard rules (D1, D3) instead of adding another rule.
- **Part 2.** The owner has one folder, `D:\src\SignalLog`, and a branch per story in it. He switches branches and presses F5 in one IDE (D6). Nothing has to be migrated (D3, D4).
- **Move to option C** only when it is really needed: two stories must stay checked out on the owner's machine at the same time. Until then the bare repository and its worktrees are not set up.

### Weighted evaluation — Part 2

*Expert judgement (one assessor), not a measurement.*

The scores assume Part 1, option 2: no agent writes to a local folder, so a switch of branches can hide or move only the owner's own uncommitted edits.

| Criterion | Driver | Weight | Why this weight |
|---|---|---|---|
| Switch and F5 in one IDE | D6 | 35 | The owner's main way of working |
| Owner's edits safe | D1 | 25 | A lost edit costs work and trust (AB#96) |
| Stories in parallel | D2 | 15 | The owner keeps stories apart himself |
| Few moving parts | D3 | 15 | Every rule is a step that can go wrong |
| Disk and setup | D4 | 10 | Disk space is cheap; the setup happens once |

| Criterion | 1 | 3 | 5 |
|---|---|---|---|
| Switch and F5 | Another window or folder for each story | Switch in the IDE through a picker | Native switch of branches, the solution reloads in place |
| Edits safe | An agent or a script can hide edits | Only the owner's own switch or stash can hide or move them | Folders are independent by construction |
| Parallel | One story at a time, on GitHub and locally | Several checked out, with care | Any number checked out, each opens on its own |
| Moving parts | Many rules and a migration | Some of each | Nothing new |
| Disk and setup | Much disk space or a long setup | Moderate | Little |

| Criterion (weight) | A. Branches in one folder | B. Nested worktrees | C. Bare + siblings | D. Clone per story |
|---|---|---|---|---|
| Switch and F5 (35) | 5 | 4 | 4 | 3 |
| Edits safe (25) | 3 | 4 | 5 | 5 |
| Parallel (15) | 2 | 4 | 5 | 5 |
| Moving parts (15) | 5 | 2 | 3 | 4 |
| Disk and setup (10) | 5 | 4 | 4 | 2 |
| **Weighted score** | **4.05** | **3.70** | **4.25** | **3.85** |

Drivers not scored: D5, because every option leaves the review, the merge and the closure with the owner.

Sensitivity: **the chosen option A is not the one with the highest score.** C scores 0.20 more, and a plausible change of weights reverses the order: A wins when "Switch and F5" weighs more than about 46, or "Edits safe" less than about 17, with the other weights scaled in proportion. So the table does not decide ([method, step 4](README.md#weighted-evaluation-method)), and the outcome is argued from the drivers:

- C leads on "Edits safe" and "Parallel". The safety rules below cover the first: with a clean folder before every switch, A has nothing to hide or move. The second is not needed yet: the owner runs one story at a time, and stories in progress on GitHub don't need a local folder.
- C costs a migration before it gives anything. A can become C later without losing work, because the branches are the same.
- C dominates B, which scores no higher on any criterion. D would pass C only if "Few moving parts" outweighed "Switch and F5" and twice "Disk and setup" together, which contradicts D6.

### Consequences

- Good, because no agent writes to the owner's folder: the guard rules (baseline blobs, CRLF, no `git status`, no commands that replace files) are no longer needed.
- Good, because the number of stories in progress on GitHub no longer depends on the number of working copies.
- Good, because the mode has been tried on two stories. AB#99 (pull request #115) changed one documentation topic. AB#101 (pull request #117) changed code of the web UI and its tests. In both, the agent created the work item, the branch, a signed commit and the pull request, no script ran on the owner's machine, and the owner reviewed and merged on GitHub.
- Good, because AB#101 was also cheaper for each model request: about 264,000 tokens of context against about 355,000 in AB#100, which used the scripts. These are two different stories and one measurement of each, so the difference is a hint, not proof.
- Bad, because only one story at a time is checked out on the owner's machine, and every switch reloads the solution.
- Bad, because the owner's safety now depends on a habit, a clean folder before a switch. Git doesn't enforce it, and the hook warns only after the switch.
- Bad, because the agent repeats by hand what the publish script did. In AB#99 the text `Resolved AB#99` in the pull request did not move the work item, for a reason that is not known; the agent moved it through the REST API of Azure Boards. In AB#101 the agent moved it when it opened the pull request.
- Risk: Part 2 has hardly been tried. Neither AB#99 nor AB#101 needed the branch on the owner's machine. In AB#102, the story of this ADR, the owner switched to its branch in a terminal and in Visual Studio, and the hook printed the branch in both. Its warning and the installation of packages have been tried only on Linux, with stand-ins for `npm` and `dotnet` (mitigation: the next story that changes packages is watched for it).
- Risk: some steps cannot be done from the agent's environment: the approval of `iac`, the emulators, debugging in Visual Studio, and possibly a push that changes `.github/workflows/`, which has not been tried (mitigation: the owner does those steps in his folder on the branch of the story, with step-by-step instructions).

### Safety rules

What the rules protect against:

- Git keeps uncommitted changes when it switches branches, and refuses the switch only when it would lose them.[^git-switch] An edit made for story A can therefore end up in a commit of story B without a warning.
- A stash is easy to lose track of. It leaves out untracked files unless told otherwise, and applying it can end in a conflict.[^git-stash]
- Files that git ignores (`bin`, `obj`, `node_modules`, `local.settings.json`, the data of the emulators) stay as they are when the branch changes. F5 can then run a branch with the packages or settings of the previous one.

The rules:

1. **Never switch with uncommitted changes.** Work in progress is committed to its own branch as `wip: …`, not stashed; the squash merge keeps such commits out of `main`. A stash is for minutes, not for leaving a story.
2. **A `post-checkout` hook**, [`eng/git-hooks/post-checkout`](https://github.com/AlexeyGane/signallog/blob/main/eng/git-hooks/post-checkout), enabled once with `git config core.hooksPath eng/git-hooks`. Git runs it after a switch of branches;[^git-githooks] it prints the new branch, warns in red about uncommitted changes, runs `npm ci` when `package-lock.json` of the web UI differs between the two commits, and `dotnet restore` when `Directory.Packages.props`, `Directory.Build.props`, `global.json` or a project file does. Its limits are in the [change workflow](../standards/change-workflow.md#post-checkout-hook).
3. **The running build names its branch.** The title of the local console and the footer of the web UI are to show the branch and the commit. This is later work; until then the status bar of the IDE and the hook show the branch.
4. **Nobody rewrites a published branch.** No force push and no rebase, by the agent or the owner, because the other may have the branch checked out. The agent merges `origin/main` into the branch. The owner presses **Pull** before he edits a branch.
5. **Settings files outside git only gain keys** (`local.settings.json`, `.env`), as message schemas do within a version. A key that a branch needs is added to the example files in the same pull request.

### Confirmation

- The [change workflow](../standards/change-workflow.md#6-where-a-change-is-made) describes the branch of the story as the only way to make a change; the modes that write into the working copy are removed from it.
- The next three stories after AB#102 are done without a write by an agent to a folder of the owner.
- Review trigger: the owner needs two stories checked out at the same time, or an edit is lost or committed to the wrong branch in spite of the rules. Then option C is considered again.

## Pros and Cons of the Options

### Part 1, option 1 — the agent writes into the working copy
- Good, because the owner sees the files in his editor before anything is committed.
- Good, because everything, including a change of `.github`, runs on one machine.
- Bad, because it needs guard rules, and when one is missed, the owner's edits are at risk (AB#96).
- Bad, because each working copy holds one story at a time.

### Part 1, option 2 — the agent writes to a branch on GitHub
- Good, because the owner's folder is only his, and his edits reach the agent as commits.
- Good, because AB#99 and AB#101 needed no script on the owner's machine.
- Bad, because the owner reads the change on GitHub or fetches the branch first.
- Bad, because steps that need the owner's machine still exist.

### Part 2, option A — branches in one folder
- Good, because nothing changes on disk, and the IDE switches branches natively.
- Bad, because a switch reloads the solution and leaves `bin`, `obj` and packages of the previous branch behind.
- Bad, because uncommitted edits travel to the other branch.

### Part 2, option B — worktrees inside the main working copy
- Good, because the existing folder stays where it is.
- Bad, because the parent copy sees the child folders as untracked files, and recursive tools (search, linters, file watchers, the build of the site) can walk into another story.

### Part 2, option C — bare repository and sibling worktrees
- Good, because each story has a folder of its own, and one `git fetch` updates all of them.
- Good, because Visual Studio lists worktrees with the branches and opens one in the current window.[^ms-vs-git-worktrees]
- Bad, because it needs a one-time migration, and the ports of the local platform are fixed, so two stories still couldn't run at the same time.
- Bad, because the folders share one repository, where two commands that write at once can fail on a lock file, as has happened with two working copies.

### Part 2, option D — a clone per story
- Good, because the folders share nothing; it is the easiest model to explain.
- Bad, because each clone needs its own `git fetch` and disk space, and the IDE treats it as another repository.

## More Information

- The owner took both decisions on 2026-12-22.
- Later work: show the branch and commit of a local build (rule 3); reduce the module of the change scripts to the parts that are still used; retire the second working copy.

[^git-switch]: [Git, git-switch](../references/index.md#git-switch), section Description.
[^git-stash]: [Git, git-stash](../references/index.md#git-stash), option `--include-untracked` and the command `pop`.
[^git-githooks]: [Git, githooks](../references/index.md#git-githooks), section post-checkout.
[^ms-vs-git-worktrees]: [Microsoft Learn, Manage Git repositories in Visual Studio](../references/index.md#ms-vs-git-worktrees), section "Work on multiple branches with Git worktrees".
