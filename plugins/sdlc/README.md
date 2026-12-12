# sdlc

Takes GitHub issues from a rough description to merged pull requests:
it grooms each issue until it can be implemented without stopping to
ask, implements the issues in parallel agents, reviews each PR by
trying to disprove claims about it, brings each PR you approve to the
point where it can merge, and removes what the run left behind once it
has.

## Why use it

- **You are asked only what is yours to decide.** Every choice the run
  puts to you arrives as numbered options in plain words, with a
  recommendation and the evidence behind each option one reply away,
  and a class of question you would answer the same way every time can
  be settled once, in config.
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
  `github-prs` 0.14.0 or later, `cc-tools` 0.12.0 or later and
  `github-tools` 0.2.0 or later.
- A repository whose pull requests are on GitHub. Every PR is opened,
  read, reviewed and commented on through `github-prs`, which works
  through `gh`.
- `.issues/repo-config.md` in the repository. Without it a run stops
  and names `/repo-config`, the command that creates it.
- The mikefarah build of `yq`, v4 or later, on the machine. The
  questions a run puts to you are checked with it.
- `cmark-gfm`, GitHub's Markdown parser, on the machine. The readiness
  check reads every issue body with it.
- A session in the repository's primary clone. `/sdlc:orchestrate`
  stops when it is started from a worktree.
- For each issue you hand it: the issue is open, no open PR already
  closes it, no local branch in the clone names it, and, where the
  repository tracks a status, its status is one the config allows.

## Starting a run

Groom each issue, then run the orchestrator on the groomed issues:

```text
/sdlc:orchestrate-ready 101
/sdlc:orchestrate-ready 104
/sdlc:orchestrate 101 104
```

`/sdlc:orchestrate-ready` is a conversation about one issue. It ends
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
   instruction Markdown, each followed by fixes, until a round approves
   with no findings or the loop reaches its round cap. While a
   regression the PR introduces, or a finding whose fix an issue's
   purpose needs, is open in what the loop reviews, the loop ends only
   on your pick, per "A regression the PR introduces" and "How a
   finding gets its ruling".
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

### The purpose of an issue

An issue body opens with a `## Purpose` section: what you want to have
once the issue is done, and what you care about on the way there, as
prose in your own words. The run weighs everything else against it. A
body whose criteria all pass can still leave you without what you
meant, and a decision can offer a way forward that achieves nothing;
the purpose is what lets the readiness check, the review and every
decision catch that.

```markdown
## Purpose

<what the owner wants to have once this issue is done, in the owner's words>
```

The readiness check refuses a body:

- with no `## Purpose` section, or one that carries no text: a
  section holding nothing but headings, thematic breaks and HTML
  comments carries none;
- whose purpose says what to build, such as a file, function, section,
  script or flag to add or change, where it should say what you want;
- whose acceptance criteria can all pass while you still lack what the
  purpose says, naming the situation in which that happens;
- that rests on an outside fact a test shows false.

An issue groomed before version 0.122.0 has no purpose, so it is
refused until `/sdlc:orchestrate-ready` gives it one.

An **outside fact** is a statement the body makes about how a tool or
system outside the repository behaves, which the purpose or the design
depends on. An assumption nobody tested or confirmed is what a purpose
can fail on, so a full readiness check settles each one:

- **Tested.** Where a read-only command settles the statement, the
  check runs one and quotes the command and its output. A statement the
  test shows false is a gap.
- **Asked about.** Where only a command that changes a file or remote
  state settles it, or the command needs a tool that is not installed,
  the check runs nothing and lists the statement under `Needs:`, with
  that command or tool. Grooming asks your permission to run the
  command or install the tool, and never asks you to run a command for
  it. On your no, the statement is handled as an untested one.
- **Confirmed.** Where no command settles it, the check lists the
  statement under `Untested:`, and grooming puts it to you to confirm
  or correct. A corrected statement replaces the original in the body.

The grooming rewrite records each statement a test showed true, and
each you confirmed, in a `## Outside facts` section directly after the
purpose, and no later check tests or lists a statement recorded there:

```markdown
## Outside facts

- <statement> — tested: `<command>` printed `<the output line that settles it>`
- <statement> — confirmed by the owner
```

`Needs:` and `Untested:` change no verdict. `/sdlc:orchestrate` prints
both for each issue and carries on.

### Grooming

`/sdlc:orchestrate-ready` checks the issue against the readiness bar
and lists every gap it found before its first question. A gap the
rewrite repairs is listed with its repair. A commitment the design
makes with no criterion covering it is listed with no answer, because
its criterion is proposed only in the closing approval, once the design
is settled. Every other gap is listed with the answer the skill
proposes. From there:

- A gap about the purpose is put to you before any other question. For
  a missing purpose the recommended option is one proposed from the
  body's prose, and a purpose goes into the body only as your answer
  says.
- A gap with one possible repair is repaired without a question, and
  the final report lists it. That covers the list items of an
  `## Acceptance` section, whatever their marker or indent, which move
  under the acceptance headings the body lacks, a sentence that
  prescribes an
  implementation step the implementer can derive, which is restated as
  the outcome it was meant to produce, and a gap whose repair lies in a
  system the repository holds no source or config for, where the body
  states what the change assumes of that system. That assumption is an
  outside fact, and is tested or put to you as one. A design commitment
  with no criterion needs no question either when the sentence that
  makes it is taken out for another gap whatever you answer, with no
  restatement put in its place. Out-of-repository work taken out of a
  body is offered as a separate issue, filed only on your yes. Missing
  acceptance headings are not repaired this way when the body has no
  `## Acceptance` list item to move under them: acceptance bullets
  under any other heading, and a body whose `## Acceptance` section
  holds none, are settled in the closing approval.
- Only the exact headings count. The acceptance sections, their
  `### Mechanical` and `### Semantic` sub-headings and
  `## Files affected (floor)` are recognized by their exact text, and
  no meaning is read into any other heading. A section under another
  heading whose every list item lists a path is reported by its
  heading, and grooming settles it by what it states. One that states
  what the change affects has its paths moved into the files-affected
  list and its bullets into the acceptance sections, through the
  closing approval. One that states what the change does not affect is
  removed, because the files-affected list is a floor and not a fence;
  a sentence in it stating a behavior that must still hold is put to
  you as a restatement, as a sentence that forbids changing something
  is.
