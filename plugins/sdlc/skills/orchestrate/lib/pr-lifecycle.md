# PR Lifecycle

What the orchestrator does to a PR from the moment its developer
reports it open to the moment it is flipped ready: the link to its
issues, the round-0 write that follows it, the body freeze that holds
through both loops, the documentation loop's briefs and round
mechanics, the spawn that runs once that loop ends, the attention gate,
the close-out, the return to draft that undoes it, and the briefs for
the two agents that carry the loops on either side of the close-out.

## Link the PR to its issues, once the developer reports back

The developer is `docs-writer` for a batch with no code to implement,
which skips the round-0 write below. First resolve the PR the developer
reported, by `<n>`, the number its URL ends in, per the
`sdlc:reference-resolution` skill:

```bash
github-ref item --type pr '#<n>'
```

Resolve it from the number, never from the URL: the URL form keeps the
letter case the developer's report spelled, and the bare-number form
takes the repo's case from GitHub, as every later round's resolve does,
so round 0's state lands where later rounds read it.

`<PR_REF>` from here on is its canonical reference, and `<n>` its
number field, which every brief you write names the PR by as `#<n>`.

A report carrying a `Re-sign failed:` line names a PR that is open
with the body `/github-prs:pr-create` posted, its signature above the
closing lines. Re-sign nothing: carry the line, verbatim, into the
scope notes you hand `pr-finalizer`, and carry on with that PR —
`pr-finalizer`'s rewrite of the body at the close-out puts the
signature last.

Then, before spawning the follow-up agents, call
`/github-prs:pr-link-issue <PR_REF> <N…>`, passing the `<N>` of each
issue in the set
the PR **actually closes** — for a batch that dropped a member, a
subset of the branch's set. It is an idempotent safety-net that
normally no-ops, and running it unconditionally guarantees every
member carries its own closing keyword. The skill reconciles your
claim against the branch name itself; your job is not to ask it to
re-add a deliberately deferred member.

`<PR_REF>` and the branch name the developer reported are
load-bearing — every follow-up agent and the review pipeline are
addressed with them. This call is where a wrong PR surfaces
cheaply; read what it reports back rather than assuming the no-op.

## Write the ruled seed as round 0 of the PR's state

Once the PR is linked, and before `code-documenter` and the first
reviewer spawn, write the ruled seed as round 0 — the PR now exists to
key the path on. Write the file with the Write tool to

```text
<session-scratchpad>/pr<N>-round0-records.md
```

where `<N>` is the PR's number field, `<n>` above, and
`<session-scratchpad>` is the scratchpad directory the harness names in
your environment, then hand it to the script with `--from`:

```bash
sdlc-agent-result-persist --mode records \
  --pr <PR_REF> --round 0 \
  --from <session-scratchpad>/pr<N>-round0-records.md
```

The records never travel on the command line, in a heredoc or
otherwise; the `sdlc:agent-result-persist-interface` skill → "The
payload: `--from <path>`, or stdin" says why.

The file holds every candidate the generator emitted, in id order, in
the record shape `sdlc:theorem-based-pr-reviewer` owns, with the
seed's rulings transcribed onto it:

- an **accepted** or **re-moded** theorem is a live record carrying
  **no `state` field** — it has never been attacked — with its
  `settle-mode` as ruled;
- a **rejected** theorem is `state: retired`,
  `state-detail: human-refuted`, `settled-at` the PR head, so no
  later default round revives it;
- a **merge** retires each merged theorem the same way and mints one
  new record continuing the id sequence — the human's claim, quoted;
  `settle-mode: semantic` unless the human said otherwise; `issues`
  and `pointers` the union of the merged theorems';
- a **rewrite** keeps the original record's id and carries the human's
  claim, with no `state` field; its `issues`, `pointers` and
  `settle-mode` stay as emitted unless the human changed them;
- a **split** keeps the original record's id carrying the first part,
  and mints one new record per further part, continuing the id
  sequence; every part has no `state` field and inherits the original's
  `issues`, `pointers` and `settle-mode` unless the human said
  otherwise;
- an **add** mints one new record continuing the id sequence, with no
  `state` field — the human's claim; `issues` the issues the uncovered
  criterion or behavior comes from; the proposed pointers;
  `settle-mode: semantic` unless the human said otherwise.

