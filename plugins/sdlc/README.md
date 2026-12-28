# sdlc

Takes GitHub issues from a rough description to merged pull requests:
it grooms each issue until it can be implemented without stopping to
ask, implements the issues in parallel agents, reviews each PR by
trying to disprove claims about it, brings each PR you approve to the
point where it can merge, and removes what the run left behind once it
has.

## Why use it

- **You are asked only what is yours to decide.** Every choice the run
  puts to you arrives as numbered options in plain words, with the
  evidence behind each option one reply away.
- **A run does not design.** A run builds what its issues specify. When
  it cannot land its PR that way, it stops and asks you whether to
  abandon the PR or discuss it, so no run ends on a draft PR that keeps
  its issue from being run again.
- **The review argues from evidence.** Each round states the claims the
  PR has to satisfy, as theorems, sends one agent to break each, and
  has a second agent re-check every counterexample before it becomes a
  finding.
- **Documentation is reviewed as well as code.** A PR's documentation
  is written once its code has settled and goes through review rounds
  of its own.
- **Several issues run at once.** Issues are grouped into batches, one
  branch and one PR each, and batches that do not depend on one another
  are implemented in parallel.
- **A PR is gated before it is marked ready.** Before a PR is marked
  ready for review, a gate reads its merge state. A branch behind its
  base or in conflict with it is rebased, a failing required check or a
  review requesting changes is fixed, and a check still running is
  waited on. What the gate cannot settle does not hold the PR back: a
  required check still unfinished after the last wait, a required
  review still to come, a merge state GitHub did not finish computing,
  or a state the gate does not name. The run never calls such a PR
  mergeable.
- **A run leaves a record.** The rounds, the findings and your rulings
  stay on disk after the merge, and one command turns them into a
  report of where the time went.

## What you need first

- Claude Code with this plugin enabled. Its dependencies, the `issues`,
  `git-tools`, `github-prs`, `cc-tools` and `github-tools` plugins, are
  installed and enabled with it; `issues` has to be 0.20.0 or later,
  `github-prs` 0.16.0 or later, `cc-tools` 0.12.0 or later and
  `github-tools` 0.2.0 or later.
- A repository whose pull requests are on GitHub. Every PR is opened,
  read, reviewed and commented on through `github-prs`, which works
  through `gh`.
- `.issues/repo-config.md` in the repository. Without it a run stops
  and names `/repo-config`, the command that creates it.
- The mikefarah build of `yq`, v4 or later, on the machine. The
  questions a run puts to you are checked with it.
- A session in the repository's primary clone. `/sdlc:orchestrate`
  stops when it is started from a worktree.
- For each issue you hand it: the issue is open, no open PR already
  closes it, no local branch in the clone names it, and, where the
  repository tracks a status, its status is one the config allows.

## Starting a run

Groom each issue, then run the orchestrator on the groomed issues:

```text
/sdlc:orchestrate-groom 101
/sdlc:orchestrate-groom 104
/sdlc:orchestrate 101 104
```

`/sdlc:orchestrate-groom` is a conversation about one issue. It ends
with the issue's body rewritten to the bar the orchestrator holds and
the issue's status set to Ready, or to Todo on a board with no Ready.

`/sdlc:orchestrate` takes one or more issues and runs unattended
except where it has something for you to decide.

Both take an issue as `N` or `#N` and nothing longer. A run works in
the repository Claude Code was started in, which is the one the
checkout's `origin` remote names, so `owner/repo#N` or an issue URL is
refused rather than read as an issue somewhere else.

Nothing has to be configured first: with no config file a run uses the
defaults listed under "Configuration". To change one, run
`/sdlc:sdlc-config-user`, `/sdlc:sdlc-config-repo` or
`/sdlc:sdlc-config-global`.

## What a run looks like

In order, `/sdlc:orchestrate`:

1. Prints the config it resolved, each value beside the tier it came
   from.
2. Checks every issue it was given, and stops before any branch or PR
   exists when one is unavailable or its body falls short of the bar.
3. Groups the issues into batches, shows you the plan, and waits for
   your confirmation where `plan-confirm` says to.
4. Sets each batch's issues to In Progress and assigns them.
5. Settles the seed theorem list for each batch.
6. Has `issue-developer` implement each batch on its own branch and
   open a draft PR.
7. Runs the code loop on each PR: review rounds over its code and
   instruction Markdown, each followed by fixes, until a round leaves
   no finding to fix, per "How a finding is ruled". A loop that reaches
   its round cap first stops the run, per "When a run stops".
8. Runs the documentation loop on each PR in the same way.
9. Takes each PR through merge readiness and, unless
   `independent-review` is `off`, an independent pass, then marks it
   ready for review and sets its issues to In Review.
10. Watches each PR until it merges.
11. Cleans up after every PR it saw merge, and prints a summary.

While a run is under way a status line under the prompt names its
issues, its PR, the phase and the agents at work:

```text
PR #812 (#745 #746) · code loop r2 · theorem-based-pr-reviewer › disprove 15/31 theorems
```

`/orchestrate-status off` hides the line and `/orchestrate-status on`
restores it.

### Grooming

`/sdlc:orchestrate-groom` checks the issue against the readiness bar
and lists every gap it found before its first question. An issue whose
PR an earlier run abandoned carries the reason in an `## Abandoned`
section, and that section is a gap: grooming puts the reason to you
before any other gap, and raises nothing else until it is dealt with.
It is dealt with once you have settled the change to the issue that it
calls for, or said that the issue needs none, and the rewrite then
removes the section. A gap the
rewrite repairs is listed with its repair. A commitment the design
makes with no criterion covering it is listed with no answer, because
its criterion is proposed only in the closing approval, once the design
is settled. Every other gap is listed with the answer the skill
proposes. From there:

- A gap with one possible repair is repaired without a question, and
  the final report lists it. That covers the bullets of an
  `## Acceptance` section, which move under the acceptance headings the
  body lacks, a files-affected list under another heading, which is
  retitled, a sentence that prescribes an
  implementation step the implementer can derive, which is restated as
  the outcome it was meant to produce, and a gap whose repair lies in a
  system the repository holds no source or config for, where the body
  states what the change assumes of that system. A design commitment
  with no criterion needs no question either when the sentence that
  makes it is taken out for another gap whatever you answer, with no
  restatement put in its place. Out-of-repository work taken out of a
  body is offered as a separate issue, filed only on your yes. Missing
  acceptance headings are not repaired this way when the body has no
  `## Acceptance` bullet to move under them: acceptance bullets under
  any other heading, and a body whose `## Acceptance` section holds
  none, are settled in the closing approval.
- The acceptance criteria and the files-affected list are settled
  together in a closing approval, which `ready-rewrite-approval: auto`
  skips. It comes once every design question has your answer, and its
  criteria are worked out against the design as the rewrite will leave
  it, with your answers in place. A commitment the design makes that no
  criterion makes checkable is a gap settled there: the approval
  proposes a criterion for it, whether or not the body already has
  criteria. No criterion is proposed for a commitment the design does
  not make, which is a design decision instead.
- A commitment left with no criterion leaves the issue not ready: you
  declined the proposed criterion and the commitment stays in the
  design with none covering it. The final report names the commitment.
  Nothing records a declined criterion between sessions, so the next
  grooming session proposes a criterion for it again.
- Every other gap is a design decision the body leaves open, and is put
  to you as a question, one per turn. In the detailed view, or after
  you reply `details`, each names the place in the repository that
  already does the thing, or the search that found none.
- A sentence that forbids changing a named file, directory, component
  or behavior is such a gap, whatever its wording: "unchanged", "as
  is", "do not touch". A frozen artifact can be left broken by the
  change around it, and the sentence would then excuse the breakage.
  The question proposes the behavior that must still hold after the
  change, such as "`/gh-create-identity-app` still creates a working
  identity". The restatement you accept replaces the sentence, and a
  criterion that tests the behavior joins the acceptance criteria.

The status is set only when the check returns no gap, every design
question has your answer and the closing approval is settled. A session
that ends with any of them open leaves the issue not ready and its
status unchanged. Only an open design question carries over: the next
time you groom the issue, the session resumes on that question. A
closing approval left unanswered is not resumed; the next session works
its criteria out again.

### Re-checking an issue

A full readiness check grades the body against the bar and traces it
against the code. For each behavior the body specifies and each
acceptance criterion, the trace reads the code the body names or calls,
confirms that names, interfaces and validators behave as the body
assumes and that the criterion can pass for the change as specified,
and follows any state the change introduces through success, stop and
re-run. It then maps each commitment the design makes to the criteria
that cover it, and a commitment with none is a gap, so a body whose
criteria each pass on their own is still not `ready` while part of its
design goes untested.

A `ready` verdict is then recorded on the issue as a stamp, so that a
later check repeats only what could have changed. The stamp is one
comment headed `## Orchestrate readiness`. It holds a hash of the body
and the issue's blocked-by edges, the commit of the default branch the
verdict holds at, the sdlc version that graded it, and the files the verdict
relied on, the body's files-affected paths among them. Any account's
stamp counts, so one person can groom an issue and another can run it.

Every check, stamped or not, first decides whether the issue is
available, grades its mechanical acceptance bullets against the tree,
and reports an `## Abandoned` section as a gap. A gap found there is
followed by a full check. With none, the
stamp decides the rest:

