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
run on the head: run it no second time, hold no row for it and mark none
answered. One it prints as MISSING never finished there, since its pass
ended early or was interrupted: run each, in the order printed, per
"Re-run one reviewer". Then go on to the attention gate.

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

A reviewer's row is written here, once, when the reviewer hands back.

1. **Read its result** off disk, `<position>:<entry>` as it was spawned:

   ```bash
   sdlc-final-review-persist print-detail --pr <PR_REF> --pass <k> \
     --reviewer <position>:<entry>
   ```

   An exit 3 means it stored no result. Write its hand-back with the
   Write tool to a file in the session scratchpad and store that as its
   result, so that a reused pass reads the reviewer as having run:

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
   `independent-review` that name its entry, and, when the config lists
   that entry more than once, its position too.

3. **Hold its row**, unless its verdict is PASS, per
   `skills/orchestrate/SKILL.md` → "Holding a Needs Your Attention row
   until the close-out", at the stage `independent-review`. The problem
   opens `Independent reviewer <position>:<entry> on <headRefOid>`, then
   carries the findings its detail or its hand-back reports, or, when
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

5. **Send a regression to the fix loop** when step 3's row carries one,
   unless step 2 listed a `no-proceed` row on `<headRefOid>` carrying the
   same regression: the fix loop has had that one on this head, and its
   row takes it to the human at the gate. Sending it ends the pass: the
   regression paragraph of `skills/orchestrate/SKILL.md` → "Handling
   review findings — the fix loop" returns the PR to the loop that fixes
   it, whose end leads back to this file.

## When a command fails

A failed `attention-hold` is handled as `skills/orchestrate/SKILL.md` →
"Holding a Needs Your Attention row until the close-out" says. On any
other failure in this file, still finish "Hold a reviewer's row" for a
reviewer that handed back, from its hand-back where a read failed. When
the list of step 2 is what failed, retire no row and send no regression
to the fix loop.

Then hold the failure's stderr verbatim as a row at the stage
`independent-pass`, whose remedy is to run this file again, and, unless
step 5 sent a regression to the fix loop, go on to the attention gate.