- The acceptance criteria and the files-affected list are settled
  together in a closing approval. It comes once every design question
  has your answer, and its criteria are worked out against the design
  as the rewrite will leave it, with your answers in place. A
  commitment the design makes that no criterion in the two acceptance
  sections makes checkable is a gap settled there: a criterion is
  proposed for it, whether or not the body already has criteria. No
  criterion is proposed for a commitment the design does not make,
  which is a design decision instead.
- `theorem-assessor` assesses the criteria before the closing approval,
  each time they are written. Per criterion it recommends accepting it,
  rejecting it, moving it between `### Mechanical` and `### Semantic`,
  merging it, splitting it or rewriting it, with its reason, and it
  proposes a criterion for each design commitment none covers.
- A change to what a criterion commits to edits the design. Rejecting a
  criterion, a merge that drops a claim, and a rewrite that narrows or
  changes a claim each edit the design sentence the criterion was
  derived from, as the reason says: the commitment is removed, narrowed
  or restated. The reason is yours when you rule on the criterion, and
  the assessor's when its recommendation is applied without your
  ruling. A criterion you decline is a rejection on your reason, and
  you are asked what to change about the commitment when you give none.
  A change of form only, such as a split, a move between the sub-lists
  or a rewrite that only names the artifact, leaves the design as it
  is. The criteria and the design edits are written into the body
  together, so the design and its criteria agree, and the final report
  lists each edited sentence with its text before and after and the
  reason.
- A rejected criterion is not proposed again in the session that
  rejected it. Between sessions the edited design is the only record: a
  commitment the rewrite removed yields no criterion again, and a
  session that ends before its rewrite lands records nothing, so the
  next one may propose the criterion again.
- `ready-rewrite-approval` sets the shape of the closing approval:
  - `ask` shows each criterion with the assessor's recommendation, you
    rule on each, and the rewrite follows your rulings.
  - `confirm`, the default, applies every recommendation and puts the
    whole draft body to you as one question: the criteria, the
    files-affected list, and each design edit with its text before and
    after and its reason. A yes rewrites the issue from the draft. A no
    falls back to `ask` for this issue, starting from the criteria as
    derived, with the recommendations beside them. A reply that names
    corrections has them applied, and every other criterion is then
    ruled on as under `ask`.
  - `auto` applies every recommendation and rewrites the issue with no
    question, printing the criteria and the file list it wrote.
- Every other gap is a design decision the body leaves open, and is put
  to you as a question, one per turn. In the detailed view, or after
  you reply `details`, each names the place in the repository that
  already does the thing, or the search that found none. No such
  question offers an option that leaves the purpose unmet. When no way
  forward keeps it, grooming asks nothing: the issue has a purpose gap
  naming the problem, and stays not ready until the purpose or the
  design changes.
- A sentence that forbids changing a named file, directory, component
  or behavior is such a gap, whatever its wording: "unchanged", "as
  is", "do not touch". A frozen artifact can be left broken by the
  change around it, and the sentence would then excuse the breakage.
  The question proposes the behavior that must still hold after the
  change, such as "`/gh-create-identity-app` still creates a working
  identity". The restatement you accept replaces the sentence, and a
  criterion that tests the behavior joins the acceptance criteria.

The status is set only when the check returns no gap and leaves no
outside fact under `Needs:` or `Untested:`, every design question has
your answer and the closing approval is settled. A session
that ends with any of them open leaves the issue not ready and its
status unchanged. Only an open design question carries over: the next
time you groom the issue, the session resumes on that question. A
closing approval left unanswered is not resumed; the next session works
its criteria out again.

### How the check reads a body

The readiness check reads a body as GitHub renders it. It parses the
body with `cmark-gfm`, GitHub's own Markdown parser, and grades the
blocks that parser returns, so the check and a reader of the issue's
page see the same sections, bullets and code blocks:

- A section starts only at a level-2 heading at the top level of the
  body, written with `##` or underlined. A heading inside a list item
  or a block quote starts nothing, and a line opening with `##` inside
  a fenced block is that block's content.
- A fenced block that is never closed swallows what follows, as on the
  page. A section it swallows is graded as absent, and the open fence
  is no gap of its own.
- Under `### Mechanical` and `### Semantic`, each item of a list
  directly under the heading is one bullet, whatever its marker. A
  mechanical bullet is graded as written and may run over several
  lines, with any item nested under it as part of it, so one whose `in`
  or paths wrap onto the next line reads as it would on one line. Every
  other block under `### Mechanical`, such as a paragraph or a code
  block, is a gap naming its kind and its line in the body.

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
available, whether its `## Purpose` section is present and carries
text, and grades its mechanical acceptance bullets against the
tree. A gap found there is followed by a full check. With none, the
stamp decides the rest:

| The issue's stamp | The rest of the check |
| --- | --- |
| Its hash and version match, and the default branch has changed none of its files since the stamped commit | Skipped: the verdict is `ready`. |
| Its hash and version match, and the default branch has changed one of its files | Narrowed: it grades only whether that diff breaks the body, and re-grades nothing the diff leaves unchanged. |
| There is none or it cannot be read, the body or a blocked-by edge changed, another sdlc version graded it, or its commit is not an ancestor of the default branch | Run in full. |

A file the diff renames counts as changed under its old and its new
path. A Jira tracker carries no stamp, so every check there runs in
full.

`/sdlc:orchestrate-ready` writes the stamp after its final `ready`
verdict, once no design question waits on your answer.
`/sdlc:orchestrate` writes it after a `ready` verdict from a narrowed
or full check. Neither writes it while that check lists an outside
fact under `Needs:` or `Untested:`, so a stamp never vouches for an
assumption nobody settled, and neither writes after a skipped check.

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
`/sdlc:orchestrate-ready` then sets no status and reports the issue as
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

### The seed theorem list