| The issue's stamp | The rest of the check |
| --- | --- |
| Its hash and version match, and the default branch has changed none of its files since the stamped commit | Skipped: the verdict is `ready`. |
| Its hash and version match, and the default branch has changed one of its files | Narrowed: it grades only whether that diff breaks the body, and re-grades nothing the diff leaves unchanged. |
| There is none or it cannot be read, the body or a blocked-by edge changed, another sdlc version graded it, or its commit is not an ancestor of the default branch | Run in full. |

A file the diff renames counts as changed under its old and its new
path.

`/sdlc:orchestrate-groom` writes the stamp after its final `ready`
verdict, once no design question waits on your answer.
`/sdlc:orchestrate` writes it after a `ready` verdict from a narrowed
or full check. After a skipped check neither writes.

The write first brings the checkout to the tip of the default branch
with `git pull --ff-only`, so a clone that has fallen behind origin
still gets its stamp. It pulls only in a clean working tree on the
default branch, and refuses anywhere else without moving anything.
When the commits it pulled change none of the stamp's files, the
verdict still holds, and the stamp names the new tip. When they change
one, nothing is stamped: the readiness check runs again at the new tip,
and a `ready` verdict from it is stamped by a second write, unless
that check was itself skipped on a stamp that already matches.

Any other write that fails, that second write included, leaves the
issue not ready, because an issue reported ready with no stamp would be
graded from scratch by the run that picks it up.
`/sdlc:orchestrate-groom` then sets no status and reports the issue as
not ready, and `/sdlc:orchestrate` stops before any branch, spawn or
status change. Each prints the script's output verbatim.

### The plan

A batch is a set of issues implemented together on one branch and
delivered as one PR, holding at most `max-issues-per-batch` issues.
Batches with no dependency on one another form a wave and run in
parallel; a batch that depends on an earlier one waits for it. A batch
none of whose issues carries code or instruction Markdown criteria
skips the seed and the code loop: `docs-writer` creates its branch and
opens its PR, and the documentation loop runs from there.

A batch is delivered whole or not at all. Whatever stops one of its
issues stops the run for the batch, per "When a run stops", and no
issue is dropped from a batch to deliver the rest. Batches the stop
does not touch run on.

When the orchestrator, having read the files, disagrees with an
instruction in an issue's body, it presents no plan. The run ends
before any agent starts: it quotes the instruction, says what it
disagrees with, and names `/sdlc:orchestrate-groom` as the next step.

### The seed theorem list

Before a batch's developer starts, `theorem-generator` writes a first
list of theorems from the issues alone, and `theorem-assessor`
assesses it: a recommended action per theorem, and a proposed theorem
for each acceptance criterion none tests. The first review round
starts from the settled list, so work that goes beyond the issues
shows up there as new theorems.

`seed-review` sets how the list is settled:

- `accept-recommended`, the default, applies every recommendation and
  does not wait.
- `accept-as-emitted` keeps the list as generated and does not wait.
- `ask` shows you the theorems recommended for a change, then the
  coverage gaps, then the rest, and takes your rulings: accept, reject,
  change settle mode, merge, split, rewrite or add. A theorem you do
  not name is accepted as generated.

The list and its assessment are shown under every value.

A seed that cannot be generated leaves no branch and no work to lose,
so nothing is put to you: the batch is not started, its issues go back
to Backlog with no assignee, and the summary says what failed.

### Review rounds

A round of the code loop first checks whether the PR's base has moved
under it, per "A base that moves during the code loop" below. It then
runs `code-documenter`, which corrects the
comments in what changed, then `style-checker`, whose findings go to
`issue-fixer` before the review, then `theorem-based-pr-reviewer`. The
reviewer generates theorems for what changed since the last round,
carries forward those still standing, has each one attacked and each
counterexample re-checked, and posts a review on the PR. The findings
to fix go to `issue-fixer` in a brief posted as a PR comment, each a
numbered item, and the next round reviews its commits.

What you say about a round, such as rejecting a finding, changing its
severity or naming a defect it missed, is posted on the PR as an
adjustments comment, and the next round reads it.

A loop ends when a round leaves no finding to fix, per "How a finding
is ruled" below, whatever the review's verdict. Whether that end waits
for you is set by `loop-end` for the code loop and `docs-loop-end` for
the documentation loop. A loop that reaches its round cap with a
finding still to fix stops the run, per "When a run stops" below.

### How a finding is ruled

The **spec** of a PR is the body of each issue it closes. A finding
that something goes wrong counts only when it comes up in use, of what
the issue describes or of what the default branch already does and the
issue does not change, or in a case the issue names. Whoever raises it
shows that it does, by naming the use and what goes wrong in it. A
setup built to make it go wrong shows only that it can. An unmet
criterion, a change the spec does not ask for, and text that breaks a
rule the repository holds its files to need no use shown, because the
diff shows them.

A finding that does not count is dropped: it gets no ruling and no fix,
and an agent handed one rejects it, saying why it does not come up.
These rules are the `sdlc:what-counts-as-a-finding` skill, which every
agent that looks for, tests or fixes a finding loads.

Every finding that counts gets its ruling from the first row that
applies, whatever its severity and wherever it comes from: a review
round, the style check, a documentation criterion graded not met, what
the developer reports having changed beyond the issues, the independent
pass, a failing required check the branch caused, or a review that
requests changes.

| A finding where | Ruling |
| --- | --- |
| The criteria pass and the problem is unsolved | The run stops: a design flaw. |
| The spec is unmet, whether or not a criterion names it | Fix. |
| The change does more than the spec asks | Fix: it is taken out. |
| The default branch is broken, or the change breaks a rule the repository holds its files to | Fix. |
| None of the above | It does not block. |

The default branch is broken when behavior on it that the spec does not
ask to change no longer works on the PR's head.

No row puts a design question to you, and no config key changes a
ruling.

**A fix** goes to the loop for the class of file it is in: the code
loop for code and instruction Markdown, the documentation loop for
documentation. One in documentation found before the documentation loop
joins the edits handed to `docs-writer` when that loop starts. One
found after its loop has ended sends the PR back to that loop without a
question, through "Going back to draft" when `pr-finalizer` has started
on the PR, and the stages after the loop run again. A loop already at
its round cap is not opened again: the run stops there.

**A finding that does not block** goes to no fixer. It is listed for
you with what the orchestrator would do about it, an issue of its own
included: under "Needs Your Attention" in the summary, and in the
final section of the PR body. The run files no issue for it.

**A fix that needs a decision the spec does not make, or an edit to the
spec, is a design flaw**, and the run stops. Each of these shows one:

- the fix would add a state, a mode, a config key, a file format or a
  rule the spec does not state;
- a developer or fixer stops on a decision the issue does not answer;
- two criteria cannot both hold;
- a finding class comes back after it was fixed.

A finding class is the findings the review files under one theorem. For
a style finding it is the same rule broken at the same place in the
same file. Two fixes that edit the same file do not make a class. A
fixer brief names the findings to fix, and never a whole class.

### When a run stops

A run stops on:

- a design flaw;
- a rebase conflict the fixer cannot resolve;
- a loop at its round cap with a finding still to fix, whatever that
  finding is;
- any failure that leaves the PR open and unlanded once the remedies
  the run has are used up, such as a branch that stays held by another
  worktree, a check that fails again after its fix, or an error in the
  watch for the merge;
- your own answer: anything but going on at a loop's end, or declining
  to keep waiting for a merge.

Nothing more runs for the PR. The run reports what stopped it, with the
evidence: for a design flaw the finding, the sign and the text of the
issue that leaves the decision open, for a failure the command and its
output or the agent's report whole, for a rebase conflict each conflict
with both sides quoted, and for a round cap each finding still open. In
a batch it says which issue the stop is in. It then puts one decision
to you, with two options and no recommendation:

1. **Abandon the PR.**
2. **Discuss it**, which may end in a direction.

The run offers no design and no resolution of its own. Ask what it
thinks, and it says so.

A stop always has a PR to decide about. An agent that stops before its
PR is open first pushes what it has and opens the draft PR for the
whole batch, with an empty commit when it has none.

**Discussing.** The run answers your questions for as long as you ask
them, and changes nothing meanwhile. A question, or a reply that leaves
something open, is not taken as direction. When you give direction, the
run states back what it will do, and acts only on your yes to that
statement. The statement is stored with the decision, and the direction
travels in the next brief. The run then resumes where it stopped. A
loop that goes on past its round cap stops again after the rounds your
direction gives, or after as many rounds as its configured cap when it
gives none.

A direction never changes the problem, the tenets or the design of an
issue, and nobody edits an issue's body during a run. When one of those
has to change, the way there is to abandon the PR and groom the issue
again.

**Abandoning.** On your pick to abandon, the run calls
`/github-prs:pr-abandon` with the reason: what stopped the run, the
evidence, what you said when you chose to abandon and, in a batch,
which issue the failure is in. That closes the PR, deletes its
branches, moves its issues to Backlog with no assignee, and writes the
reason into an `## Abandoned` section of each issue.
`/sdlc:orchestrate-cleanup` then runs for the PR, and the run ends with
its summary, which lists the PR as abandoned. A batch that waits on the
abandoned one is not started.

To run the issues again, groom each with `/sdlc:orchestrate-groom`,
which deals with the reason first, then run `/sdlc:orchestrate`.

### A base that moves during the code loop

The merge-readiness gate runs only after a PR's loops have ended, and
a review round measures the branch against its own merge base. Left to
the gate, a base that moved during the code loop would show up as a
conflict after the last review, and its resolution would bring in base
code no round had reviewed. The in-loop mergeability check finds the
moved base while rounds are still running.