Ids are never reused. A merged, rewritten, split or added claim is the
human's words once adopted, the assessor's proposal included, so no
round-0 record carries a `minted-by` line — except under `seed-review:
accept-recommended`, below.

Under `seed-review: accept-recommended` the recommendations are the
rulings: the human adopted every one in advance by choosing that value,
so transcribe each onto the records and assign every id yourself. Ids
the assessment mints follow the generator's list, in the order of the
assessment's blocks with the `ADDS` blocks last.

- an **accept** is the candidate as emitted;
- a **reject** is `state: retired`, `state-detail: assessor-rejected`,
  `settled-at` the PR head, as a human seed reject's is but for the
  detail;
- a **change settle mode** carries the new `settle-mode`;
- a **rewrite** keeps the original record's id and takes the proposed
  claim;
- a **split** keeps the original record's id for the first part, and
  each further part mints the next id, inheriting the original's
  `issues`, `pointers` and `settle-mode`;
- a **merge** retires each merged original as a reject is, and the
  merged claim mints the next id, with `settle-mode: semantic` and
  `issues` and `pointers` the union of the originals';
- an **add** mints the next id from its `ADDS` block.

Every record a merge, split, rewrite or add produces carries
`minted-by: assessor`, every part of a split included, so no reader
takes the assessor's claim for the generator's or the human's. Then
mark round 0 as auto-applied:

```bash
sdlc-agent-result-persist --mode seed-review \
  --pr <PR_REF> --round 0 --value accept-recommended
```

Under `ask` and `accept-as-emitted` make no `seed-review` call: round
0's log then holds only the `spawn` record below.

Then record the seed generator's tier in round 0's log — the tier the
seed reviewer reported as the one that ran, held in your scratchpad.
This is the round
log's record of the spawn, apart from the agents-log `agent` record of
its agent id the link step wrote:

```bash
sdlc-agent-result-persist --mode spawn \
  --pr <PR_REF> --round 0 --theorem list --stage generate \
  --agent theorem-generator --model default --effort <tier>
```

Round 0 holds that file, that log line and, under
`accept-recommended`, the `seed-review` line, and nothing else — no
anchor, no result files, no review. The reviewer's round 1 reads the
file as its carried records and takes the delta path over the whole
branch.

## The PR body is frozen for the loop

The freeze closes as soon as the PR is linked to its issues.
`issue-developer` writes the body when the PR opens, and your
`/github-prs:pr-link-issue` call appends whatever closing lines it is
missing immediately after — both of those land before the first review
round exists to be confused by them. The one other
`/github-prs:pr-link-issue` call is the one a pick to take a dropped
batch member back makes, per `skills/orchestrate/SKILL.md` → "A dropped
batch member"; the PR's review waits for that pick, so it too lands
before the first review round. From there until the
documentation loop ends, **nothing edits the PR body**. Not you, and
not any other teammate. `pr-finalizer` writes one final section and
makes the last review round's closing-line corrections after both loops
are over, in the close-out below, and that is the whole exception.

The freeze is what makes the review's inputs testable. The body is the
one input that can change with no commit, no comment and no timestamp,
so a body edit contributes nothing to any round's delta: every later
round is empty-delta, carries its verdicts forward, and re-reports the
finding the edit fixed until the loop's round cap —
`code-review-max-rounds` or `docs-review-max-rounds` — runs out. So everything in
flight travels as a **PR comment** — the human's review adjustments
you relay and the fixer brief you write — which is append-only and
carries a timestamp the next round can cut against.

A PR-body claim the run made stale is not lost by this. Collect every
one the teammate reports name — a finding whose remedy is a body
change, a body change a fixer reports it did not make, a claim
`docs-writer` says a change falsified — say so in the round's report,
and carry each into the scope notes you hand `pr-finalizer`. That
collection is one source of its corrections, not the only one:
`pr-finalizer` also checks the body against the branch itself. The fix
lands once, at the end.

A decision a standing ruling resolved never reached the human as a
question. Name each resolved in a round in that round's report, and
carry every one into the scope notes you hand `pr-finalizer` — an
`attention-item` record `proceed` resolved at the attention gate, which
no round resolves, included — so the final section records it: the
key, its value, and the finding, observation or held row it ruled on.