Before a batch's developer starts, `theorem-generator` writes a first
list of theorems from the issues alone, and `theorem-assessor`
assesses it: a recommended action per theorem, and a proposed theorem
for each acceptance criterion none tests. The first review round
starts from the settled list, so work that goes beyond the issues
shows up there as new theorems.

The list holds one theorem per issue that tests its purpose: that the
change gives the owner what the `## Purpose` section says, quoted
whole. The assessor may recommend rewriting it and never rejecting it,
since a rejected purpose theorem would leave the purpose untested. A
batch that skips the seed and the code loop gets it in its
documentation rounds.

`seed-review` sets how the list is settled:

- `accept-recommended`, the default, applies every recommendation and
  does not wait.
- `accept-as-emitted` keeps the list as generated and does not wait.
- `ask` shows you the theorems recommended for a change, then the
  coverage gaps, then the rest, and takes your rulings: accept, reject,
  change settle mode, merge, split, rewrite or add. A theorem you do
  not name is accepted as generated.

The list and its assessment are shown under every value.

### Review rounds

A round of the code loop first checks whether the PR's base has moved
under it, per "A base that moves during the code loop" below. It then
runs `code-documenter`, which corrects the
comments in what changed, then `style-checker`, whose findings go to
`issue-fixer` before the review, then `theorem-based-pr-reviewer`. The
reviewer generates theorems for what changed since the last round,
carries forward those still standing, has each one attacked and each
counterexample re-checked, and posts a review on the PR. Findings go
to `issue-fixer` in a brief posted as a PR comment, and the next round
reviews its commits.

What you say about a round, such as rejecting a finding, changing its
severity or naming a defect it missed, is posted on the PR as an
adjustments comment, and the next round reads it.

A loop ends when a round approves with no findings, or at its round
cap, where every finding still open reaches you as one decision.
Whether a clean end waits for you is set by `loop-end` for the code
loop and `docs-loop-end` for the documentation loop. While a
regression the PR introduces, or a finding whose fix an issue's
purpose needs, is open in what the loop reviews, the loop ends only on
your pick, per "A regression the PR introduces" and "How a finding
gets its ruling" below.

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

1. A ruling that names the conflict.
2. A rule the repository's instruction Markdown states, such as the
   one that settles a conflicting plugin `version` line.
3. Both sides kept together, where their changes edit different parts
   of the conflicting region or one already contains the other.

A conflict none of them settles is a design decision. The fixer aborts
the rebase, pushes nothing, and the conflict is put to you; your answer
travels in the next rebase-round brief. Any other stop, such as a
refused push, is an escalation: the orchestrator's ruling on it, or
yours where the question is yours, travels in the next brief likewise.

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
with the reason.

Every option of a decision, whatever the decision is about, shows
beside its id what it does to the purpose of the issues concerned, as
in `P1.2 (purpose: holds)`:

- `holds`: under this option you still get what every purpose says.
- `unmet`: you do not, and the option says what you would lack.
- `not-applicable`: the outcome is not known when the question is
  asked. Only an option proposing a missing purpose, and one that asks
  you to name what to do, carry it.

No class of decision is exempt, because any way forward you are offered
can leave an issue achieving nothing. The options are built so that
you are not offered one that does. Filing a follow-up issue or leaving
a finding unfixed is offered only where the purpose still holds. The
only `unmet` option a run offers is sending the issue back to grooming, per
"Sending an issue back to grooming" below, and it is never recommended
while another option holds. When no way forward holds, the options are
sending the issue back, which is recommended, and naming what to do
yourself. When the rules leave one option, it is taken with no
question.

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

A **standing ruling** is a config key that answers one class of
decision in advance, so the run applies the answer and reports it
rather than asking:

- `outside-criteria-finding: fix-in-pr` fixes, in the PR at hand, a
  finding whose fix lies outside the issue's acceptance criteria, when
  every file the fix touches is in this repository, the PR is still a
  draft, and the fix leaves no choice open. A finding that fails any of
  those is put to you. A regression the PR introduces is never such a
  finding, and neither is one whose fix an issue's purpose needs,
  whatever the criteria cover.
- `recurring-finding-class: fix-class` has the next fix cover every
  instance of a class of finding once that class has been filed on two
  consecutive rounds. A class that recurs after that is put to you.

Set to `ask`, either key puts every decision of its class to you. A
decision a standing ruling settled is named in the round's report and
recorded in the PR's final section as that key's ruling.

### How a finding gets its ruling

Anything that reports something wrong with a PR is ruled the same way,
whatever loop or stage it comes from: a review or style finding, a
documentation criterion graded not met, a deferred documentation edit
graded unfixed, an observation outside the diff, an agent's escalation,
a finding still open at a loop's end, a blocker from merge readiness,
and what an independent reviewer reports. The first of these that
settles it gives its ruling:

1. **A regression the PR introduces is fixed**, per "A regression the
   PR introduces".
2. **A fix an issue's purpose needs is made**, whatever the acceptance
   criteria cover. A finding that, left unfixed, leaves you without
   what the purpose says is in scope for that reason alone.
3. **A ruling the issue body or the repository settles is applied**,
   when it leaves every purpose holding: a fix a criterion covers, a
   fix or no fix a quoted sentence calls for.
4. **A standing ruling from config is applied.**
5. **What remains is put to you**, with only the options the earlier
   ones leave open.

A regression's fix and a fix a purpose needs are never carried as a
note while unfixed, and each starts a fix round even after a review
approved with no findings. Such a fix is put to you before its fix
round only when it conflicts with a sentence of the issue or, for a
purpose's fix, of the repository. Every option of that question makes
the fix and carries the edit the sentence needs.

A run never edits an issue's `## Purpose` or `## Outside facts`
section. An option whose edit to the issue would change its purpose is
not offered, and sending the issue back to grooming stands in its
place.

**A finding no loop closes reaches you.** The run counts, for each fix
it hands a fixer, the consecutive fix rounds that leave it unfixed. A
round leaves a fix unfixed when the fixer reports it so, or when the
loop's next check or review reports the same defect again, whatever
the fixer reported. When the count reaches
`unfixed-finding-max-rounds`, the fix is put to you, in every loop and
stage, a regression included. A round that fixes it resets the count,
and so does your answer to fix it, so it comes back to you only after
that many more rounds leave it unfixed. A loop at its round cap is the
same rule: every finding still open there reaches you in that end's
question. So no finding stays open with no path to you, and none is
retried without limit.