The check runs after every round that puts commits on the branch,
before `code-documenter`. It fetches the base and the PR branch and
changes nothing:

- The base has **moved** when its tip is not an ancestor of the PR's
  head.
- On a moved base, the **overlap** is the set of paths that both the
  base and the PR changed since their merge base. Renames are detected,
  and a renamed path counts under its old and its new name, so a rename
  on one side overlaps an edit on the other.

A conflict needs both sides to change one path, so every conflict lies
inside the overlap. The check works from the fetched refs alone: it
does not ask GitHub whether the PR is mergeable, and it waits on no
running check.

With the base unmoved, or an empty overlap, the round goes on. A base
that moved under none of the PR's paths cannot conflict with it, and is
left to the merge-readiness gate.

A non-empty overlap starts a **rebase round**, whether or not the two
sides' changes conflict. The orchestrator lists the conflicts a trial
merge finds and posts a fixer brief on the PR carrying the overlapping
files and those conflicts, and `issue-fixer` rebases the branch onto
its base. Each conflict is resolved by the first of these that settles
it:

1. A direction of yours that names the conflict, given on an earlier
   stop.
2. A rule the repository's instruction Markdown states, such as the
   one that settles a conflicting plugin `version` line.
3. Both sides kept together, where their changes edit different parts
   of the conflicting region or one already contains the other.

A conflict none of them settles stops the run, per "When a run stops":
the fixer aborts the rebase and pushes nothing, and each conflict is
shown to you with both sides quoted and no resolution proposed. Any
other stop of a rebase round, such as a refused push, stops the run
likewise. A direction you give travels in the next rebase-round brief.

A rebase round that pushed is treated as a fix round: the check runs
again, and `code-documenter`, `style-checker` and the review run over
the rebased branch, so the base code the rebase brought in is reviewed
with the PR's own. A rebase round does not count against
`code-review-max-rounds`.

The check and the rebase round belong to the code loop. A base that
moves during the documentation loop, or after it, is the
merge-readiness gate's to find.

### The questions it asks you

A decision reaches you as a numbered record. Its problems are `P1`,
`P2` and on, and each problem's options `P1.1`, `P1.2` and on. Every
problem states what is wrong and what it causes. Every option states
what it does and what it costs you, and rests on evidence: a quoted
file line, or a command with its output. One option is recommended,
with the reason, except on the decision a stopped run puts, per "A
stopped run's decision" below.

`decision-detail` sets how a question is written and shown:

- `plain`, the default, is written for deciding. The problem, each
  option, its cost and the reason say what happens and what it means
  for you, with no file path, line number, flag name, script name or
  quoted code. Text is quoted, inside double quotes, only when its exact
  words are what you decide on, such as a command to approve or a
  sentence of the issue. A quote holds no code literal, location,
  heading marker or placeholder: a sentence the issue writes with
  backticks is quoted without them, and its exact form is in the
  evidence. The evidence is still gathered and checked, but not shown.
- `detailed` is written for auditing. The wording may use the code's
  own terms, each option is followed by its evidence, and a question
  about a gap in an issue's design names the existing code that already
  does the thing, or the search that found none.

Reply `details` to a plain question to see its evidence: the same
record is shown again in the detailed view, in the same words. That
reply answers nothing, so the record stays open, unchanged, and waits
on your choice as before.

`decision-format` sets the layout a question is printed in, under
either `decision-detail` value. How much a question shows and how it is
laid out are set apart, so changing one never changes the other:

- `markdown`, the default, is laid out to be rendered. The record and
  each problem get a heading, `Problem` and `Options` are bold labels
  on lines of their own, and each option is a bullet opening on its
  bold id, with its evidence and its cost as bullets nested under it.
  The recommendation is the recommended option's id alone, in bold,
  with the reason as a paragraph under it.
- `text` is labelled lines: `Problem:`, `Options:`, `Recommendation:`
  and `Why:` follow one another, each option's evidence and cost are
  indented under it, and in a plain question the recommendation repeats
  the recommended option's text beside its id. Its only markup is the
  pair of backticks around a command given as evidence. It is the
  layout to choose where Markdown is not rendered.

In the Markdown layout the words of a record read as they were
written. Markup characters in a problem, an option, a cost or a reason
are escaped rather than rendered, a line that opens like a heading, a
list item or a quotation stays a plain line, and leading whitespace and
line breaks are kept. Only a code span the text itself carries renders
as code. Evidence is shown as code: a file's path and its quoted line
as code spans, a one-line command as a code span, and a command's
output as a fenced block under its bullet. A command, a path or a quote
spanning several lines is a fenced block of its own, so none of its
lines can be read as a list item or a heading. Every span and block is
delimited by more backticks than its text holds, so evidence holding
backticks stays inside it.

Ask to see an open question in the other layout and the same record is
printed again in it, in the view `decision-detail` names. Like
`details`, that request answers nothing and writes no new record.

Reply with option ids, or in your own words. A problem your reply does
not address stays open and is put to you again as first worded. Your
replies are stored with the record.

A record never changes once it is asked. When you answer one with a
question and the discussion that follows changes any part of it, a
problem statement, an option, a recommendation or a reason, the
decision as it now stands is asked as a new record that **supersedes**
the old one. Superseding closes every problem still open on the old
record, so the record you were last shown is the only one waiting on
you, and a reply to the old one is refused with the number of the
record that replaced it. A problem you had already picked for keeps
its pick. The history of a decision is the chain of records that
superseded one another.

Some prompts are not records: the plan's confirmation, and the
per-theorem rulings on the seed list under `seed-review: ask`.

**A stopped run's decision.** The decision "When a run stops" puts is a
record of its own kind. Its class names what stopped the run:
`rebase-conflict` for a rebase conflict, `loop-cap-reached` for a round
cap, and `run-adjustment` for everything else. It holds exactly two
options, abandon and discuss, and no recommendation and no reason for
one. It stays open through the discussion, whatever the discussion
changes, and no later record supersedes it. It closes in one of two
ways: on your pick to abandon, or on your yes to the run's statement of
what it will do, which is stored as the record's reply.

### The documentation loop

Once the code loop has ended, `docs-writer` writes the documentation
the change calls for, and the loop reviews it in rounds of its own:
`style-checker` over the documentation files the PR touched, then the
reviewer, working from the issues' `## Documentation acceptance`
criteria and from each place documentation restates a fact the PR
changed. `docs-writer` fixes what a round finds, except a finding to
fix in code or instruction Markdown, which sends the PR back to the
code loop. Its report grades
each documentation criterion met or not met, and a criterion it grades
not met is fixed in the next round even when the review approved.

The loop has a round cap of its own, `docs-review-max-rounds`, which
no code round counts against.

### From approval to merge

A PR's documentation loop ending, on your confirmation under
`docs-loop-end: ask` or with no question under `auto-when-clean`, is
what lets it be marked ready. One PR at a time then goes through these
stages:

1. `pr-merge-readiness` runs the merge-readiness gate, on a draft and
   on a PR marked ready alike. A branch that is behind its base or
   conflicts with it goes to `issue-fixer` to rebase, and the gate runs
   again. A conflict the fixer cannot resolve stops the run. A remedy
   that changed documentation gets a documentation loop over it before
   the gate runs again. A way the PR breaks the default branch that the
   fixer reports is ruled as any finding is, per "How a finding is
   ruled". When the brief it sends the fixer cannot be signed, it posts
   nothing and returns the failed step, which stops the run.

   A required check that failed, or a review that requests changes,
   takes the PR out of this stage to be fixed, per "Failing checks and
   requested changes" below. A required check that ended without a
   result, because it was cancelled, failed to start or went stale, is
   re-run, and the stage waits on it as it waits on a check still
   running: 60 s at a time, up to 10 times. A check still unfinished
   after the last wait no longer holds the stage.

   The stage ends by reporting the state it found, and every such
   state goes on to the stages below. A draft is reported as a draft,
   with the gate's state beside it. A PR that GitHub blocks on a review
   is reported as waiting on a required review, or on a re-review when
   GitHub's review decision still reads changes requested. Neither is
   called ready or mergeable. Any other state is reported as the gate
   gave it, a merge state GitHub did not finish computing and a state
   the gate does not name included.
2. Unless `independent-review` is `off`, the independent pass runs on
   the PR's head, per "The independent pass" below.
3. `pr-finalizer` posts the review detail on the PR and writes the
   run's final section into the PR body, which lists the latest
   independent pass's reviewers with their verdicts.
4. The PR's issues are set to In Review and the PR is marked ready for
   review.
5. Unless `merge-wait` is `skip`, `pr-monitor` polls the PR until it
   merges or closes. A PR that falls behind its base or into conflict
   while it waits, or on which a required check fails or a review
   requests changes, goes back to draft, then to the merge-readiness
   stage, and through the stages after it again. Each poll also re-runs
   a required check that ended without a result, which sends the PR
   nowhere. One that sits unchanged for `merge-max-unchanged-polls`
   polls brings a question: whether to keep waiting. Declining stops
   the run. A PR closed without merging has nothing left to abandon,
   and is only listed in the summary.

   A poll that fails on a transient error is tried again after
   `merge-poll-error-retry-seconds`, without counting as an unchanged
   poll: a connection error, a timeout, a rate limit, or an HTTP 429
   or 5xx response. A poll that completes restarts the count of
   failures. One failure more than `merge-poll-error-max-retries` in a
   row ends the watch with that error. Any other failed poll ends it
   at once: a dropped connection says nothing about the PR, while an
   error such as a refused login would fail the same way on every
   retry. A watch that ends on an error stops the run.