Closing-line corrections need no collecting. Each round's reviewer
report carries a Closing-line corrections section, and the body does
not change during the loop, so the PR's last review round's section is
the whole current set: say in each round's report what its section
carries, and hand the last round's section on, verbatim, as the
`pr-finalizer` brief's `Closing-line corrections:` line.

## The documentation loop

The rounds of the loop `skills/orchestrate/SKILL.md` → "The
documentation loop" runs. Each opens with a `docs-writer` commit, then
`style-checker` and `theorem-based-pr-reviewer` under
`--mode documentation`, sequentially. The reviewer's spawn is the code
loop's with that mode; `style-checker`'s is:

```text
PR #<n> has new commits on it.
Branch: <branch-name>
--mode documentation

Check the documentation against the rules under
`## For Authors and Checkers` per your agent definition. Report back
your findings, or that there are none.
```

**The first round's commit comes from the writing brief.** Give
`docs-writer` the PR reference, the issue set the PR closes, the
branch name, the deferred edits — every entry on the
`Deferred to docs-writer:` line of the developer's report and of every
fixer round's report on this PR, rebase rounds included, verbatim, and
one entry per path on a rebase round's `Documentation conflicts:` line,
or on a `documentation loop needed` return, or a `pr-merge-readiness`
question whose fixer report beneath it has a `Regressions:` line other
than `none`, the `Deferred to docs-writer:` entries that report relays
and one entry per path on its `Documentation conflicts:` line — each
conflict entry as `<path> — a rebase conflict issue-fixer resolved` —
and one entry per regression the PR's diff introduces in documentation
that the code loop or a fixer's `Regressions:` line reported, as
`<path> — a regression this PR introduces: <the working behavior it
breaks>`, which `skills/orchestrate/SKILL.md` → "Handling
review findings — the fix loop" puts here, and one entry per
documentation finding an act-now pick at the attention gate puts here,
as `<path> — <the finding> — put to the human: <question> → <answer>`,
whose answer binds `docs-writer`,
and the documentation criteria: every bullet of the
`## Documentation acceptance` section, as `sdlc:orchestrate-readiness`
defines it, of every issue the PR closes, read off `/issue-view <N>`
for each. Collect the deferred entries as each report returns, and
raise none of them to the human: each is a documentation edit the
class rules hand to `docs-writer`, not open work.

```text
PR #<n> for issues #<N1>, #<N2>, … has finished its code loop.
Branch: <branch-name>
Deferred to docs-writer:
<every collected entry, verbatim, one per line — or "none">
Documentation criteria:
<each criterion, one per line, as `<member>: "<the bullet, verbatim>"`,
with `<member>` the issue as this brief's first line names it — or
"none">

Write the PR's documentation per your agent definition. Report back
every file you changed with a one-line reason (or "none"), the commit
SHA you pushed, each documentation criterion as met or not met, and
anything the change made wrong that was not yours to fix — a PR-body
claim, quoted, with what is true now.
```

On a batch with no code to implement the first commit comes from the
new-branch brief instead, which opens the PR as well:

```text
You are writing the documentation for issues #<N1>, #<N2>, … in this
repo, as one batch: one branch, one PR closing all of them. No code
loop runs for it.

Implementation order: #<N1>, #<N2>, …
Compound slug for the branch name: <compound-slug>
Documentation criteria:
<each criterion, one per line, as `<member>: "<the bullet, verbatim>"`>

Write the documentation, create the branch and open the PR per your
agent definition. Report back the PR URL, the issue set the PR closes,
the branch name, every file you changed with a one-line reason, the
commit SHA you pushed, and each documentation criterion as met or not
met.
```

For a batch of one, the opening line names the one issue, and the
`Implementation order` and `Compound slug` lines go away.

**Every `docs-writer` report's per-file list** is added to the
summary's `Doc Changes` cell, and goes verbatim into the scope notes
you hand `pr-finalizer`.

**A round's fixer brief** is posted on the PR in the shape the code
loop's is — `skills/orchestrate/SKILL.md` → "Handling review findings —
the fix loop", marker, finding-line rulings and owner rulings included
— carrying every finding of the round: the review's, `style-checker`'s
when the style-fix loop posts one, and each criterion the round's
`docs-writer` report graded `not met`, quoted, tagged to its member and
ruled `— in scope`. A `not met` criterion is a finding even when the
review approved, so it alone makes a fixer round. A regression the PR's
diff introduces in code or instruction Markdown is never on this brief:
`skills/orchestrate/SKILL.md` → "Handling review findings — the fix
loop" returns the PR to the code loop for it. Sign the brief file as
`orchestrate` with `sdlc-posted-by` immediately before you post it, as
that section says, posting nothing when signing fails. Post the brief,
post nothing else on the PR, then spawn `docs-writer` with this address
and nothing more:

