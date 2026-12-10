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

1. **Write each FAIL reviewer's row that was never written**, as when
   the run was lost before holding it, or a standalone review stored the
   result. List the PR's rows and its decision records:

   ```bash
   sdlc-agent-result-persist --mode attention-list --pr <PR_REF>
   sdlc-decision print --pr <PR_REF>
   ```

   A FAIL reviewer's row was written when the first line "Hold a
   reviewer's row" gives it, with the label and the pass `<k>` its
   `print-head` line carries, is in a listed row, or in the record file
   of an `attention-item` record, whatever came of that record. A row or
   a record naming another pass or another head is about another result.

   For each FAIL reviewer with neither, in the order printed, run steps 1
   to 4 of "Hold a reviewer's row" under that label and `<k>`, its detail
   read by the label on the head, since a standalone pass may have stored
   it at another position:

   ```bash
   sdlc-final-review-persist print-detail --pr <PR_REF> \
     --head-sha <headRefOid> --reviewer <position>:<entry>
   ```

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
   entry more than once, its position too.

3. **Hold its row**, unless its verdict is PASS, per
   `skills/orchestrate/SKILL.md` → "Holding a Needs Your Attention row
   until the close-out", at the stage `independent-review`. The problem's
   first line is exactly
   `Independent reviewer <position>:<entry>, pass <k>, on <headRefOid>`,
   which names the result the row is about. The lines below
   carry the findings its detail or its hand-back reports, or, when
   its skill failed, reported something it could not read as findings,
   or stored no result, the reason either gives. Hold it with
   `--no-proceed` when either reports a regression the PR's diff
   introduces.

4. **Retire its earlier rows**, only once step 3 stored its row or its
   verdict is PASS, each by its id:

   ```bash
   sdlc-agent-result-persist --mode attention-answer --pr <PR_REF> --row <id>
   ```

   Leave one listed `no-proceed` when this run's skill failed or the
   reviewer stored no result itself: such a run has not checked the code
   again.

5. **Send each held regression the fix loop has not had.** Run step 2's
   list again and take every row listed `no-proceed` at the stage
   `independent-review`, whatever head it names, save the earlier rows of
   a reviewer still to run on `<headRefOid>`, whose run may retire them.
   With none, this step is done. A row is held before its regression is
   sent, so it never shows that the fix loop has had it; a posted fixer
   brief does:

   ```text
   /github-prs:pr-view <PR_REF> --json reviews,commits
   ```

   ```bash
   sdlc-fixer-brief --all <PR_REF>
   ```

   The fix loop has had a row's regression when a brief carrying it has a
   `createdAt`, on the `--- comment <createdAt> ---` line above it, later
   than the regression was first reported on the head the row names. That
   is the earliest `submittedAt` among the reviews that carry an
   `<!-- sdlc:independent-review <k> <position>:<entry> -->` line and
   report the regression, and whose `commit` is that head or whose `<k>`
   is the row's pass. When no such review was posted, it is that head's
   `committedDate` among the commits; when the head is not among them
   either, any brief carrying the regression counts.

   One the fix loop has had stays on its row, which takes it to the human
   at the gate. Send every other one, with no question. Sending ends the
   pass: the regression paragraph of `skills/orchestrate/SKILL.md` →
   "Handling review findings — the fix loop" returns the PR to the loop
   that fixes it, whose end leads back to this file. When those sent are
   in both loops' files, the code loop runs first, from a brief carrying
   its own, and each one in documentation goes among the documentation
   loop's deferred edits. When all are in documentation, they go on that
   loop's posted fixer brief, never on its writing brief, so that one
   first sent as a deferred edit is not sent without end on an unmoved
   head.

## When a command fails

A failed `attention-hold` is handled as `skills/orchestrate/SKILL.md` →
"Holding a Needs Your Attention row until the close-out" says. On any
other failure in this file, still finish "Hold a reviewer's row" for a
reviewer that handed back, from its hand-back where a read failed. When
the list of step 2 is what failed, retire no row; when a read of step 5
is, send no regression to the fix loop.

For a reviewer of a reused pass, whose hand-back is gone, hold no row
when a read of "Reuse a pass on the PR's head" failed: the next reuse
finds the row still unwritten.

Then hold the failure's stderr verbatim as a row at the stage
`independent-pass`, whose remedy is to run this file again, and, unless
step 5 sent a regression to the fix loop, go on to the attention gate.
Hold that row with `--no-proceed` when the failure left unsettled whether
a FAIL reviewer's row was written, or left one unwritten: that row may
carry a regression.