A finding ruled a fix at any of these stages sends the PR back to the
loop that fixes it, per "How a finding is ruled".

**Going back to draft.** Once `pr-finalizer` has started on a PR, a
return to the merge-readiness stage or to a review loop first converts
the PR to a draft and sets its issues back to In Progress, before
anything that can move its head runs. That covers a PR the monitor
sends back, a review loop reopened on your order or for a finding to
fix, and the `pr-finalizer` and ready-for-review stages run again, on
your direction, after one of them failed partway and stopped the run.
A ready PR can be merged, by you or by the repository's auto-merge,
before the gate and the independent pass have seen its new head, and
In Review says the stages before it have run on that head, so neither
holds while the branch is being changed. The ready-for-review stage
sets both again once the stages before it have run.

When the PR cannot be converted to a draft, nothing that moves its head
runs and no issue's status changes. A PR that turns out to have merged
or closed meanwhile is handled as the monitor handles one. Any other
failure to convert it stops the run, with the error.

**Failing checks and requested changes.** A required check that ran and
did not pass, and a review that requests changes, are ruled as any
finding is. The
review counts when it is the latest approving or change-requesting
review of a reviewer with write access; the run's own reviews do not.
The run reads the check's log and the review's comments, and then:

- A failure the log shows the branch did not cause, such as a lost
  runner, is re-run once, and the merge-readiness stage runs again. The
  same failure again stops the run.
- Every other failing check, and each request of a review, is ruled
  per "How a finding is ruled". A fix goes to the loop for the class of
  file it changes. That loop's rounds run, then the stages after it.
- A check that fails again after a fix round that addressed it stops
  the run.
- Once every request of a review has been fixed or ruled on, the run
  posts a PR comment marking the review handled, and the review stops
  counting. GitHub goes on showing the review as requesting changes
  until its reviewer reviews again.

**What reaches you.** From the merge-readiness stage on, a PR comes to
you as a question in two cases:

- the end of a loop run from these stages, where its loop-end key holds
  it for you;
- a watched PR that sits unchanged for `merge-max-unchanged-polls`
  polls, as the question whether to keep waiting.

Everything else that needs you stops the run, per "When a run stops":

- a conflict the fixer cannot resolve;
- a fix for a failing check or a requested change that needs a decision
  the issue does not make;
- a failure the branch did not cause that fails again after its re-run;
- a check that fails again after a fix round that addressed it;
- a loop run from these stages that reaches its round cap with a
  finding still to fix;
- a merge-readiness gate or a read of the PR's blockers that fails or
  cannot be read, a branch held by another worktree that could not be
  freed, and a fixer brief that could not be signed;
- a `pr-finalizer` or ready-for-review stage that failed partway;
- a PR that could not be converted back to a draft, with the error;
- a watch that ended on an error, with the error and the state the last
  poll found, if any poll ran;
- any other stop by an agent that the text of the issue does not
  answer, with the agent's report whole.

A direction you gave on a conflict can lapse, because the gate's next
report or the fixer's rebase no longer called for it. It is then named
beside the question or the state that followed.

The rest reach you in the summary, as needing your attention:

- each finding that does not block, with what the orchestrator would do
  about it;
- each theorem a review could not settle, with its claim and why;
- a step of the independent pass that failed, with its error, after
  which the PR goes on to `pr-finalizer`;
- a correction to the PR body's closing lines that `pr-finalizer` did
  not apply, quoted;
- a PR closed without merging, with the state the last poll found.

A check still running, a check that never ran, a `BLOCKED` state with
no visible cause, a merge state GitHub has not computed and a state the
gate does not name are not questions: each is waited on or reported as
the state the stage ended on.

### The independent pass

The review rounds all work one way: theorems drawn from the issues and
the diff, carried from round to round. The independent pass is a last
look by another method. It runs one or more review skills over the PR
as it stands once the merge-readiness stage has ended, and no skill
is handed the rounds' theorems or findings. While it runs, the status
line's phase reads `independent review`.

`independent-review-reviewers` lists the pass's reviewers. Each entry
names one review skill:

| Entry | What it runs |
| --- | --- |
| `code-review:<level>` | Claude Code's `code-review` skill on the PR, at `<level>`: `low`, `medium`, `high`, `xhigh` or `max`. The level is required, and `ultra` is refused. |
| `security-review` | Claude Code's `security-review` skill, on the PR's head checked out in the reviewer's worktree. |
| `skill:<name>` | The skill `<name>`, given the PR's reference. Any skill serves that reports its findings, each with a file and a line, or reports that it found none. |

`security-review` compares the checked-out branch with `origin`'s
default branch, so for a PR whose base is another branch it reviews
more than the PR's own commits, and its review says so.

The reviewers run one at a time, in list order, each as one
`skill-pr-reviewer`, and every one runs whatever an earlier one
reported. A reviewer is named by its
position in the list and its entry, such as `1:code-review:high`, so
one entry can appear twice.
Each posts one comment review on the PR, opening with its verdict:

- `PASS` when its skill reports no finding.
- `FAIL` when the skill reports any finding, when the skill fails, or
  when its report cannot be read as findings or their absence. The
  review says which.

The pass is `PASS` only when every reviewer reported `PASS`. A reviewer
that left no result shows as `MISSING` and makes the pass `FAIL`.

The pass's verdict decides nothing: its findings do. Once the last
reviewer has returned, each finding is ruled per "How a finding is
ruled". A fix sends the PR back to the loop for the class of file it is
in, and a fresh pass runs on the head that loop leaves. With no finding
to fix, the PR goes on to be marked ready, on a `PASS` or a `FAIL`
alike: the findings that do not block are on the posted reviews and are
listed for you. A pass's review never requests changes or approves.

A pass belongs to one head. A PR that comes back through merge
readiness on the same head reuses its pass and runs no reviewer again;
one whose head moved, as after a rebase, gets a fresh pass. Any pass on
the head counts, one `/sdlc:git-review-pr --skill` started included.

A pass's reviews are not review rounds. None counts toward a loop's
round number, and none is read as the start of a round when the next
round collects your adjustments comments.

`/sdlc:git-review-pr <PR> --skill <name> [--level <level>]` runs one
reviewer outside a run, as a pass of its own on the PR's head, and
relays its verdict and detail. `--skill` takes the skill's name,
`code-review`, `security-review` or another, and `--level` goes with
`code-review` alone, which requires it. A brief that breaks either rule
is refused with nothing posted.

### Cleanup and the summary

After the last PR's stages, `/sdlc:orchestrate-cleanup <PR>` runs for
each PR the run saw merge, asking nothing. It removes the worktrees of
the agents that worked on the PR, the PR's local branch once every
issue the branch names is closed, and the `.claude/tmp/` scratch of the
issues the PR closes, then brings the default branch up to date. An
abandoned PR had its cleanup when it was abandoned. Any other PR the
run did not see merge keeps all of them.

The run closes with a summary: the PRs that merged, those marked ready
and left unwatched under `merge-wait: skip`, those abandoned, each with
what stopped the run and the commands to run its issues again, anything
that needs your attention, and the batches still waiting on an earlier
one. "Needs Your Attention" holds what you should know or act on once
the run is over, whatever state a PR ended in, and each row says what
is so and what the orchestrator would do about it. For each PR that reached
ready, its `In-loop Rebases` column counts the code loop's rebase
rounds, apart from `Readiness Remedies`, which counts only the
remedies the merge-readiness gate drove, and its `Independent Pass`
column gives the PR's last pass: its verdict, then each reviewer with
its own, or `off` when `independent-review` is `off`.

`/sdlc:orchestrate-cleanup --all` is for clearing up after many runs.
It lists every worktree under `.claude/worktrees/`, every agent
worktree's local branch, every issue branch whose issues are all
closed, all `.claude/tmp/` scratch and the scratchpad of every dead
session of this repository, asks for one go-ahead, and removes them. It
deletes no other local branch, and neither lists nor removes the
scratchpad of another repository's session.

A session is this repository's when it was started in the primary clone
or one of its worktrees, under any Claude account on the machine. It is
running when the process its session record names is alive and started
at the time the record gives, since a PID alone gets reused. Every
other session is dead.

Unless you pass `--scratchpad` or `--tmp`, neither form takes what a
running agent or session may still use, because other runs can be in
flight in the same repository while a cleanup runs:

- A locked worktree is kept, and so is any branch a remaining worktree
  has checked out. Agents run in locked worktrees, so a lock is how
  cleanup tells that one may still be at work.
- A branch that names an open issue is kept, as is one naming an issue
  whose state cannot be read.
- `--all` keeps the scratchpad of a running session, and prints no line
  for it. A locked worktree holds no scratchpad back: a running agent's
  session is running, and that keeps its scratchpad.
- `--all` keeps everything under `.claude/tmp/` while another session
  of this repository is running or a locked worktree remains. Its
  entries are named after a task or a PR and nothing says which session
  made them, so it is kept or removed whole. The per-PR form holds back
  the PR's `.claude/tmp/` scratch only while one of the PR's own
  worktrees remains locked.

Apart from a scratchpad, each thing kept that cleanup would otherwise
remove prints a `keep` line saying why, which is no failure. The per-PR
form, run from the session that spawned the PR's agents, does remove
their locked worktrees: that session runs it only once every agent it
spawned has returned.