```text
PR #<n> has a fixer brief waiting on it.

Edit documentation only; the code loop has ended.

Address it per your agent definition. Report back what you fixed and
what you didn't, every file you changed with a one-line reason, and
the commit SHA you pushed.
```

Its commit opens the next round.

**The loop ends** on a round whose review is APPROVED with no finding
and whose `docs-writer` report graded no criterion `not met`, or when
the loop has run `docs-review-max-rounds` rounds with a finding of any
severity still open; under `unlimited` it ends only on the first.
While a regression the PR's diff introduces is open,
`skills/orchestrate/SKILL.md` → "Handling review findings — the fix
loop" rules the loop's end. Either way, what moves the PR on from that end,
and how a cap end reaches the human, is in
`skills/orchestrate/SKILL.md` → "Final Report".

## The brief for `pr-merge-readiness`

Once the documentation loop has ended, spawn `pr-merge-readiness`
directly. Give it the PR reference and the branch name — after a
`documentation loop needed` return, the same brief as a first spawn —
and, on a re-spawn after it returned with a question, the ruling —
yours or the human's — with the state and the cause the question
named, both copied from the `Question:` line of the report that asked
it: a ruling answers only the question it was asked, and the state and
cause together are how the re-spawn tells whether the gate is still
asking it:

```text
PR #<n> has been blessed. Branch: <branch-name>
Ruling on <STATE> (<cause>): <the orchestrator's ruling, quoting the
sentence that settles it, or the human's answer, quoted, on the
question your last spawn returned with; <STATE> and <cause> are the
state and the cause that question named — or omit the line on the
first spawn>

Drive the PR to a merge-ready state per your agent definition. Report
back the state you reached, the question you stopped on — its state
and cause, with the gate's report verbatim — that a documentation
loop is needed, with the fixer's entries that need it, that a review
loop is needed, with the blocker lines, or the step that failed, with
its message; any ruling this
brief carried that went unconsumed — by the gate's report, with what
the gate reported instead, or by the fixer's rebase on whatever state
its brief named, as the fixer reported it — quoted; every issue-fixer
round you ran; every wait you took, with the checks it named and each
re-run you requested before it; and every spawn record that failed,
with the CLI's message.
```

## The attention gate

Reached once `pr-merge-readiness` returns with a terminal state and the
independent pass, when `independent-review` is `on`, has run on the
PR's head. It puts each row held on the PR, per
`skills/orchestrate/SKILL.md` → "Holding a Needs Your Attention row
until the close-out", to the human, one row per turn.

1. **List the rows the PR holds unanswered:**

   ```bash
   sdlc-agent-result-persist --mode attention-list --pr <PR_REF>
   ```

   With none listed, go on to the close-out.

   A listed `independent-review` row not listed `acting` whose problem
   opens `Independent reviewer <position>:<entry> on <sha>` naming a
   head other than the PR's, read with
   `/github-prs:pr-view <PR_REF> --json headRefOid`, is put to no one:
   the pass on the PR's head held its own row for any reviewer still
   failing there. Mark each such row answered, per step 3, and leave it
   out of step 2; with no other row listed, go on to the close-out.

2. **Put the first listed row to the human**, per
   `skills/orchestrate/SKILL.md` → "Putting a decision to the human", as
   a record holding that row alone, of class `attention-item`, its
   problem the row's. Its options:

   - **Act now** — the remedy below;
   - **Proceed** — the close-out goes on past this row, which reaches no
     summary table;
   - **Leave the PR draft** — the PR's stages end at the gate, and the
     summary lists it under **Left Draft**.

   A record `ask` printed as resolved by `attention-item` is a proceed.

   A row whose problem opens
   `Independent reviewer <position>:<entry> on <sha>`, that line ending
   `still reports a regression`, reports a regression the PR's diff
   introduces, over which the PR is not flipped ready: its record offers
   no **Proceed**, and its `ask` call carries no
   `--ruling attention-item`.

   A row listed `acting` is put to no one: act now was already picked
   for it and its remedy has not finished, so run that remedy, per step
   3, as on a fresh pick.