### Sending an issue back to grooming

When no way forward gives you what an issue's purpose says, the run
offers to send the issue back to grooming. It happens only on your
pick, and the run waits for it with no time limit. Then, in order:

1. The PR is closed without merging and its branch deleted on the
   remote.
2. The PR's worktrees, local branch and scratch are cleaned up.
3. Every issue the PR closed is set to Backlog, where the repository
   tracks a status.

Nothing more runs for the PR, and the summary lists it as needing your
attention, with the purpose that was at stake and each step's result.
When you pick naming what to do yourself, the run does what your reply
names.

### The documentation loop

Once the code loop has ended, `docs-writer` writes the documentation
the change calls for, and the loop reviews it in rounds of its own:
`style-checker` over the documentation files the PR touched, then the
reviewer, working from the issues' `## Documentation acceptance`
criteria and from each place documentation restates a fact the PR
changed. `docs-writer` fixes what a round finds, except a regression
the PR introduces in code or instruction Markdown, or a finding there
whose fix an issue's purpose needs, either of which sends the PR back
to the code loop. Its report grades
each documentation criterion met or not met, and a criterion it grades
not met is fixed in the next round even when the review approved.

The code loop hands `docs-writer` the documentation edits it deferred,
a regression the PR introduces in documentation among them. Its first
report grades each one fixed or unfixed. One it grades unfixed, or one
the loop's first style check or review reports again, becomes a finding
of the loop: it is ruled and counted as any finding is, per "How a
finding gets its ruling", and one ruled a fix makes a fix round even
when the review approved.

The loop has a round cap of its own, `docs-review-max-rounds`, which
no code round counts against.

### From approval to merge

A PR's documentation loop ending, on your confirmation or on a clean
end under `docs-loop-end: auto-when-clean`, is what lets it be marked
ready. One PR at a time then goes through these stages:

1. `pr-merge-readiness` runs the merge-readiness gate, on a draft and
   on a PR marked ready alike. A branch that is behind its base or
   conflicts with it goes to `issue-fixer` to rebase, and the gate runs
   again. A conflict the fixer cannot settle comes back as a question.
   A remedy that changed documentation gets a documentation loop over
   it before the gate runs again. A regression the fixer reports takes
   the PR out of this stage instead, to the loop that fixes it. When
   the brief it sends the fixer cannot be signed, it posts nothing and
   returns the failed step, which is no question about the PR's state:
   the failure is put to you, and a retry runs the stage again.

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
   polls brings a question: whether to keep waiting.

   A poll that fails on a transient error is tried again after
   `merge-poll-error-retry-seconds`, without counting as an unchanged
   poll: a connection error, a timeout, a rate limit, or an HTTP 429
   or 5xx response. A poll that completes restarts the count of
   failures. One failure more than `merge-poll-error-max-retries` in a
   row ends the watch with that error. Any other failed poll ends it
   at once: a dropped connection says nothing about the PR, while an
   error such as a refused login would fail the same way on every
   retry.

A regression the PR introduces, found at any of these stages, sends
the PR back to the loop that fixes it, per "A regression the PR
introduces" below. So does a finding whose fix an issue's purpose
needs, per "How a finding gets its ruling".

**Going back to draft.** Once `pr-finalizer` has started on a PR, a
return to the merge-readiness stage or to a review loop first converts
the PR to a draft and sets its issues back to In Progress, before
anything that can move its head runs. That covers a PR the monitor
sends back, a regression the PR introduces, a finding whose fix an
issue's purpose needs, a review loop reopened on your order or for a
failing check or a requested change, and the `pr-finalizer` and
ready-for-review stages run again after one of them failed partway. A
ready PR can be merged, by you or by the repository's
auto-merge, before the gate and the independent pass have seen its new
head, and In Review says the stages before it have run on that head,
so neither holds while the branch is being changed. The ready-for-review
stage sets both again once the stages before it have run.

When the PR cannot be converted to a draft, nothing that moves its head
runs and no issue's status changes. A PR that turns out to have merged
or closed meanwhile is handled as the monitor handles one. Any other PR
ends its stages there, and the summary lists it as needing your
attention, with the error.

**Failing checks and requested changes.** A required check that ran and
did not pass, and a review that requests changes, are fixed without
asking you wherever the issue or the repository settles the fix. The
review counts when it is the latest approving or change-requesting
review of a reviewer with write access; the run's own reviews do not.
The run reads the check's log and the review's comments, and then:

- A failure the log shows the branch did not cause, such as a lost
  runner, is re-run once, and the merge-readiness stage runs again.
- Any other fix goes to the loop for the class of file it changes, as
  a regression's does: the code loop for code and instruction Markdown,
  the documentation loop for documentation. That loop's rounds run,
  then the stages after it.
- Once every request of a review has been fixed or ruled on, the run
  posts a PR comment marking the review handled, and the review stops
  counting. GitHub goes on showing the review as requesting changes
  until its reviewer reviews again.

**What reaches you.** From the merge-readiness stage on, a PR comes to
you when something needs your decision, a fix failed, or the run hit an
error it cannot recover from:

- a conflict the fixer cannot settle;
- a failing check or a requested change whose fix neither the issue nor
  the repository settles, in the log's or the reviewer's words;
- a failure the branch did not cause that fails again after its re-run;
- a check that fails again after a fix round that addressed it;
- a regression fix that conflicts with a sentence of the issue, or a
  fix a purpose needs that conflicts with one of the issue or the
  repository;
- a fix that `unfixed-finding-max-rounds` consecutive fix rounds left
  unfixed;
- the end of a loop run from these stages, as any loop's end reaches
  you: at its round cap, or a clean end its loop-end key holds for you;
- a merge-readiness gate or a read of the PR's blockers that fails or
  cannot be read, a branch held by another worktree that the
  merge-readiness stage could not free, and a fixer brief that could
  not be signed, each as a failure to retry;
- an earlier ruling on a conflict that lapsed because the gate's next
  report or the fixer's rebase no longer called for it, named beside
  the question or the state that followed;