With `--all` only, each of these switches removes what a running
session may be using, so you ask for it by name and see whose files
they are before the go-ahead:

- `--scratchpad` also removes the scratchpads of this repository's
  other running sessions, each line naming its session's PID and name.
  The session that runs the cleanup keeps its own.
- `--tmp` removes everything under `.claude/tmp/` all the same, after
  an `in-use` line naming the PID and name of each other running
  session of this repository.

`--all` reads every session record before it removes anything. One it
cannot read stops the run with nothing removed, since its session would
otherwise pass for a dead one. A folder it cannot look into is passed
over, and `.claude/tmp/` is kept when that folder is an account's
`sessions/`.

With either form, `--stale-locks` also removes a locked worktree whose
agent's session is no longer running, `--dry-run` lists what would go
and removes nothing, and `--review-state` also deletes the review
state: the one PR's, or every PR's in the repository under `--all`. A
worktree locked for any other reason than an agent's run is kept
whatever the flags.

`/sdlc:orchestrate-analysis <PR>` reports where a run's wall-clock time
went and, per class of decision, how your picks compared with the
recommendations. A superseded problem is counted as asked and in a
column of its own, never as a pick. A stopped run's decision recommends
nothing, so a pick on one counts as neither equal to a recommendation
nor different from one.

## What it does not do

- **It merges nothing.** A PR merges by your hand or by the
  repository's own auto-merge; the run watches for it.
- **`/sdlc:orchestrate` does not groom.** It stops on an issue that
  falls short of the readiness bar and names `/sdlc:orchestrate-groom`.
- **It does not make an unavailable issue available.** A closed issue,
  one an open PR already closes, one a local branch names, or one at a
  status the config does not allow is refused. Reopening it, closing
  the PR, deleting the branch and moving the status are yours.
- **It does not design.** A fix that needs a decision the issues do not
  make stops the run. The run puts no design question to you and
  proposes no way out unless you ask what it thinks.
- **It edits no issue's body.** The issues stay as groomed for the
  whole run. The one write to a body is the `## Abandoned` section
  `/github-prs:pr-abandon` adds once a PR is abandoned.
- **It fixes nothing the issues and the default branch do not call
  for.** A finding that does not block is listed for you, and the run
  files no issue for it unless you ask.
- **It delivers no part of a batch.** No issue is dropped from a batch
  so the rest can land.
- **It does not resume on a leftover branch.** An open issue is refused
  while a local branch that a run which ended partway left still names
  it, and cleanup keeps that branch, since it cannot tell a leftover
  branch from one in use. Once no run is using it, delete it with
  `git branch -D <branch>` before the issue is run again.
- **It changes no other repository.** Every commit of a run lands on
  its batch's branch, in the repository the run was started in.
- **The readiness check runs nothing from an issue body.** It runs no
  test, no linter and no command an issue names.
- **A review round writes nothing to the branch it reviews.** Every
  change to a branch is a commit by an implementing agent.
- **The independent pass's verdict blocks nothing.** A `FAIL` is
  reported on the PR and in the summary, and the PR is marked ready all
  the same, unless one of the pass's findings is ruled a fix.
- **Cleanup touches nothing on `origin`.** It deletes no remote branch
  and pushes nothing, never removes the default branch, and refuses a
  PR of another repository. Its per-PR form runs only for a merged or
  closed PR.
- **Review state is not deleted for you.** It outlives the merge and
  goes only when you pass `--review-state`.
- **Under `merge-wait: skip` nothing watches a ready PR.** One that
  falls behind its base or into conflict afterwards is yours to remedy.

## The base tenets

sdlc carries a short list of tenets on how Claude works with you, in
the plugin's `tenets/base-tenets.md`, numbered by priority. They are
not specific to a run: sdlc relies on them wherever it runs, so it
loads them itself rather than leaving that to an org's own files.

While the plugin is enabled, the `base-tenets` hook gives their text to
every session and to every agent a session starts, sdlc's or not. It
sits beside `CLAUDE.md`, once, and is there again after a compaction.
A hook does this because an instruction to read a file can be ignored.

To turn that off, set `base-tenets-in-every-session: off` in any config
tier, with `/sdlc:sdlc-config-user`, `/sdlc:sdlc-config-repo` or
`/sdlc:sdlc-config-global`. A session and another plugin's agents then
start without the tenets.

sdlc's own commands and agents have the tenets under either value,
because they rely on them:

- Every sdlc skill you can type carries the text at the head of its
  own, whether you typed it or Claude invoked it. With the key `on`
  this is a second copy, put there because in a long session the first
  is far back.
- With the key `off`, each of sdlc's agents gets the text at the head
  of its brief. With the key `on` it has it as every agent does.
- With the key `off`, a compaction brings the text back, as one of the
  files `reload-after-compact` reloads, for a conversation that ran an
  sdlc skill you can type and for each of sdlc's agents.

The base tenets are level 0, above an org's level 1, so an org's tenets
inherit them and need not repeat them. An org overrides one in its own
tenets: a tenet there carries a sub-item that names the base tenet by
level and name, as in `tenet:0.Loss needs a yes`, quotes it, and says
why. The base tenet then applies only in the overriding tenet's words
and at its rank. sdlc loads the base tenets' text as it stands and
reads no org's tenets, so an override reaches a session only where the
org's tenets are loaded too.

## Configuration

The config is YAML, in tiers. A higher tier wins per key, so a team
can commit a value to the shared file and one user can override it for
themselves. From lowest to highest:

| Tier | File | Tracked in git | Written by |
| --- | --- | --- | --- |
| Global user | `${XDG_CONFIG_HOME:-$HOME/.config}/sdlc/user-config.yml` | no | `/sdlc:sdlc-config-global` |
| Shared repo | `<repo-root>/.sdlc/repo-config.yml` | yes | `/sdlc:sdlc-config-repo` |
| Repo user | `<repo-root>/.sdlc/user-config.yml` | no, gitignored | `/sdlc:sdlc-config-user` |

A key set at no tier takes its default.

| Key | Values | Default | What it sets |
| --- | --- | --- | --- |
| `plan-confirm` | `ask`, `auto`, `auto-single-batch` | `auto-single-batch` | Whether the run waits for you to confirm the plan. `ask` always waits. `auto` waits only for a plan carrying a decision. `auto-single-batch` waits for that plan and for one of more than one batch. |
| `max-issues-per-batch` | positive integer | `8` | The most issues one batch holds. A larger grouping is split into more batches. |
| `seed-review` | `ask`, `accept-as-emitted`, `accept-recommended` | `accept-recommended` | How the seed theorem list is settled. `auto-accept` is a deprecated alias for `accept-as-emitted`. |
| `loop-end` | `ask`, `auto-when-clean` | `auto-when-clean` | Whether the end of the code loop waits for you. |
| `docs-loop-end` | `ask`, `auto-when-clean` | `auto-when-clean` | Whether the end of the documentation loop, before the PR is marked ready, waits for you. |
| `code-review-max-rounds` | positive integer, `unlimited` | `10` | The most review rounds the code loop runs on one PR. A loop that reaches it with a finding still to fix stops the run. |
| `docs-review-max-rounds` | positive integer, `unlimited` | `5` | The most review rounds the documentation loop runs on one PR. A loop that reaches it with a finding still to fix stops the run. |
| `independent-review` | `off`, `on` | `on` | Whether a PR gets an independent pass after merge readiness and before it is marked ready. |
| `independent-review-reviewers` | list of one or more reviewer entries | `['code-review:high']` | The reviewers an independent pass runs, in list order. |
| `merge-wait` | `monitor`, `skip` | `monitor` | Whether the run watches a ready PR until it merges. |
| `merge-poll-interval-seconds` | positive integer | `60` | The wait between two polls of a ready PR. |
| `merge-max-unchanged-polls` | positive integer | `720` | How many consecutive polls with no change pass before the run asks whether to keep waiting. |
| `merge-poll-error-retry-seconds` | positive integer | `30` | The wait before a poll that failed on a transient error is tried again. |
| `merge-poll-error-max-retries` | positive integer | `15` | How many consecutive polls failing on a transient error are retried before the next one ends the watch. |
| `ready-rewrite-approval` | `ask`, `auto` | `ask` | Whether grooming asks you to approve the acceptance criteria and the files-affected list before it rewrites the issue's body. |
| `orchestrate-statuses` | list of status names | `[Todo, Ready]` | The statuses an issue may be at for `/sdlc:orchestrate` to run on it. |
| `orchestrate-groom-statuses` | list of status names | `[Backlog, Todo, Ready]` | The statuses an issue may be at for `/sdlc:orchestrate-groom` to run on it. |
| `follow-up-issue-type` | `repo-default`, `ask`, a type name | `repo-default` | The type a follow-up issue you order is filed with. |
| `follow-up-issue-priority` | `repo-default`, `ask`, an option name | `repo-default` | Its priority. |
| `follow-up-issue-status` | `repo-default`, `ask`, an option name | `repo-default` | Its status. |
| `follow-up-issue-assignee` | `repo-default`, `ask`, `@me`, `none`, a login | `repo-default` | Its assignee. `none` files it unassigned. |
| `decision-detail` | `plain`, `detailed` | `plain` | How a decision question is written and shown. `plain` is in plain words, with the evidence shown only when you reply `details`. `detailed` shows the evidence under each option. |
| `decision-format` | `markdown`, `text` | `markdown` | The layout a decision question is printed in, under either `decision-detail` value. `markdown` uses headings, bold labels and nested bullets, to be rendered. `text` is indented, labelled lines, for where Markdown is not rendered. |
| `reload-after-compact-token-budget` | integer, at least `80000` | `100000` | How much text the `reload-after-compact` hook appends after a compaction. |
| `base-tenets-in-every-session` | `on`, `off` | `on` | Whether every session and every agent gets sdlc's base tenets, per "The base tenets". `off` leaves them to sdlc's own commands and agents. |

