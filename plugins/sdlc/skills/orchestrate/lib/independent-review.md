# Independent Review

The independent pass a PR gets once `pr-merge-readiness` returns a
terminal state, before the attention gate, when `independent-review` is
`on`. With it `off`, none of this runs and the attention gate follows
`pr-merge-readiness` directly.

The pass runs the entries of `independent-review-reviewers` on one
head, sequentially, in list order, one `skill-pr-reviewer` spawn per
entry. Every entry runs whatever an earlier one reported, save a
regression "Hold a reviewer's row" sends to the fix loop, which ends the
pass. The `sdlc-final-review-persist` calls below follow the
`sdlc:final-review-persist-interface` skill.

## Reuse a pass on the PR's head

Read the PR's head with
`/github-prs:pr-view <PR_REF> --json headRefOid`, then:

```bash
sdlc-final-review-persist print-head --pr <PR_REF> --head-sha <headRefOid>
```

An exit 3 means no pass is on that head: run one, per "Run the pass".

Otherwise the pass is reused. A reviewer it prints as PASS or FAIL has
run on the head: run it no second time, and hold no row for it and mark
none answered but as step 1 says.

1. **Write each FAIL reviewer's rows that were never written**, as when
   the run was lost before holding them, or a standalone review stored
   the result. List every row the PR holds, answered ones included, and
   its decision records:

   ```bash
   sdlc-agent-result-persist --mode attention-list --pr <PR_REF> --all
   sdlc-decision print --pr <PR_REF>
   ```

   A FAIL reviewer's rows open with the first line "Hold a reviewer's
   row" gives them, with the label and the pass `<k>` its `print-head`
   line carries; a row or a record naming another pass or another head
   is about another result. Its regression row was written when a row
   listed `no-proceed` carries that line, and its other row when a row
   listed without `no-proceed` carries it, or the record file of an
   `attention-item` record does, whatever came of that record.

   For each FAIL reviewer missing either, in the order printed, read its
   detail by the label on the head, since a standalone pass may have
   stored it at another position:

   ```bash
   sdlc-final-review-persist print-detail --pr <PR_REF> \
     --head-sha <headRefOid> --reviewer <position>:<entry>
   ```

   Then run steps 2 to 4 of "Hold a reviewer's row" on it under that
   label and `<k>`, step 3 holding only the rows it would hold that were
   never written.

   Then run step 5 there once, even when no row was missing: the run may
   have been lost after a regression's row was held and before it was
   sent.

2. **Run each reviewer printed as MISSING**, in the order printed, per
   "Re-run one reviewer", unless step 1 sent a regression to the fix
   loop. It never finished on the head, since its pass ended early or was
   interrupted.

3. **Go on to the attention gate.**

## Run the pass

1. **Begin the pass**, with the entries in list order, comma-separated:

   ```bash
   sdlc-final-review-persist begin --pr <PR_REF> --head-sha <headRefOid> \
     --reviewers <entry>[,<entry>...]
   ```

   It prints the pass number, `<k>` below.

2. **Spawn one reviewer per entry, one at a time.** Spawn
   `sdlc:skill-pr-reviewer` for the entry at position `<i>`, from 1,
   and wait for its hand-back. Its `--skill` and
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
   closing line, or with none: run "Hold a reviewer's row" on it before
   the next spawn.

3. **Go on to the attention gate** once every entry has run.

## Re-run one reviewer

A new pass on the same head runs one reviewer alone: step 1 above with
`--rerun <position>:<entry>` in place of `--reviewers`, the label
`print-head` prints the reviewer under on the PR's head, then step 2 for
that reviewer at that position. When the head has no pass, run the whole
pass instead. When its passes name no such reviewer, as once the config
drops it, begin with `--reviewers <entry>` and spawn it at position 1.

## Hold a reviewer's row

A reviewer's row is written here, once, when the reviewer hands back,
or when a reused pass finds it was never written.

1. **Read its result** off disk, `<position>:<entry>` as it was spawned:

   ```bash
   sdlc-final-review-persist print-detail --pr <PR_REF> --pass <k> \
     --reviewer <position>:<entry>
   ```

   An exit 3 means it stored no result. Write a line saying so, then its
   hand-back, with the Write tool to a file in the session scratchpad and
   store that as its result, so that a reused pass reads the reviewer as
   having run, and step 4 can tell that it stored none itself:

   ```bash
   sdlc-final-review-persist result --pr <PR_REF> --pass <k> \
     --reviewer <position>:<entry> --verdict FAIL --from <path>
   ```

   Then run `print-head` as above, whose line for the reviewer carries
   its verdict.

2. **List the PR's rows**, before holding another:

   ```bash
   sdlc-agent-result-persist --mode attention-list --pr <PR_REF>
   ```

   The reviewer's **earlier rows** are those listed at the stage
   `independent-review` that name `<headRefOid>` and its full
   `<position>:<entry>` label, whatever the config lists now, and those
   that name another head and its entry, and, when the config lists that
   entry more than once, its position too — save a row whose first line
   is the one step 3 gives this result, which is about this result.

3. **Hold its rows**, unless its verdict is PASS, per
   `skills/orchestrate/SKILL.md` → "Holding a Needs Your Attention row
   until the close-out", at the stage `independent-review`. Each row's
   problem opens with exactly the line
   `Independent reviewer <position>:<entry>, pass <k>, on <headRefOid>`,
   which names the result the row is about. When its detail or its
   hand-back reports a regression the PR's diff introduces, hold first
   its **regression row**, with `--no-proceed`, whose lines below carry
   the regressions alone. Then hold, without `--no-proceed`, a row whose
   lines below carry the rest: the other findings either reports, or,
   when its skill failed, reported something it could not read as
   findings, or stored no result, the reason either gives. Hold no such
   row when there is no rest.