- any other stop by an agent that neither the issue nor the repository
  settles, with the agent's report whole;
- a watched PR that sits unchanged for `merge-max-unchanged-polls`
  polls, as the question whether to keep waiting.

The rest reach you in the summary, as needing your attention:

- a branch held by another worktree that the run could not free for an
  agent it spawned itself, with the agent's report, after which nothing
  more runs for the PR;
- a step of the independent pass that failed, with its error, after
  which the PR goes on to `pr-finalizer`;
- a correction to the PR body's closing lines that `pr-finalizer` did
  not apply, quoted;
- a PR closed without merging, or one you chose to stop waiting on,
  with the state the last poll found;
- a PR whose watch ended on an error, with the error and the state the
  last poll found, if any poll ran;
- a PR that could not be converted back to a draft, with the error;
- a PR whose issue you sent back to grooming, with the purpose that
  was at stake and the result of each step.

A check still running, a check that never ran, a `BLOCKED` state with
no visible cause, a merge state GitHub has not computed and a state the
gate does not name are not questions: each is waited on or reported as
the state the stage ended on. If you choose to leave a failing required
check as it is, the PR's stages end and the summary lists it as needing
your attention, since GitHub does not merge the PR while that check
fails.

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
reported, unless that was a regression the PR introduces or a finding
whose fix an issue's purpose needs, either of which ends the pass with
the later reviewers unrun. A reviewer is named by its
position in the list and its entry, such as `1:code-review:high`, so
one entry can appear twice.
Each posts one comment review on the PR, opening with its verdict:

- `PASS` when its skill reports no finding.
- `FAIL` when the skill reports any finding, when the skill fails, or
  when its report cannot be read as findings or their absence. The
  review says which.

The pass is `PASS` only when every reviewer reported `PASS`. A reviewer
that left no result shows as `MISSING` and makes the pass `FAIL`.

The pass's verdict decides nothing. On a `PASS` or a `FAIL` alike, no
fixer runs, no question is asked, and the PR goes on to be marked
ready: the findings are on the posted reviews, and what to do about
them before you merge is yours. A pass's review never requests changes
or approves. The exceptions are a regression the PR introduces and a
finding whose fix an issue's purpose needs: a reviewer that reports
either sends the PR back to the loop that fixes it, per "A regression
the PR introduces" below and "How a finding gets its ruling".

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

### A regression the PR introduces

A regression is behavior that works on the default branch and that the
PR's head breaks. One the PR's own diff introduces is fixed in that PR,
whatever the issue's acceptance criteria cover and whatever the issue
says about the file or component that broke. An issue describes the
change that was wanted, and no sentence of it is read as leave to ship
something the change broke. So the run:

- never rules one a finding outside the issue, so
  `outside-criteria-finding` does not apply to it;
- never settles one with no fix by quoting the issue;
- never carries one as a note, a follow-up issue or something for you
  to pick up after the PR is ready;
- fixes it without asking you, an agent's escalation about it included.

It reaches you in two cases. When the fix conflicts with a sentence of
the issue, that is put to you before the next fix round, and each
option carries the edit to the issue that it needs. When
`unfixed-finding-max-rounds` consecutive fix rounds leave it unfixed,
it is put to you per "How a finding gets its ruling", and no option
leaves it unfixed except sending the issue back to grooming.

The class of the file the regression is in names the loop that fixes
it: the code loop for code and instruction Markdown, the documentation
loop for documentation. A fix round that leaves it unfixed is followed
by another, whether the fixer reports it unfixed or the next check or
review reports it again. While one is unfixed, no loop or stage it is
open in ends or moves on except on your pick in that question, and the
PR is not marked ready.

A regression can be found outside its loop:

- **In the code loop, one in documentation** joins the edits handed to
  `docs-writer` when the documentation loop starts, and the code loop
  runs on.
- **Anywhere else**, the PR goes back to the regression's loop without
  a question. That covers a documentation round that finds one in code,
  the merge-readiness stage, the independent pass, the close-out, and a
  ready PR being watched. Nothing more runs for the stage it was found
  in, a `pr-monitor` watching the PR is stopped, and a PR that had
  reached `pr-finalizer` goes back to draft and its issues back to In
  Progress, per "From approval to merge". The loop runs until a round closes
  the regression, and the stages after that loop then run again: after
  the code loop, the documentation loop and everything from merge
  readiness on.

A regression is open whatever the review's verdict. A review round
that holds one as a follow-up suggestion, not a finding, recommends
the fix in this PR and never a new issue, and its report lists it
apart, so an approving review does not hide it. `issue-fixer`'s report
lists each one it found and did not fix, and each one it was given and
left unfixed.

### Cleanup and the summary

After the last PR's stages, `/sdlc:orchestrate-cleanup <PR>` runs for
each PR the run saw merge, asking nothing. It removes the worktrees of
the agents that worked on the PR, the PR's local branch once every
issue the branch names is closed, and the `.claude/tmp/` scratch of the
issues the PR closes, then brings the default branch up to date. A PR
the run did not see merge keeps all of them.

The run closes with a summary: the PRs that merged, those marked ready
and left unwatched under `merge-wait: skip`, those your pick at a loop
end left as drafts, anything that needs your attention, and the
batches still waiting on an earlier one. For each PR that reached
ready, its `In-loop Rebases` column counts the code loop's rebase
rounds, apart from `Readiness Remedies`, which counts only the
remedies the merge-readiness gate drove, and its `Independent Pass`
column gives the PR's last pass: its verdict, then each reviewer with
its own, or `off` when `independent-review` is `off`.

`/sdlc:orchestrate-cleanup --all` is for clearing up after many runs.
It lists every worktree under `.claude/worktrees/`, every agent
worktree's local branch, every issue branch whose issues are all
closed, all `.claude/tmp/` scratch and every other session's
scratchpad, asks for one go-ahead, and removes them. It deletes no
other local branch.

Neither form takes what a running agent may still use, because other
runs can be in flight in the same repository while a cleanup runs:

- A locked worktree is kept, and so is any branch a remaining worktree
  has checked out. Agents run in locked worktrees, so a lock is how
  cleanup tells that one may still be at work.