- A round cap counts every round of its loop on the PR, so a loop the
  PR is sent back to counts on from the rounds it already ran. The
  rounds of the code loop and of the documentation loop are counted
  apart. A rebase round and a style-fix round count against neither
  cap.
- A loop that reaches its cap with a finding still to fix stops the
  run, whatever that finding is. No config key sets how far a loop goes
  past its cap: your direction on the stop does, and without a number
  in it the loop stops again after as many rounds as the cap.
- A loop's end is clean when its last round left no finding to fix, per
  "How a finding is ruled". `auto-when-clean` starts the next stage on
  a clean end with no question. `ask` puts the end to you, and any
  answer but going on stops the run. Under `unlimited` a loop has no
  cap and runs until its end is clean.
- A plan that does not wait says so, naming the value that let it
  through.
- A status list is replaced whole by a higher tier's, never merged with
  it. A status name is matched ignoring case, and a name the board
  lacks matches nothing. An issue with no status is refused. A
  repository that tracks no status skips the status check.
- A reviewer entry is `code-review:<level>`, with `<level>` one of
  `low`, `medium`, `high`, `xhigh` and `max`, or `security-review`, or
  `skill:<name>`. Any other string is refused when the run resolves its
  config, a bare `code-review` and `code-review:ultra` included. An
  entry holding a colon is single-quoted in the file, as in
  `independent-review-reviewers: ['code-review:high', security-review]`.
  Like a status list, the list is replaced whole by a higher tier's.
- A `follow-up-issue-*` key applies to a field your order named no
  value for. `repo-default` files the issue with the target
  repository's own default and asks nothing, except for a priority or
  status the target configures with no default, which is asked.

## Skills

The verbs you run:

| Skill | Purpose |
| --- | --- |
| `/sdlc:orchestrate-groom <issue>` | Groom one issue until the readiness check passes, then stamp the verdict on the issue and set its status. Interactive. |
| `/sdlc:orchestrate <issue>…` | Plan, implement, review and bring to merge one or more issues, refusing any that fails the readiness check. |
| `/sdlc:git-review-pr <PR> [--generator-effort <low\|medium\|high\|xhigh>] [--full] [--mode <mode>]` | Review one PR outside an orchestrate run. `--mode` is `code-and-instruction-markdown`, the default, or `documentation`. |
| `/sdlc:git-review-pr <PR> --skill <name> [--level <low\|medium\|high\|xhigh\|max>]` | Run one review skill over one PR as a one-reviewer independent pass, outside an orchestrate run. `--level` is required with `--skill code-review` and refused with any other skill. |
| `/sdlc:orchestrate-cleanup <PR> [--stale-locks] [--review-state] [--dry-run]` | Remove what one merged or closed PR left behind, keeping the worktrees of agents that may still be running and touching no scratchpad, then bring the default branch up to date. |
| `/sdlc:orchestrate-cleanup --all [--scratchpad] [--tmp] [--stale-locks] [--review-state] [--dry-run]` | Remove what every run left in the repository, after one go-ahead, keeping what a running agent or session may still use unless `--scratchpad` or `--tmp` asks for it. |
| `/sdlc:orchestrate-analysis <PR>` | Report where one run's wall-clock time went, and how your picks compare with the recommendations per class of decision. |
| `/sdlc:orchestrate-slug <issue>…` | Print a name for the Claude Code session that works on the issues: a complete plain-English phrase from their titles, in sentence case, then each issue as `#N` in the order given, the whole line at most 80 characters. Writes nothing. |
| `/sdlc:tenets-test "<numbered list of tenets>"` | Grade each tenet in the list against sdlc's rules for writing a tenet, pass or fail with the evidence, then test the list as a set: whether each tenet settles a decision no other does, and whether each pair that can conflict has the intended winner. A tenet that another in the list overrides is left out of those tests across the list. Reads no issue and changes nothing. |
| `/sdlc:sdlc-config-global` | Create or update the global user config. Interactive. |
| `/sdlc:sdlc-config-repo` | Create or update the shared repo config. Interactive. |
| `/sdlc:sdlc-config-user` | Create or update your repo user config, and keep it gitignored. Interactive. |

A verb that takes an `<issue>` or a `<PR>` takes it as `N` or `#N`.
Each acts only on the repository Claude Code runs in, and refuses every
longer form, `repo#N`, `owner/repo#N`, `host/owner/repo#N` and a URL
alike, saying that it takes the item only as `N` or `#N`. Issue and PR
numbers share one sequence in a repository, so `#N` names one item.

`/sdlc:tenets-test` takes the tenets themselves as its one argument,
one per numbered item, and refuses anything else. An item's number says
which level the tenet is written at, and so what it inherits:

- `<level>.<n>` puts the tenet on a level: `0` is sdlc's base tenets,
  `1` the org, `2` the repo, `3` a component, and `4` and up the
  issues, from the top of the parent chain down to the issue itself. A
  tenet inherits every item on a lower-numbered level and none on its
  own, so the rule that a tenet adds to what it inherits is graded
  against those items alone. That holds for level 0 too: the skill
  reads no tenets file, so a tenet is graded against the base tenets
  only when the list gives them.
- Bare numbers, `1.`, `2.`, `3.`, make the whole list one level that
  inherits nothing.

A list that mixes the two forms is refused. The lines may come in any
order: the items are sorted by their numbers, and that order is the
priority the set is tested in. A tenet on a level below 4, or in a
bare-numbered list, needs a short name; one on level 4 or above does
not. The tenets are graded as written for the repository Claude Code
runs in and that repository's org.

A tenet can override one it inherits, in a sub-item that names the
inherited tenet, quotes it and says why. The overridden tenet then
applies only in the overriding tenet's words and at its rank, so its own
number no longer says where it ranks. It is still graded against the
rules for one tenet, but it is left out of the tests across the list:
its `Leave one out:` line reads `overridden by <number>`, the number of
the item that overrides it, and no pair under `Well-ordered:` includes
it. Without that, the list would be tested in the order the override
undoes.

The skills the plugin's own agents and skills load, which are absent
from the `/` menu:

| Skill | Purpose |
| --- | --- |
| `sdlc:orchestrate-readiness` | The bar an issue meets before the orchestrator runs on it, the grammar of an issue body, and the check that refuses an unavailable issue or traces the body against the code, skipping or narrowing that grading when the issue's readiness stamp allows, and returns what the body is missing. |
| `sdlc:what-counts-as-a-finding` | When a finding that something goes wrong counts, who shows that it does, when a PR breaks the default branch, and the signs that a fix needs a decision the issues do not make. |
| `sdlc:theorem-agents-interface` | What the parameters of a theorem agent's brief mean, and the classes a finding's consequence falls into. |
| `sdlc:agent-result-persist-interface` | What `sdlc-agent-result-persist` does: its modes, flags, paths and record grammar. |
| `sdlc:final-review-persist-interface` | What `sdlc-final-review-persist` does: its modes, flags, path, output grammar, the pass verdict and its exit statuses. |
| `sdlc:pr-read-cli-interface` | What the PR-read executables take, print and exit with. |
| `sdlc:reference-resolution` | The rule for an issue or PR reference a skill or agent receives: resolve it once with `github-ref item`, then name the item by its canonical reference, `host/owner/repo#N`, or by its number alone. |

## Agents

| Agent | Purpose |
| --- | --- |
| `issue-developer` | Implements one batch of issues on one branch and opens its draft PR, for the whole batch and before it reports, also when a decision the issues do not make or a failure stopped it. The exception is a stop for an approved resolving install to run: it then reports with the manifest changes pushed and no PR open. |
| `issue-fixer` | Applies the findings of a fixer brief to an open PR's branch, rejecting one that does not count, or rebases the branch onto its base, in a rebase round of the code loop or as a merge-readiness remedy. It resolves the conflicts it can, and stops with nothing pushed on one it cannot. |
| `code-documenter` | Corrects the comments in the files a round changed, before its review. |
| `style-checker` | Reports a round's style-guide violations: in code and instruction Markdown in the code loop, in documentation in the documentation loop. |
| `docs-writer` | Writes a PR's documentation in the documentation loop and fixes what that loop's rounds find in it; for a batch with no code to implement, also creates the branch and opens the PR, before it reports even when a decision or a failure stopped it. |
| `pr-merge-readiness` | Drives one PR, draft or not, through the merge-readiness gate: sends a branch that is behind or in conflict to `issue-fixer`, returns a failing required check or a requested change as `review loop needed`, re-runs a required check that did not run, and waits a bounded time on unfinished checks. Returns the state it ended on, a draft as `DRAFT`; a remedy that changed documentation as `documentation loop needed`; a conflict the fixer could not resolve, with both sides quoted, a way the PR breaks the default branch that the fixer names, a branch it could not free or a gate it could not read as a question, to which it proposes no answer; and a fixer brief it could not sign as a failed step. |
| `skill-pr-reviewer` | Reviews one PR as one reviewer of an independent pass: invokes the one review skill its brief names, posts one comment review carrying the skill's findings and a `PASS` or `FAIL` verdict, and stores the result. Leaves nothing on the branch. |
| `pr-finalizer` | Posts the run's review detail on a finished PR and writes the run's final section into its body. |
| `pr-monitor` | Watches one ready PR until it merges, closes unmerged, falls behind or into conflict, has a required check failing (`CHECKS FAILING`) or a review requesting changes (`CHANGES REQUESTED`), or sits unchanged long enough to ask whether to keep waiting. The one change it makes is the re-run of a required check that did not run. |
| `theorem-based-pr-reviewer` | Reviews one PR, spawning the generator, the assessor, the disprovers and the verifiers; before a batch's PR exists, seeds its theorem list from the issues. |
| `theorem-generator` | Searches one PR, or before one exists the issues a batch will close, for claims worth trying to disprove. |
| `theorem-assessor` | Assesses one generated theorem list against the issues, recommending an action per theorem and a theorem for each criterion none tests. |
| `theorem-disprover` | Tries to break exactly one theorem. |
| `counterexample-verifier` | Tries to reject exactly one disprover's counterexample. |