3. **Act on the pick**, naming the row by the id `attention-list`
   printed for it. On proceed, mark the row answered, then run step 1
   again; on leaving the PR draft, mark it answered and spawn nothing
   more for the PR:

   ```bash
   sdlc-agent-result-persist --mode attention-answer --pr <PR_REF> --row <id>
   ```

   On act now, mark the row acting before the remedy starts, so a
   compaction before the remedy ends leaves the pick listed:

   ```bash
   sdlc-agent-result-persist --mode attention-act --pr <PR_REF> --row <id>
   ```

   Then run the remedy below, which marks the row answered once it has
   run. When it has run, the gate runs again from step 1, on the rows
   the PR still holds and any the remedy held — save when
   `skills/orchestrate/lib/independent-review.md` sends a regression a
   reviewer the remedy ran reports to the fix loop, by "Hold the rows"
   step 1 or by its paragraph on a failure: then the gate does not run
   again, and the PR goes to the loop that fixes it, as that file says,
   after the return-to-draft procedure below when the PR's close-out has
   started. A "Re-run one
   reviewer" remedy that fails otherwise has marked its row answered and
   held the failure as a row of its own, which the gate, run again, puts
   to the human.

The remedy acting now runs, for a row listed `acting` reading the pick
and the human's reply back with `sdlc-decision print --pr <PR_REF>`,
and the record's problem with
`sdlc-decision question --pr <PR_REF> --decision <n>`, `<n>` the
record `print` names:

- **For an independent reviewer with findings** — its findings go on a
  fixer brief, in the shape `skills/orchestrate/SKILL.md` → "Handling
  review findings — the fix loop" gives one, each tagged with every
  issue the PR closes and ending `— put to the human: <question> →
  <answer>`, the record's problem and the human's pick. The class of a
  finding's file names its loop, as for a regression the PR's diff
  introduces: run the return-to-draft procedure below first when the
  PR's close-out has started, then run the loop from the brief to its
  end. At that end mark the row answered, then resume the run as any
  end of that loop does — the stages from the `pr-merge-readiness`
  spawn on, the independent pass among them, fresh on a new head and
  reused on a head the loop left unmoved. When the findings span both
  classes, the code loop runs from a brief carrying its own, and each
  documentation finding goes among the documentation loop's deferred
  edits.
- **For a reviewer whose skill failed, or whose regression a fix loop
  closed on the head** — a new pass on the same head that runs that
  reviewer alone, per `skills/orchestrate/lib/independent-review.md` →
  "Re-run one reviewer", which marks the row answered.
- **For any other row** — the remedy the stage that raised it names, or,
  where it names none, what the human's reply asks for; mark the row
  answered once it has run.

## The close-out

Reached from the attention gate once the PR holds no unanswered row;
linear:

1. **Spawn `pr-finalizer` to post the run's detail and amend the PR
   body.** The PR carries none of a round's argued detail while the
   loop runs; the finalizer posts it as a chain of PR comments and
   writes one section summarising the review rounds, the changes made
   in response, and any scope notes the run settled, replacing the
   section a previous run of this close-out left, and makes the
   closing-line corrections. Give it the PR as `#<n>`, the branch name,
   the scope notes the run settled, and the last review round's
   Closing-line corrections section:

   ```text
   PR #<n> has finished its review loop. Branch: <branch-name>

   Scope notes this run settled, for the final section:
   <every scope note the run settled, of each kind the scope-notes part
   of the final section in `agents/pr-finalizer.md` lists — or
   "none">
   Closing-line corrections:
   <the last review round's Closing-line corrections section, verbatim:
   one per line, as `add <issue>` or `remove <issue>` — or "none">

   Post the detail and write the final section per your agent
   definition. Report back what you posted, what you wrote, and each
   closing-line correction as applied or not, with why.
   ```

   It reads the rounds and the independent pass out of state and the
   commits off the branch for the rest; that is its job, not yours to
   summarize into the brief.

   Each correction its report names as not applied becomes a **Needs
   Your Attention** row, quoting its line as the report gives it,
   raised before the ready flip.