4. **Retire its earlier rows**, only once step 3 stored its rows or its
   verdict is PASS, each by its id:

   ```bash
   sdlc-agent-result-persist --mode attention-answer --pr <PR_REF> --row <id>
   ```

   Leave one listed `no-proceed` when this run's skill failed or the
   reviewer stored no result itself: such a run has not checked the code
   again.

5. **Send every held regression to the fix loop**, with no question.
   Run step 2's list again and take every row listed `no-proceed` at the
   stage `independent-review`, whatever head it names and whichever
   reviewers are still to run, and each regression this run read whose
   row's `attention-hold` failed, per "When a command fails". With none,
   this step is done. Such a row
   stays listed
   until the fix loop it goes to ends, per "When a regression's fix loop
   ends", so every one listed goes, one held before a run was lost
   included, and none reaches the attention gate.

   Sending ends the pass: the regression paragraph of
   `skills/orchestrate/SKILL.md` → "Handling review findings — the fix
   loop" returns the PR to the loop that fixes it. When those sent are in
   both loops' files, the code loop runs first, from a brief carrying its
   own, and each one in documentation goes among the documentation
   loop's deferred edits.

## When a regression's fix loop ends

Once the loop step 5 sent a regression to has ended — and, when that was
the code loop, the documentation loop after it — and before the
`pr-merge-readiness` spawn that resumes the run, list the PR's rows as
step 2 does. Every row listed `no-proceed` at the stage
`independent-review` went to that loop, whose review has settled its
regression: mark each answered, by its id, whether or not the PR's head
moved:

```bash
sdlc-agent-result-persist --mode attention-answer --pr <PR_REF> --row <id> [--unfixed]
```

Whether the loop fixed a row's regression is taken from its fixer's
report — `issue-fixer`'s in the code loop, `docs-writer`'s in the
documentation loop, the last report that loop's fixer gave on it — and
never from comparing commits. Pass `--unfixed` when that report says
the fixer judged a regression the row carries not real or left it
unchanged, and leave it off when it says the fixer fixed each, at that
round or at an earlier commit. `--unfixed` stores on the row that the
independent reviewer reported a regression the fix loop left unfixed;
`attention-list --all` prints such a row `unfixed` from then on, and no
later step decides it otherwise. A row whose regression no surviving
fixer report covers, as after a lost run, is marked nothing: it stays
listed, and the next pass sends it again.

A regression step 5 sent from a reviewer's detail or hand-back because
its row's `attention-hold` failed has no row to mark: hold that row now,
as step 3 would have, with `--no-proceed`, and mark it answered as
above, so that a pass reused on the head finds it written.

The pass after the loop then runs per "Reuse a pass on the PR's head":
on a head the loop did not move it is reused, writing no row for those
results again and sending nothing for them, and on a moved head it runs
fresh.

A failed list or answer leaves a regression's row unanswered, and a
failed hold leaves it unwritten; the next pass sends it to the fix loop
again, per "When a command fails", and that loop's fixer reports it
fixed at an earlier commit, or not.

## When a command fails

These rules cover every failed call this file makes.

A failed `attention-hold` puts its row in the summary's table, per
`skills/orchestrate/SKILL.md` → "Holding a Needs Your Attention row
until the close-out". On any failure, still finish "Hold a reviewer's
row" for a reviewer that handed back, from its hand-back where a read
failed. When the list of step 2 is what failed, retire no row.

For a reviewer of a reused pass, whose hand-back is gone, hold no row
when another read of "Reuse a pass on the PR's head" failed: the next
reuse finds the row still unwritten. A failed `sdlc-decision print`
there leaves only a FAIL reviewer's other row in doubt, since the list
alone says whether its regression row was written: write a missing
regression row, and hold no other row for it.

A failed read of the PR's head or of `print-head` in "Reuse a pass on
the PR's head", or a failed `begin`, runs no reviewer and holds no row:
run step 5 of "Hold a reviewer's row" once, its list included, so a
regression row held before still goes to the fix loop.

A failed `result` in step 1 of "Hold a reviewer's row", or a failed
`print-head` read after it, leaves the reviewer's verdict FAIL: finish
"Hold a reviewer's row" from its hand-back. A failed `result` also
leaves the reviewer with no result on the head, so a reused pass runs it
again as MISSING.

A failed `--mode agent` record changes nothing in the pass, which reads
nothing that record writes. `/sdlc:orchestrate-cleanup` then does not
find that reviewer's worktree, so quote the call's stderr, with the
reviewer's agent id, beside the lines the post-merge tail relays.

A failure never puts a regression to the human as a question. Step 5
still sends each regression this run read from a reviewer's detail or
hand-back, from that detail or hand-back when its list failed or its
row's `attention-hold` did.

A failed call other than `--mode agent` stops the PR's stages only
when no regression could be read from any source — no row step 5
lists, no reviewer's detail or hand-back — once every entry the failure
left able to run has run. It then ends them as a **Needs Your
Attention** row in the summary quoting its stderr, with the PR left
draft, so that no close-out passes over what it left unread or
unwritten, and the next run's reuse reads it again. Otherwise the
regression goes to the fix loop, and the pass after it reads again what
the failure left unread or unwritten.