Every agent but `pr-merge-readiness` and `pr-monitor` runs in a
throwaway worktree under `.claude/worktrees/`, locked while the agent
runs. Those worktrees stay in place during a run and are removed by
the cleanup.

`issue-developer`, `issue-fixer`, `code-documenter`, `style-checker`
and `docs-writer` declare `memory: project`, so with memory turned on
in Claude Code each reads and writes its own entries under
`.claude/agent-memory/` in its worktree. The plugin commits none of
them and copies none out, so an entry is removed with the worktree
unless something outside the plugin recorded it.

`theorem-generator` runs at a reasoning tier the reviewer picks per
round. You can name one yourself: `--generator-effort` on
`/sdlc:git-review-pr`, or a tier you state during an orchestrate run,
which then holds for the whole batch.

## Executables

Each is callable by bare name once the plugin is enabled.

An executable that takes a PR or an issue, as an operand or as `--pr`,
`--issue` or `--issues`, takes it in any form `github-ref item`
accepts for that type: `N`, `#N`, `repo#N`, `owner/repo#N`,
`host/owner/repo#N` or the item's URL. A form that leaves out parts
takes them from the checkout's `origin` repository, and the executable
works on the canonical `host/owner/repo#N` either way, so a short form
and its full form name the same state. A reference `github-ref`
refuses is a usage error in an executable that parses it itself; one
that hands its PR to `pr-view` reports the refusal as a failed
`pr-view` call. Narrower than that:

- `sdlc-readiness-check` and `sdlc-readiness-stamp` grade this
  checkout's tree, so each refuses an issue outside the `origin`
  repository.
- `sdlc-agent-result-persist --mode dispose` takes what an `--issues`
  member leaves out from the PR's repository, and refuses a member
  outside it.
- `sdlc-orchestrate-cleanup` refuses a PR outside the `origin`
  repository.
- `sdlc-orchestrate-analysis` hands its PR to `pr-view`, and reports a
  reference `pr-view` refuses as its own usage error, exit 2, rather
  than as a failed call.

An executable that refuses an item outside a repository compares
repository names ignoring case.

An executable that reaches a `github-ref` call with no `github-ref` on
`PATH` exits with an error. `sdlc-orchestrate-cleanup` reaches one
under `--pr` and under `--review-state`, and fails there without it.
`--all` without `--review-state` runs to the end without it, but keeps
every issue branch: `issue-view` needs `github-ref` to report an
issue's state, and an issue whose state is unread counts as open.

| Executable | Purpose |
| --- | --- |
| `sdlc-agent-result-persist` | Writes and reads the review pipeline's state, and derives from it where a round stands, each theorem's disposition and severity, the verdicts and the posted review. |
| `sdlc-final-review-persist` | Stores a PR's independent passes: `begin` starts a pass on a head with the reviewers it expects, `result` stores one reviewer's verdict and detail, `print-pass` prints the latest pass, or the latest on a given head, with its verdict and each reviewer's, and `print-detail` prints one reviewer's detail. |
| `sdlc-decision` | Checks and stores a decision record and prints its question, stores your answer, prints a record or its question again, and reports whether a design question still waits on you. `ask` requires `--detail <plain\|detailed>`, the view it prints the question in, and `--format <markdown\|text>`, the layout; without either, or with any other value, it exits 2 and stores nothing. Under either view it refuses a record with an option lacking evidence. A record of class `run-adjustment`, `rebase-conflict` or `loop-cap-reached` is a stopped run's: `ask` refuses one that carries a recommendation or a reason, or that holds anything but two options, abandon then discuss, and still requires a recommendation and a reason of every other class. `answer` closes such a record on a pick of its abandon option, or on `none` with the statement you said yes to as the reply, and refuses a pick of the discuss option, which settles nothing. Its log and `print` hold `none` where the recommendation stands. Under `plain` it also refuses, with exit 3 and a message naming the slot and the form, a record whose problem, option text, cost or reason holds any of these, whatever quote marks surround it: a backticked literal; a `<path>:<line>`; a Markdown heading marker, two to six `#` and a space; or a placeholder, lowercase letters, digits, hyphens or underscores between `<` and `>`, such as `<url>`. A single `#` before a number, as in an issue reference, is no heading marker, and a placeholder holding an uppercase letter or a space, such as `<N>`, is not refused. The check keys on forms that are code wherever they appear, never on punctuation: whether a quote is worth showing is the writer's to judge. `question --detail <plain\|detailed> --format <markdown\|text>` prints any record in the view and layout named, whatever `ask` was given, and with neither flag prints the question as `ask` printed it. `question` takes the two flags together: either one without the other is a usage error, as is `--format` on `answer`, `print` or `pending`. The view and the layout change nothing else about a record: its option ids, its log, the files it stores, and what `answer`, `print` and `pending` do with it are the same under either. `ask --supersedes <n>` stores a record that stands in for record `<n>` and closes each problem still open on it as superseded, or does neither; it refuses when record `<n>` does not exist or has no open problem. A superseded problem is closed: `pending` does not report it, `answer` refuses it, and `print` shows it as `superseded by <m>`, `<m>` the record that replaced it. |
| `sdlc-readiness-check` | Refuses an issue that is closed, closed by an open PR, named by a local branch or at a status not allowed; otherwise grades the mechanical acceptance bullets of its body against the tree and prints one line per gap, an `## Abandoned` section being a gap and no refusal. |
| `sdlc-readiness-stamp` | `check` reads an issue's readiness stamp and prints whether a re-check can be skipped, narrowed to a diff, or has to run in full; `write` records a `ready` verdict as the stamp, refusing unless the working tree is clean and at the tip of the default branch; `write --fast-forward` brings the checkout to the tip of the default branch before stamping, and refuses when a file the stamp lists changed on the way there. |
| `sdlc-orchestrate-cleanup` | Removes worktrees, local branches and scratch for one merged or closed PR, or for the whole repository with the scratchpads of its dead sessions, keeping what a running agent or session may still use unless `--scratchpad` or `--tmp` is passed, then brings the default branch up to date. |
| `sdlc-orchestrate-analysis` | Prints the time report and the per-class decisions table behind `/sdlc:orchestrate-analysis`. Writes nothing. |
| `sdlc-pr-monitor` | Polls one ready PR until it merges, closes unmerged, falls behind or into conflict, has a required check failing or a review requesting changes, or sits unchanged for the configured number of polls, retrying a poll that fails on a transient error. Its last line names the outcome, `CHECKS FAILING` and `CHANGES REQUESTED` among them, the first when both hold. Its one change on GitHub is the re-run of a required check that did not run, through `sdlc-pr-blockers --rerun` on each poll of a PR neither behind nor in conflict; it changes nothing in the repository, and its one write is a temporary file it removes on exit. |
| `sdlc-pr-blockers` | Prints what blocks an open PR that a run can act on, one line each and nothing when there is none: `failing` for a required check that ran and did not pass, `not-run` for a required check that was cancelled, failed to start or went stale, and `changes-requested` for a standing review requesting changes, by a reviewer with write access, that is not the run's own and that no PR comment by the authenticated user marks handled. A check that is optional, queued, running or never created is no blocker. `--rerun` also re-runs each `not-run` check of a GitHub Actions run: at once on the run's first attempt, and on a later attempt only 30 minutes after it ended. A read of a run's attempt or a re-run request that GitHub refuses is reported on stderr and leaves the exit status alone, and a job whose run could not be read is not re-run. Keeps no state. |
| `sdlc-pr-round` | Prints the number of the review round under way on a PR. |
| `sdlc-pr-adjustments` | Prints the comments posted on a PR since the previous round, less the plugin's own. |
| `sdlc-fixer-brief` | Prints a PR's most recent comment when it is a fixer brief; with `--all`, every brief the PR carries. |
| `sdlc-records-chain` | Reports each complete chain of review-detail comments posted on a PR, and the rounds it holds. |
| `sdlc-pr-post-theorem-records` | Posts a PR's review detail as a chain of comments, each within GitHub's comment size limit, covering the rounds no earlier chain holds. |
| `sdlc-pr-body` | Splits a PR body file around the final section, and joins the parts back into one file. |
| `sdlc-extract-lines` | Copies a line range of one file, verbatim, into another. |
| `sdlc-posted-by` | Signs a body file in place with the line `Posted by <poster> for <user>`, replacing a signature the file already ends in. Leaves the file unchanged when `github-whoami` is missing or exits non-zero. |

## Hooks