2. **Set every issue the PR closes to In Review.** The authoritative
   list of those issues is what `/github-prs:pr-closing-issues <PR_REF>`
   reports now, after the finalizer's amendment — the one skill that
   reads a PR body's closing lines. Ask it rather than reusing the
   batch's planned membership, and apply no correction to its list by
   hand: neither `/pr-create` nor `/pr-link-issue` writes a closing
   line for a member the developer **dropped**, so a dropped member is
   absent from that list and stays In Progress, and a correction the
   finalizer did not apply is the human's, on its row. Flip each member
   of the list with `/issue-set-status <N> "In Review"`, gated on the
   configured status slot as every status transition is.

3. **Flip the PR draft → ready:**

   ```text
   /github-prs:pr-ready <PR_REF>
   ```

   This is the single point where the PR becomes mergeable; do **not**
   call `/pr-ready` earlier in the loop; `skills/orchestrate/SKILL.md`
   → "Handling review findings — the fix loop" rules the case of a
   regression the PR's diff introduces.

A close-out that fails partway is re-run from the merge-readiness loop
once the cause is settled, after the return-to-draft procedure below,
with no manual cleanup: a status flip repeats harmlessly, and the
finalizer overwrites its own section rather than stacking one.

### Reopening the review loop after a close-out

You reopen the review loop once a close-out has run, at any point
before merge, when the human orders it, or when the fix you reopen it
for needs no decision of the human's. Never reopen it otherwise,
whatever the gate, the monitor or a later comment turns up. The
return-to-draft procedure below runs before the loop reopens.

The loop then runs as any review loop does. A reopened code loop's
end starts the documentation loop, as any code loop's end does. Only
the documentation loop's end sends the PR through the stages from the
`pr-merge-readiness` spawn on again, so the close-out flips it ready once
more.
That close-out's finalizer posts the rounds the PR's detail chains are
missing, as one supplementary chain; nothing already posted is posted
again.

This rule covers reopening the loop on review findings. The
documentation loop you run on a `documentation loop needed` return from
`pr-merge-readiness` is not a reopened review loop: run it yourself,
without the human's word.

## The return-to-draft procedure

Once a PR's close-out has started — its first step has spawned
`pr-finalizer` — the PR is never ready, and none of its issues In
Review, while anything can move its head. So this procedure runs
whenever such a PR goes back to `pr-merge-readiness` or to a review
loop, whether it is ready or still a draft, and before anything that
can move its head is spawned:

- on a `pr-monitor` report that sends the PR back to
  `pr-merge-readiness`, before it spawns;
- on a regression the PR's diff introduces, before the loop that fixes
  it runs;
- on a review loop reopened per "Reopening the review loop after a
  close-out", before it reopens, an act-now pick at the attention gate
  included;
- on a close-out that failed partway, before it is re-run from the
  merge-readiness loop.

1. Convert the PR to a draft:

   ```text
   /github-prs:pr-draft <PR_REF>
   ```

2. Set every issue `/github-prs:pr-closing-issues <PR_REF>` reports to
   In Progress, per `skills/orchestrate/lib/issue-lifecycle.md`.

When `/github-prs:pr-draft` exits non-zero, spawn nothing that moves
the head, set no issue's status, and read the PR's state once:

```text
/github-prs:pr-view <PR_REF> --json state --jq .state
```

- **`MERGED`** takes `pr-monitor`'s Merged outcome.
- **`CLOSED`** takes its Closed without merging outcome.
- **Anything else**, a failed read included, ends the PR's stages with
  a **Needs Your Attention** row quoting `/github-prs:pr-draft`'s
  error, and the read's when it failed, verbatim.

## The brief for `pr-monitor`

Give it the PR reference, the branch name, and the resolved
`merge-poll-interval-seconds`, `merge-max-unchanged-polls`,
`merge-poll-error-retry-seconds` and `merge-poll-error-max-retries`
from pre-flight, on every spawn — the first, and each re-spawn after
the stages a monitor outcome sent the PR back through, or a pick to
keep waiting:

```text
PR #<n> is ready for review. Branch: <branch-name>
Poll interval: <merge-poll-interval-seconds> seconds
Unchanged-poll bound: <merge-max-unchanged-polls>
Retry wait after a recoverable poll failure: <merge-poll-error-retry-seconds> seconds
Recoverable poll failures retried in a row: <merge-poll-error-max-retries>

Watch the PR per your agent definition. Report back which outcome
ended your loop and the state your last poll found.
```
