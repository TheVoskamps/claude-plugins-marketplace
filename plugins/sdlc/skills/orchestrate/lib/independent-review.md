# Independent Review

The independent pass a PR gets once `pr-merge-readiness` returns a
terminal state, before the attention gate, when `independent-review` is
`on`. With it `off`, none of this runs and the attention gate follows
`pr-merge-readiness` directly.

The pass runs the entries of `independent-review-reviewers` on one
head, sequentially, in list order, one `skill-pr-reviewer` spawn per
entry. Every entry runs whatever an earlier one reported, save a
regression the PR's diff introduces: a hand-back reporting one ends the
pass, and no later entry runs. The
`sdlc-final-review-persist` calls below follow the
`sdlc:final-review-persist-interface` skill.

## Reuse a pass on the PR's head

Read the PR's head with
`/github-prs:pr-view <PR_REF> --json headRefOid`, then:

```bash
sdlc-final-review-persist print-head --pr <PR_REF> --head-sha <headRefOid>
```

A pass on that head is the outcome, and no reviewer runs: hold its rows
per "Hold the rows" below, with no reviewer just run.

With no such pass, run the steps below.

On a failure anywhere in this file, first, in a "Re-run one reviewer"
pass, mark the held row the re-run acts on answered, as that section
marks it, so the attention gate puts the failure to the human rather
than running the re-run again. Then look for the regression the
failure would otherwise hide. Take each hand-back of a reviewer just
run, and read each one's stored detail in the pass `begin` printed, by
the label it was spawned under:

```bash
sdlc-final-review-persist print-detail --pr <PR_REF> --pass <k> \
  --reviewer <position>:<entry>
```

and, once `print-head` lines were read, each FAIL reviewer's detail
"Hold the rows" step 1 has not read yet, as that step reads it. An exit
3 means the reviewer stored no detail, and its hand-back stands for it.
When a hand-back or a detail reports a regression the PR's diff
introduces, it goes as "Hold the rows" step 1 says. Otherwise — a read
that itself fails reporting nothing — hold the failure's stderr
verbatim as a row, with each failed read's stderr beside it, per
`skills/orchestrate/SKILL.md` → "Holding a Needs Your Attention row
until the close-out", acting on which now runs this file again, and go
on to the attention gate.

## Run the pass

1. **Begin the pass**, with the entries in list order, comma-separated:

   ```bash
   sdlc-final-review-persist begin --pr <PR_REF> --head-sha <headRefOid> \
     --reviewers <entry>[,<entry>...]
   ```

   It prints the pass number, `<k>` below.

2. **Spawn one reviewer per entry, one at a time.** Spawn
   `sdlc:skill-pr-reviewer` for the entry at position `<i>`, from 1,
   and wait for its hand-back before the next spawn. Its `--skill` and
   `--level` come from the entry: `code-review:<level>` is
   `--skill code-review --level <level>`, `security-review` is
   `--skill security-review`, and `skill:<name>` is `--skill <name>`,
   with no `--level` on either of the last two:

   ```text
   --pr #<n>
   --branch <branch-name>
   --pass <k>
   --reviewer <i>:<entry>
   --skill <name>
   --level <level>

   Review this PR per your agent definition. Report back the verdict,
   the detail, and your closing Return: line.
   ```

   Record each spawn with `sdlc-agent-result-persist --mode agent`, as
   every spawn for a PR is recorded. A hand-back is final whatever its
   closing line, or with none: the next entry is spawned after it,
   unless it reports a regression the PR's diff introduces, which ends
   the pass.

3. **Read the outcome** off disk, never off the hand-backs:

   ```bash
   sdlc-final-review-persist print-head --pr <PR_REF> --head-sha <headRefOid>
   ```

   Then hold its rows per "Hold the rows" below, the pass's reviewers
   being the ones just run.

## Re-run one reviewer

Acting now on a held row for a reviewer whose skill failed, or for one
whose regression a fix loop closed on the head, per "Hold the rows"
step 1, runs a new pass on the same head with that reviewer alone: step
1 above with `--rerun <position>:<entry>` in place of `--reviewers`,
naming the reviewer by the label its row names it by, step 2 for that
one reviewer at that position, and step 3, whose `print-head` reads the
re-run's result in place of the earlier one. Before holding rows from
it, mark the held row the re-run acts on answered, by the id the
attention gate listed it under, which lists it `acted` from then on:

```bash
sdlc-agent-result-persist --mode attention-answer --pr <PR_REF> --row <id>
```

The re-run's result is then the one rows are held by, that reviewer
being the one just run.

## Hold the rows

The outcome is the `print-head` lines, and each reviewer is named by the
`<position>:<entry>` label it prints under, which `--rerun`,
`print-detail --head-sha` and `route` take. Reuse and a pass just run
hold rows by the same steps:

1. **Look for a regression.** Read each FAIL reviewer's detail:

   ```bash
   sdlc-final-review-persist print-detail --pr <PR_REF> --head-sha <headRefOid> \
     --reviewer <position>:<entry>
   ```

   and take each reviewer just run's hand-back as it stands, whatever
   `print-head` prints for that reviewer. For each reviewer whose detail
   or hand-back reports a regression the PR's diff introduces, mark the
   result that detail is read from as sent to a fix loop — for a
   reviewer just run, the result the pass `begin` printed stored for it,
   by `--pass <k>`, and for any other reviewer the one `print-head`
   prints, by `--head-sha <headRefOid>`:

   ```bash
   sdlc-final-review-persist route --pr <PR_REF> \
     (--pass <k> | --head-sha <headRefOid>) --reviewer <position>:<entry>
   ```

   Exit 0, or exit 3 for a reviewer just run that stored no result in
   its pass, sends its regression to the fix loop. Exit 4 means that
   result already sent the PR to a fix loop, which ended without moving
   the head: a round of that loop closed the regression the reviewer
   still reports, a discrepancy your re-read of the two cannot settle,
   so it goes to no fix loop again and is held in step 3.

   A `route` call that fails with any other exit ends this step: when an
   earlier call of it exited 0, or 3 for a reviewer just run, every
   regression this step found goes to the fix loop as below, the
   failure's stderr with it, and this step is not run again, since a
   second run would read its own marks as exit 4. Otherwise the failure
   goes as "On a failure anywhere in this file" above says.

   When a regression goes to the fix loop, hold no row — not for its
   reviewer, not for any other, and not for the later entries the ended
   pass left MISSING — and run no step below: the regression paragraph
   of `skills/orchestrate/SKILL.md` → "Handling review findings — the
   fix loop" returns the PR to the loop that fixes it, and no attention
   gate runs before the independent pass that loop's end leads back to.

2. **List every row the PR holds, answered or not:**

   ```bash
   sdlc-agent-result-persist --mode attention-list --full --pr <PR_REF>
   ```

3. **Hold a row**, per `skills/orchestrate/SKILL.md` → "Holding a Needs
   Your Attention row until the close-out", at the stage
   `independent-review`, for each reviewer `print-head` prints as FAIL
   or MISSING — save one a listed `independent-review` row not listed
   `acted`, answered or not, already names on this head, unless it is a
   reviewer just run, whose result no earlier row reports. An `acted`
   row's act-now remedy has run, so a reviewer still failing on this head
   is put to the human again by a new row. The row's
   problem opens
   `Independent reviewer <position>:<entry> on <headRefOid>` — for a
   reviewer whose `route` exited 4 in step 1,
   `Independent reviewer <position>:<entry> on <headRefOid> still reports a regression`
   — then carries:

   - for a reviewer just run that stored no result in the pass, its
     hand-back's report, quoted, whatever `print-head` prints for it;
   - otherwise, for a reviewer whose `route` exited 4 in step 1, the
     regression step 1's detail reports, that the fix loop it went to
     ended on this head without moving it, and, as the remedy for acting
     on it now, re-running that reviewer per "Re-run one reviewer";
   - otherwise, for a reviewer whose skill reported findings, those
     findings, as step 1's detail gives them;
   - for one whose skill failed, or reported something it could not
     read as findings, the reason that detail gives;
   - for any other MISSING reviewer, that it has no result on the head.

4. Go on to the attention gate.
