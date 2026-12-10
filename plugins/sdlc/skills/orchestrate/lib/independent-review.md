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

On a failure anywhere in this file, first look for the regression the
failure would otherwise hide. Take each hand-back of a reviewer just
run, and read each one's stored detail in the pass `begin` printed, by
the label it was spawned under:

```bash
sdlc-final-review-persist print-detail --pr <PR_REF> --pass <k> \
  --reviewer <position>:<entry>
```

An exit 3 means the reviewer stored no detail, and its hand-back stands
for it. When a hand-back or a detail reports a regression the PR's diff
introduces, it goes to the fix loop as "Hold the rows" step 2 says.
Otherwise — a read that itself fails reporting nothing — hold the
failure's stderr verbatim as a row at the stage `independent-review`, on
`<headRefOid>`, with each failed read's stderr beside it, per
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

Acting now on a held row for a reviewer whose skill failed, or that has
no result on the head, runs a new pass on the same head with that
reviewer alone: step 1 above with `--rerun <position>:<entry>` in place
of `--reviewers`, naming the reviewer by the label its row names it by,
step 2 for that one reviewer at that position, and step 3, whose
`print-head` reads the re-run's result in place of the earlier one. Its
rows are then held per "Hold the rows", that reviewer being the one
just run.

## Hold the rows

The outcome is the `print-head` lines, and each reviewer is named by the
`<position>:<entry>` label it prints under, which `--rerun` and
`print-detail --head-sha` take. Reuse and a pass just run hold rows by
the same steps:

1. **Retire the pass's earlier rows on the head.** List the PR's rows:

   ```bash
   sdlc-agent-result-persist --mode attention-list --pr <PR_REF> \
     --head-sha <headRefOid>
   ```

   and mark each listed at the stage `independent-review`, and no other,
   answered, by its id, since the rows step 3 holds state this head's
   outcome in full:

   ```bash
   sdlc-agent-result-persist --mode attention-answer --pr <PR_REF> --row <id>
   ```

2. **Look for a regression.** Read each FAIL reviewer's detail:

   ```bash
   sdlc-final-review-persist print-detail --pr <PR_REF> --head-sha <headRefOid> \
     --reviewer <position>:<entry>
   ```

   and take each reviewer just run's hand-back as it stands, whatever
   `print-head` prints for that reviewer. A regression the PR's diff
   introduces that a reviewer just run reports goes to the fix loop,
   unless the detail of a reviewer not just run reports the same
   regression. Every other regression — one only a result an earlier
   pass on the head stored reports — goes to no fix loop: step 3 holds
   it. A regression a head already sent to the fix loop is still on
   that head only when the loop left the head unmoved, and then an
   earlier pass's result reports it, so no head sends one regression to
   the fix loop twice.

   When a regression goes to the fix loop, hold no row — not for its
   reviewer, not for any other, and not for the later entries the ended
   pass left MISSING — and run no step below: the regression paragraph
   of `skills/orchestrate/SKILL.md` → "Handling review findings — the
   fix loop" returns the PR to the loop that fixes it, and no attention
   gate runs before the independent pass that loop's end leads back to.

3. **Hold a row** for each reviewer `print-head` prints as FAIL or
   MISSING, per `skills/orchestrate/SKILL.md` → "Holding a Needs Your
   Attention row until the close-out", at the stage
   `independent-review`, on `<headRefOid>`. The row's problem opens
   `Independent reviewer <position>:<entry> on <headRefOid>`, then
   carries:

   - for a reviewer just run that stored no result in the pass, its
     hand-back's report, quoted, whatever `print-head` prints for it;
   - otherwise, for a reviewer whose detail reports a regression the
     PR's diff introduces, that regression, held with `--no-proceed`,
     so the PR is never flipped ready over it;
   - otherwise, for a reviewer whose skill reported findings, those
     findings, as step 2's detail gives them;
   - for one whose skill failed, or reported something it could not
     read as findings, the reason that detail gives;
   - for any other MISSING reviewer, that it has no result on the head.

4. Go on to the attention gate.