- A branch that names an open issue is kept, as is one naming an issue
  whose state cannot be read.
- While a locked worktree remains, `--all` removes no scratchpad and
  nothing under `.claude/tmp/`. The per-PR form holds back the PR's
  `.claude/tmp/` scratch only while one of the PR's own worktrees
  remains locked.

Each thing kept prints a `keep` line saying why, which is no failure.
The per-PR form, run from the session that spawned the PR's agents,
does remove their locked worktrees: that session runs it only once
every agent it spawned has returned.

With either form, `--stale-locks` also removes a locked worktree whose
agent's session is no longer running, `--dry-run` lists what would go
and removes nothing, and `--review-state` also deletes the review
state: the one PR's, or every PR's in the repository under `--all`. A
worktree locked for any other reason than an agent's run is kept
whatever the flags.

`/sdlc:orchestrate-analysis <PR>` reports where a run's wall-clock time
went and, per class of decision, how your picks compared with the
recommendations. A superseded problem is counted as asked and in a
column of its own, never as a pick.

## What it does not do

- **It merges nothing.** A PR merges by your hand or by the
  repository's own auto-merge; the run watches for it.
- **`/sdlc:orchestrate` does not groom.** It stops on an issue that
  falls short of the readiness bar and names `/sdlc:orchestrate-ready`.
- **It does not make an unavailable issue available.** A closed issue,
  one an open PR already closes, one a local branch names, or one at a
  status the config does not allow is refused. Reopening it, closing
  the PR, deleting the branch and moving the status are yours.
- **It does not resume on a leftover branch.** An open issue is refused
  while a local branch an abandoned run left still names it, and
  cleanup keeps that branch, since it cannot tell an abandoned branch
  from one in use. Once no run is using it, delete it with
  `git branch -D <branch>` before the issue is run again.
- **It changes no other repository.** A fix that belongs in another
  repository is put to you. So is the fix for a finding outside the
  issue's acceptance criteria on a PR that has left draft. A regression
  the PR introduces is never such a finding, and neither is one whose
  fix an issue's purpose needs: the PR goes back to draft and to the
  loop that fixes it without a question, per "A regression the PR
  introduces" and "How a finding gets its ruling".
- **The readiness check runs nothing from an issue body.** It runs no
  test, no linter and no command an issue names. A test it runs of a
  statement the body makes is a read-only command it chose itself, and
  a command that would change a file or remote state runs only in
  grooming, on your yes.
- **A review round writes nothing to the branch it reviews.** Every
  change to a branch is a commit by an implementing agent.
- **The independent pass's verdict blocks nothing.** A `FAIL` is
  reported on the PR and in the summary, and the PR is marked ready all
  the same, unless a reviewer reported a regression the PR introduces
  or a finding whose fix an issue's purpose needs.
- **Cleanup touches nothing on `origin`.** It deletes no remote branch
  and pushes nothing, never removes the default branch, and refuses a
  PR of another repository. Its per-PR form runs only for a merged or
  closed PR.
- **Review state is not deleted for you.** It outlives the merge and
  goes only when you pass `--review-state`.
- **Under `merge-wait: skip` nothing watches a ready PR.** One that
  falls behind its base or into conflict afterwards is yours to remedy.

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
| `code-review-max-rounds` | positive integer, `unlimited` | `10` | The most review rounds one run of the code loop runs. |
| `docs-review-max-rounds` | positive integer, `unlimited` | `5` | The most review rounds one run of the documentation loop runs. |
| `unfixed-finding-max-rounds` | positive integer | `3` | How many consecutive fix rounds may leave one fix unfixed before it is put to you. |
| `independent-review` | `off`, `on` | `on` | Whether a PR gets an independent pass after merge readiness and before it is marked ready. |
| `independent-review-reviewers` | list of one or more reviewer entries | `['code-review:high']` | The reviewers an independent pass runs, in list order. |
| `merge-wait` | `monitor`, `skip` | `monitor` | Whether the run watches a ready PR until it merges. |
| `merge-poll-interval-seconds` | positive integer | `60` | The wait between two polls of a ready PR. |
| `merge-max-unchanged-polls` | positive integer | `720` | How many consecutive polls with no change pass before the run asks whether to keep waiting. |
| `merge-poll-error-retry-seconds` | positive integer | `30` | The wait before a poll that failed on a transient error is tried again. |
| `merge-poll-error-max-retries` | positive integer | `15` | How many consecutive polls failing on a transient error are retried before the next one ends the watch. |
| `ready-rewrite-approval` | `ask`, `confirm`, `auto` | `confirm` | How grooming settles the acceptance criteria, the assessor's recommendations on them and the files-affected list before it rewrites the issue's body. `ask` has you rule on each criterion. `confirm` applies every recommendation and asks one question over the whole draft body. `auto` applies every recommendation and asks nothing. |
| `orchestrate-statuses` | list of status names | `[Todo, Ready]` | The statuses an issue may be at for `/sdlc:orchestrate` to run on it. |
| `orchestrate-ready-statuses` | list of status names | `[Backlog, Todo, Ready]` | The statuses an issue may be at for `/sdlc:orchestrate-ready` to run on it. |
| `follow-up-issue-type` | `repo-default`, `ask`, a type name | `repo-default` | The type a follow-up issue you order is filed with. |
| `follow-up-issue-priority` | `repo-default`, `ask`, an option name | `repo-default` | Its priority. |
| `follow-up-issue-status` | `repo-default`, `ask`, an option name | `repo-default` | Its status. |
| `follow-up-issue-assignee` | `repo-default`, `ask`, `@me`, `none`, a login | `repo-default` | Its assignee. `none` files it unassigned. |
| `decision-detail` | `plain`, `detailed` | `plain` | How a decision question is written and shown. `plain` is in plain words, with the evidence shown only when you reply `details`. `detailed` shows the evidence under each option. |
| `decision-format` | `markdown`, `text` | `markdown` | The layout a decision question is printed in, under either `decision-detail` value. `markdown` uses headings, bold labels and nested bullets, to be rendered. `text` is indented, labelled lines, for where Markdown is not rendered. |
| `outside-criteria-finding` | `ask`, `fix-in-pr` | `fix-in-pr` | The standing ruling on a finding whose fix lies outside the issue's acceptance criteria. |
| `recurring-finding-class` | `ask`, `fix-class` | `fix-class` | The standing ruling on a class of finding filed on two consecutive rounds. |
| `reload-after-compact-token-budget` | integer, at least `64000` | `100000` | How much text the `reload-after-compact` hook appends after a compaction. |

