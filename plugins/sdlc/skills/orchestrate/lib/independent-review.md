# Independent Review

The independent pass a PR gets once `pr-merge-readiness` returns a
terminal state, before the close-out, when `independent-review` is
`on`. With it `off`, none of this runs and the close-out follows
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
sdlc-final-review-persist print-pass --pr <PR_REF> --head-sha <headRefOid>
```

A pass on that head is the outcome, and no reviewer runs. With no such
pass, run the steps below. On a failure, raise its stderr verbatim as a
**Needs Your Attention** row and go on to the close-out.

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
   sdlc-final-review-persist print-pass --pr <PR_REF> --head-sha <headRefOid>
   ```

## After the pass

Whatever the pass's verdict, spawn no fixer, ask no question, and go on
to the close-out — save a regression the PR's diff introduces that a
reviewer reports, which `skills/orchestrate/SKILL.md` → "Handling
review findings — the fix loop" returns to the loop that fixes it.
The results stay on the posted reviews. Hold the pass's verdict and
each reviewer's verdict, as the last `print-pass` printed them, for the
summary.