| Hook | What it does |
| --- | --- |
| `orchestrate-status` | Draws the status line of an `/sdlc:orchestrate` run under the prompt, and registers `/orchestrate-status [on\|off]`, which hides or restores the line and with no argument flips it. |
| `reload-after-compact` | After a compaction, in an orchestrate run or outside one, appends one message holding the full text of the skills the conversation invoked and of the rule files it read, within `reload-after-compact-token-budget`, replacing any earlier such message. With `base-tenets-in-every-session` `off`, the base tenets are among those files for a conversation that ran an sdlc skill you can type and for each of sdlc's agents. The message shows as one summary line. |
| `base-tenets` | Gives the text of sdlc's base tenets to every session and every agent, beside `CLAUDE.md`, or with `base-tenets-in-every-session` `off`, only to each of sdlc's agents, at the head of its brief. Under either value, puts it at the head of every sdlc skill you can type. |

Both `reload-after-compact` and `base-tenets` read the config files
themselves. Each checks only that a file can be read, its
`schema-version`, and the keys that hook uses, so an error in any other
key does not reach it. On an error, a file that exists and cannot be
read included, the hook prints one line naming the file and what is
wrong with it, and uses no key's default in its place:

- `base-tenets` acts as with `base-tenets-in-every-session` `off`.
- `reload-after-compact` reloads nothing, the base tenets included, at
  every compaction until the file is fixed.

`base-tenets` reads only `base-tenets-in-every-session`, so a
`reload-after-compact-token-budget` outside its allowed values stops
the reload and changes nothing `base-tenets` does.

`orchestrate-status` files each agent it sees spawned under the PR the
agent's brief names: the brief's `--pr` operand, as `N` or `#N`, or a
`PR #N` the brief opens with. An issue number elsewhere in a brief
names no PR, so a brief that names only issues, the seed reviewer's
included, is recorded under none. The PR's repository is the
checkout's, which the hook resolves once per session by running
`github-ref origin` in the session's working directory.

A process a hook starts has no plugin directory on its `PATH`, so the
hook reads where the enabled `github-tools` is installed from
`claude plugin list --json`, once per session, and puts that `bin/`
ahead of `PATH` for `github-ref` and for the progress read. With no
enabled `github-tools` to find, neither the repository read nor the
progress read can run, and each fails as any failed read does.

## Files it writes

In the repository: each batch's branch and its commits, pushed to
`origin`; agent worktrees under `.claude/worktrees/`; scratch under
`.claude/tmp/`; and the repo tiers' config files, when you run their
verbs.

On GitHub: each draft PR, its reviews, the fixer-brief, adjustments
and review-detail comments on it, the comment marking a review that
requested changes as handled, which carries the line
`<!-- sdlc:requested-changes <review url> -->`, the final section of
its body, a re-run through GitHub Actions of a required check that
ended without a result, or, by `gh run rerun --failed`, of one that
failed for a cause outside the branch, the status and assignee of its
issues, and the readiness stamp, one comment on each issue a check
found ready.

Every PR body, PR comment and review among those ends with a signature
line:

```text
Posted by <poster> for <user>
```

Once GitHub writes run as an App, GitHub shows the same `<slug>[bot]`
author on all of them, so the line is what tells them apart.
`<poster>` is the agent that posted the body, or `orchestrate` for a
post the main session makes; a review-detail comment names
`pr-finalizer`. `<user>` is the name `github-whoami` prints for the
checkout's repository, and the line is written whether or not an App
identity is configured. Issue comments, the readiness stamp included,
carry no signature, and commits keep the identity git gives them.

A body is signed immediately before it is posted, and a body that
cannot be signed, because `github-whoami` is missing or exits
non-zero, is not posted. When `github-whoami` is missing the step
fails with `sdlc-posted-by`'s own message, which says to enable the
`github-tools` plugin; when it exits non-zero the step fails with
`github-whoami`'s message. The body of a PR is signed a second time
once the PR is open, because the closing lines are appended below the
body as it is opened, and the signature belongs last. When that second
signing
fails the PR stays open with its signature above the closing lines,
the run carries on with it, and `pr-finalizer`'s rewrite of the body
moves the signature to the end. The final section of the body records
the failure.

Outside every repository, the review state. With `<repo-dir>` for
`${XDG_STATE_HOME:-$HOME/.local/state}/sdlc/<host>/<owner>/<repo>` and
`<round-dir>` for `<repo-dir>/pr<pr>/round<round>`:

| File | What it holds |
| --- | --- |
| `<repo-dir>/repo.yml` | The host, owner and name of the repository the directory is for. |
| `<round-dir>/log` | The round's log: when each agent of the round started and finished, and the commit the round reviewed. |
| `<round-dir>/<theorem>-<agent>` | One agent's full report. |
| `<round-dir>/records` | The round's theorem records, which the next round carries forward. Round 0's is the settled seed list. |
| `<round-dir>/review` | The round's full review, of which the review posted on the PR is a summary. |
| `<round-dir>.voided-<instant>/` | The whole directory of a round whose branch moved under it, set aside. |
| `<repo-dir>/pr<pr>/agents` | One record per agent spawned for the PR, which is how the cleanup finds the PR's worktrees. |
| `<repo-dir>/pr<pr>/final-review/pass<k>/` | One independent pass of the PR: the head it ran on, the reviewers it expected, and each reviewer's verdict and detail. |
| `<repo-dir>/pr<pr>/decisions/<n>/` | One decision put to you about the PR: the record, the question as printed, a log of what was asked, picked and superseded, and your replies verbatim, or, for a stopped run's decision closed on a direction, the statement you said yes to. |
| `<repo-dir>/issue<N>/decisions/<n>/` | The same, for a decision asked before a PR exists: a grooming session's, or a batch's before its PR is open. |

A PR's directory is kept through the merge and is deleted only by
`/sdlc:orchestrate-cleanup --review-state`. No command of this plugin
removes an `issue<N>/` directory.

Also outside every repository:

- The global user config, when you run `/sdlc:sdlc-config-global`.
- `${XDG_STATE_HOME:-$HOME/.local/state}/sdlc/reload-after-compact/<session>/<loop>.json`,
  the `reload-after-compact` hook's record of what each conversation
  loaded. No command of this plugin removes these files.
- Staging files in the session's scratchpad, which go with the
  session.

## Where it finds Claude Code's own files

Claude Code keeps the global `CLAUDE.md`, your rules and skills, the
installed plugins and the session transcripts in its config directory.
The plugin takes that directory to be `CLAUDE_CONFIG_DIR` when the
variable is set and not empty, and `$HOME/.claude` otherwise. A session
started under another account's config directory therefore gets that
account's rules, skills and plugins, and a session with the variable
unset finds everything where it always was.

| What looks | What it finds there |
| --- | --- |
| Every agent | The global `CLAUDE.md`, which it reads before anything else. |
| `reload-after-compact` | A skill invoked without a plugin prefix, under `skills/`; the installed plugins, through `plugins/installed_plugins.json` and `plugins/cache/`. It reloads no file under `rules/`, since Claude Code restores those itself. |
| `sdlc-agent-result-persist` | The transcript of each review agent, under `projects/`, whose path it records in the round's log. |

For a skill invoked without a plugin prefix, `reload-after-compact`
reloads the first `skills/<name>/SKILL.md` it finds, looking in this
order:

1. The `.claude/` of Claude Code's managed settings directory:
   `/Library/Application Support/ClaudeCode/.claude`, then
   `/etc/claude-code/.claude`.
2. The config directory.
3. The project: the `.claude/` of the directory the session started in,
   then of each directory above it, up to and including the root of the
   working tree. Outside a working tree it goes on up instead. Either
   way it stops below your home directory. When the root of a linked
   worktree has no `.claude/skills`, the `.claude/` of the main
   checkout follows.
4. The plugins: sdlc itself, then each installed plugin, in the order
   `plugins/installed_plugins.json` records them.

An agent does not work the directory out itself: it runs `claude-home`,
which `cc-tools` puts on `PATH`, and reads `CLAUDE.md` in the directory
that prints, so no agent spells the rule for choosing the directory.
`reload-after-compact` and `sdlc-agent-result-persist` do not run
`claude-home`: each applies the same rule in its own code, and their
tests and the prose describing them spell it again. A change to the rule is
therefore made in `claude-home` and in every file of this plugin that
spells it. Each of those names `CLAUDE_CONFIG_DIR`, so a search of the
plugin for that name finds them all.

## Dependencies

| Plugin | What sdlc uses from it |
| --- | --- |
| `issues` | The issue verbs, `issue-view` for the readiness check, and `issue-comment` for the readiness stamp. Version 0.20.0 or later, the first whose `issue-comment` takes `--marker`. |
| `git-tools` | Branch creation, branch sync, the branch-name grammar and the default-branch lookup. |
| `github-prs` | Every PR read and write, `/pr-abandon` included. Version 0.16.0 or later, the first whose `/pr-abandon` takes the reason a PR was abandoned for. |
| `cc-tools` | `claude-home`, which prints Claude Code's config directory. Version 0.12.0 or later, the first with `claude-home`. |
| `github-tools` | `github-ref`, which parses every issue and PR reference a skill, agent or executable is given, and resolves the checkout's `origin` remote to the repository a run works in, and `github-whoami`, which prints the user's name that every PR post is signed with. |

`yq`, the mikefarah build at v4 or later, comes with no plugin and is
installed on the machine. Without it `sdlc-decision` exits with an
error in place of asking a question.