- A round cap counts the rounds of one run of its loop. A run starts
  when the loop starts or is reopened, so a loop a PR is sent back to
  counts its rounds from one, whatever rounds the PR had before.
- `auto-when-clean` skips the wait only for a clean end: a last round
  that approved with no open finding of any severity. A loop at its
  round cap, and one your ruling ended, still asks. Under `unlimited` a
  loop has no cap and runs until a round approves with no findings. A
  finding its rounds leave unfixed still reaches you, per "How a
  finding gets its ruling".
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
| `/sdlc:orchestrate-ready <issue>` | Groom one issue until the readiness check passes, then stamp the verdict on the issue and set its status. Interactive. |
| `/sdlc:orchestrate <issue>…` | Plan, implement, review and bring to merge one or more issues, refusing any that fails the readiness check. |
| `/sdlc:git-review-pr <PR> [--generator-effort <low\|medium\|high\|xhigh>] [--full] [--mode <mode>]` | Review one PR outside an orchestrate run. `--mode` is `code-and-instruction-markdown`, the default, or `documentation`. |
| `/sdlc:git-review-pr <PR> --skill <name> [--level <low\|medium\|high\|xhigh\|max>]` | Run one review skill over one PR as a one-reviewer independent pass, outside an orchestrate run. `--level` is required with `--skill code-review` and refused with any other skill. |
| `/sdlc:orchestrate-cleanup <PR> [--stale-locks] [--review-state] [--dry-run]` | Remove what one merged or closed PR left behind, keeping what a running agent may still use, then bring the default branch up to date. |
| `/sdlc:orchestrate-cleanup --all [--stale-locks] [--review-state] [--dry-run]` | Remove what every run left in the repository, keeping what a running agent may still use, after one go-ahead. |
| `/sdlc:orchestrate-analysis <PR>` | Report where one run's wall-clock time went, and how your picks compare with the recommendations per class of decision. |
| `/sdlc:orchestrate-slug <issue>…` | Print a name for the Claude Code session that works on the issues: a complete plain-English phrase from their titles, in sentence case, then each issue as `#N` in the order given, the whole line at most 80 characters. Writes nothing. |
| `/sdlc:sdlc-config-global` | Create or update the global user config. Interactive. |
| `/sdlc:sdlc-config-repo` | Create or update the shared repo config. Interactive. |
| `/sdlc:sdlc-config-user` | Create or update your repo user config, and keep it gitignored. Interactive. |

A verb that takes an `<issue>` or a `<PR>` takes it as `N` or `#N`.
Each acts only on the repository Claude Code runs in, and refuses every
longer form, `repo#N`, `owner/repo#N`, `host/owner/repo#N` and a URL
alike, saying that it takes the item only as `N` or `#N`. Issue and PR
numbers share one sequence in a repository, so `#N` names one item.

The skills the plugin's own agents and skills load, which are absent
from the `/` menu:

| Skill | Purpose |
| --- | --- |
| `sdlc:orchestrate-readiness` | The bar an issue meets before the orchestrator runs on it, its stated purpose first, the grammar of an issue body, and the check that refuses an unavailable issue or traces the body against the code, skipping or narrowing that grading when the issue's readiness stamp allows, and returns what the body is missing and the outside facts it could not test. |
| `sdlc:theorem-agents-interface` | What the parameters of a theorem agent's brief mean, and the classes a finding's consequence falls into. |
| `sdlc:agent-result-persist-interface` | What `sdlc-agent-result-persist` does: its modes, flags, paths and record grammar. |
| `sdlc:final-review-persist-interface` | What `sdlc-final-review-persist` does: its modes, flags, path, output grammar, the pass verdict and its exit statuses. |
| `sdlc:pr-read-cli-interface` | What the PR-read executables take, print and exit with, and the ending a fixer brief's finding line carries: fix or no fix, which ruling gave it, and what that ruling rested on. |
| `sdlc:reference-resolution` | The rule for an issue or PR reference a skill or agent receives: resolve it once with `github-ref item`, then name the item by its canonical reference, `host/owner/repo#N`, or by its number alone. |

## Agents

