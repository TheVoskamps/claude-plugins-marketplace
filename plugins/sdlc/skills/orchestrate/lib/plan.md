# Plan

How the issues are grouped into batches, how the batches are ordered
into waves, the plan presented before anything spawns, and whether
Execution waits for the human to confirm it.

## Grouping: assign issues to batches, then order the batches

A **batch** is an ordered set of issues implemented on one branch by
one `issue-developer` and delivered as one PR that closes all of them.
A batch of one is the ordinary single-issue shape, so every issue
lands in a batch, possibly alone.

Grouping decides both what goes on a branch together and what runs
concurrently:

1. **Assign every issue to a batch.**
2. **Order the batches into waves.** Batches with no dependency
   between them and no file conflict go in the same wave and are
   spawned simultaneously; a batch that depends on another batch's
   work, or would conflict with it on files, waits for a later wave.

### When to batch

Batch two issues together when **all** of these hold:

- **Shared change surface** — they touch the same files, or the same
  plugin/module, such that separate PRs would conflict or force a
  rebase. Settle it on each member's "Files likely affected" list
  from the analysis. The canonical instance is a shared version-bump
  line: a repo that requires one version bump per touched plugin per
  PR makes three PRs against one plugin conflict on that line by
  construction, and two of them get rebased.
- **Combined size stays reviewable** — at most one `complex` member,
  at most `max-issues-per-batch` members. A batch the other criteria
  would make larger is split into more batches, each within that
  bound.
- **No unmerged external blocker** on any member. A blocker outside
  the set you were given stops the whole batch, not just that member.

A blocked-by edge **inside** a candidate batch is not a bar — it is a
*reason* to batch. Separated, that edge costs two serial waves: fix
the first, PR it, then start the second. One developer working both in
dependency order in one worktree collapses it to one PR. Put the
blocker before the blocked issue in the batch's implementation order.

### When not to batch

- **Unrelated areas.** A stalled member then blocks unrelated work,
  and the review has no coherent story to tell.
- **Overhead is the only argument.** Saving agent spawns is not a
  shared change surface. Per-issue overhead is real — developer,
  code-documenter, style-checker, review pipeline, docs-writer,
  worktree churn — but it never justifies a batch on its own.

The judgment call is: batch when the **conflict cost of separating**
exceeds the **blocking cost of joining**. A trivial README change
batched with a hard gate change waits on the hard review — worth it
when they share a version bump, not worth it when they do not.

### Choose the compound slug at plan time

A batch of two or more needs a **compound slug** for its branch name.
Mechanically merging k titles produces garbage, so you choose it during
planning and pass it in the spawn prompt — `git-tools:git-branch-create`
owns the rules a slug must meet, and refuses to invent one. Name the
batch's shared change
surface, e.g. `guardrails-gate-sweep`. A batch of one needs no slug —
the skill derives it from the issue title.

### A batch that needs a resolving install

A batch whose change regenerates a lockfile needs a resolving install —
`pnpm install`, say, or a fresh `npm install` that creates a
`package-lock.json` — which runs only on the human's explicit direction.
The need is knowable from the issues, so the plan is where that
direction is asked for, before any agent spawns.

A batch needs one when any member's files-affected section, as
`sdlc:orchestrate-readiness` defines it, lists a lockfile
(`pnpm-lock.yaml`, `package-lock.json`, `yarn.lock`) or a package
manifest (`package.json`, `pnpm-workspace.yaml`) tagged `update` or
`new`. Read the section and nothing else: no prose decides it.

Such a batch is a decision item on the plan, whose problem states:

- the install command that will run;
- the directory it runs in;
- whether any external version can move — no when every specifier the
  change touches is `catalog:` or `workspace:*`, yes otherwise.

Its options are running the install as stated and holding the batch
out of this run. The human's pick of the option that runs the install
is the explicit direction the install needs. Until the human gives it,
the batch does not spawn, whatever else the plan confirm settles.

## Present the plan

Present the plan to the human in this format before proceeding:

```text
## Fix Plan

| Batch | Issue | Title | Complexity | Notes |
|-------|-------|-------|------------|-------|
| A | <link-prefix>101 | ...   | simple  | —     |
| B | <link-prefix>106 | ...   | medium  | shared version bump w/ 102 |
| B | <link-prefix>102 | ...   | medium  | blocked by 106 — batched, so no extra wave |
| C | <link-prefix>103 | ...   | complex | conflicts with B on <file> |
...

Batch B branch slug: <compound-slug>
Batch criteria applied: <one line per batch of two or more — which of
shared-change-surface / internal-dependency / size it turned on, and
the conflict-cost-vs-blocking-cost call you made>
Decision items: <one line per item, its problem id from the decision
record below and what it is about — one per body instruction you did
not agree with on reading the file, and one per batch that needs a
resolving install — or "none">

### Wave 1 (parallel): Batch A, Batch B
### Wave 2 (after Wave 1 PRs open): Batch C

Ready to proceed? (y to continue, or give me adjustments — e.g.
"split 102 out of B" or "merge 101 into B")
```

The decision items are one decision record, put to the human through
`sdlc-decision` as the skill's "Putting a decision to the human" says,
one problem per item, keyed on the first member of the first batch
that carries one. A body instruction's problem quotes the sentence, and
its options are following it as written and what you would do instead;
a resolving install's states the three points above, with the options
above. Under `decision-detail: plain`, a resolving install's problem
quotes the install command and its directory, and a body instruction's
problem quotes the issue's sentence, each inside double quotes and
holding no form the plain check refuses: a sentence written with
backticks is quoted with them removed, and its exact form goes in the
option's evidence. The rest of the record is plain. A plan carrying a
decision item always waits, and ends with what `sdlc-decision ask`
printed in place of the `Ready to proceed?` prompt: the reply both
settles the items and confirms the plan, and an adjustment in it is a
regrouping instruction as below.

Whether you then wait is what `plan-confirm` calls for. A plan that
waits ends with the `Ready to proceed?` prompt, or the decision
record's question, and that ends your turn. A plan that does not wait
ends with
`Proceeding without confirmation (plan-confirm: <value>).` in place of
the prompt, and Execution starts in the same turn.

A plan that waits is the human's escape hatch on grouping, and the only
cheap moment for it: regrouping before any spawn is free, and after a
branch carries commits and a PR it is not. Accept a regrouping
instruction — re-emit the table with the change applied, and wait on
the re-emitted plan as `plan-confirm` calls for.

A generator tier the human names unprompted at the plan — `low`,
`medium`, `high` or `xhigh` — is a `--generator-effort` override for
that batch, whether or not the plan waited, passed on the reviewer's
seed spawn and on every reviewer round on the batch's PR.

## Wave sequencing

Do not start Wave 2 until all Wave 1 issue-developers have reported
back; their code-documenters, style-checkers, review pipelines, and
fix loops do not block the next wave. This ensures file-conflicting
batches never run concurrently.