| Agent | Purpose |
| --- | --- |
| `issue-developer` | Implements one batch of issues on one branch and opens its draft PR. |
| `issue-fixer` | Applies a round's findings to an open PR's branch, or rebases it onto its base, with the conflicts resolved or escalated: in a rebase round of the code loop, or as a merge-readiness remedy. |
| `code-documenter` | Corrects the comments in the files a round changed, before its review. |
| `style-checker` | Reports a round's style-guide violations: in code and instruction Markdown in the code loop, in documentation in the documentation loop. |
| `docs-writer` | Writes a PR's documentation in the documentation loop, grading each deferred edit it was handed fixed or unfixed and each documentation criterion met or not met, and fixes what that loop's rounds find in it; for a batch with no code to implement, also creates the branch and opens the PR. |
| `pr-merge-readiness` | Drives one PR, draft or not, through the merge-readiness gate: sends a branch that is behind or in conflict to `issue-fixer`, returns a failing required check or a requested change as `review loop needed`, re-runs a required check that did not run, and waits a bounded time on unfinished checks. Returns the state it ended on, a draft as `DRAFT`; a remedy that changed documentation as `documentation loop needed`; a conflict the fixer escalated, a regression the fixer names, a branch it could not free or a gate it could not read as a question; and a fixer brief it could not sign as a failed step. |
| `skill-pr-reviewer` | Reviews one PR as one reviewer of an independent pass: invokes the one review skill its brief names, posts one comment review carrying the skill's findings and a `PASS` or `FAIL` verdict, and stores the result. Leaves nothing on the branch. |
| `pr-finalizer` | Posts the run's review detail on a finished PR and writes the run's final section into its body. |
| `pr-monitor` | Watches one ready PR until it merges, closes unmerged, falls behind or into conflict, has a required check failing (`CHECKS FAILING`) or a review requesting changes (`CHANGES REQUESTED`), or sits unchanged long enough to ask whether to keep waiting. The one change it makes is the re-run of a required check that did not run. |
| `theorem-based-pr-reviewer` | Reviews one PR, spawning the generator, the assessor, the disprovers and the verifiers; before a batch's PR exists, seeds its theorem list from the issues. |
| `theorem-generator` | Searches one PR, or before one exists the issues a batch will close, for claims worth trying to disprove, among them one per issue that the change gives the owner the issue's purpose. |
| `theorem-assessor` | Assesses one generated theorem list against the issues, recommending an action per theorem and a theorem for each criterion none tests; in grooming, assesses an issue's acceptance criteria against its design, recommending an action per criterion and a criterion for each design commitment none covers. |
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
  repository. Under a Jira tracker `sdlc-readiness-stamp` answers
  before it reads the issue argument, and checks neither its form nor
  its repository.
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
| `sdlc-decision` | Checks and stores a decision record and prints its question, stores your answer, prints a record or its question again, and reports whether a design question still waits on you. `ask` requires `--detail <plain\|detailed>`, the view it prints the question in, and `--format <markdown\|text>`, the layout; without either, or with any other value, it exits 2 and stores nothing. Under either view it refuses a record with an option lacking evidence. It refuses, with exit 3, a problem of any class in which an option has no `purpose` slot or one that is not `holds`, `unmet` or `not-applicable`, and a recommendation naming an `unmet` option while another option of the problem is `holds`; the question shows each option's value beside its id, as `(purpose: <value>)`. Under `plain` it also refuses, with exit 3 and a message naming the slot and the form, a record whose problem, option text, cost or reason holds any of these, whatever quote marks surround it: a backticked literal; a `<path>:<line>`; a Markdown heading marker, two to six `#` and a space; or a placeholder, lowercase letters, digits, hyphens or underscores between `<` and `>`, such as `<url>`. A single `#` before a number, as in an issue reference, is no heading marker, and a placeholder holding an uppercase letter or a space, such as `<N>`, is not refused. The check keys on forms that are code wherever they appear, never on punctuation: whether a quote is worth showing is the writer's to judge. `question --detail <plain\|detailed> --format <markdown\|text>` prints any record in the view and layout named, whatever `ask` was given, and with neither flag prints the question as `ask` printed it. `question` takes the two flags together: either one without the other is a usage error, as is `--format` on `answer`, `print` or `pending`. The view and the layout change nothing else about a record: its option ids, its log, the files it stores, and what `answer`, `print` and `pending` do with it are the same under either. `ask --supersedes <n>` stores a record that stands in for record `<n>` and closes each problem still open on it as superseded, or does neither; it refuses when record `<n>` does not exist or has no open problem. A superseded problem is closed: `pending` does not report it, `answer` refuses it, and `print` shows it as `superseded by <m>`, `<m>` the record that replaced it. |
| `sdlc-readiness-check` | Refuses an issue that is closed, closed by an open PR, named by a local branch or at a status not allowed; otherwise parses the body with `cmark-gfm`, prints a gap line for a body with no `## Purpose` section or one that carries no text, grades the mechanical acceptance bullets of its body against the tree and prints one line per gap, a line break inside a quoted bullet or heading written as `\n`. It recognizes each heading of the body grammar by its exact text, and reports a section under any other heading only when every list item in it lists a path. It carries no Markdown parser of its own, and exits 1 before grading, naming `cmark-gfm`, when that is not on `PATH`. |
| `sdlc-readiness-stamp` | `check` reads an issue's readiness stamp and prints whether a re-check can be skipped, narrowed to a diff, or has to run in full; `write` records a `ready` verdict as the stamp, refusing unless the working tree is clean and at the tip of the default branch; `write --fast-forward` brings the checkout to the tip of the default branch before stamping, and refuses when a file the stamp lists changed on the way there. |
| `sdlc-orchestrate-cleanup` | Removes worktrees, local branches and scratch for one merged or closed PR, or for the whole repository, keeping what a running agent may still use, then brings the default branch up to date. |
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
| `reload-after-compact` | After a compaction, in an orchestrate run or outside one, appends one message holding the full text of the skills the conversation invoked and of the rule files it read, within `reload-after-compact-token-budget`, replacing any earlier such message. The message shows as one summary line. |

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

On GitHub: each draft PR, the close of one whose issue you sent back to
grooming and the deletion of its branch, its reviews, the fixer-brief, adjustments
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
| `<repo-dir>/pr<pr>/decisions/<n>/` | One decision put to you about the PR: the record, the question as printed, a log of what was asked, picked and superseded, and your replies verbatim. |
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
| `reload-after-compact` | A skill invoked without a plugin prefix, under `skills/`, after the project's own `.claude/skills/`; the installed plugins, through `plugins/installed_plugins.json` and `plugins/cache/`. It reloads no file under `rules/`, since Claude Code restores those itself. |
| `sdlc-agent-result-persist` | The transcript of each review agent, under `projects/`, whose path it records in the round's log. |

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
| `github-prs` | Every PR read and write. Version 0.14.0 or later, the first with `pr-abandon`, which closes the PR of an issue sent back to grooming. |
| `cc-tools` | `claude-home`, which prints Claude Code's config directory. Version 0.12.0 or later, the first with `claude-home`. |
| `github-tools` | `github-ref`, which parses every issue and PR reference a skill, agent or executable is given, and resolves the checkout's `origin` remote to the repository a run works in, and `github-whoami`, which prints the user's name that every PR post is signed with. |

`yq`, the mikefarah build at v4 or later, comes with no plugin and is
installed on the machine. Without it `sdlc-decision` exits with an
error in place of asking a question.

`cmark-gfm`, GitHub's Markdown parser, comes with no plugin either.
Without it `sdlc-readiness-check` exits with an error before it grades
an issue, so neither grooming nor a run gets past its readiness check.
