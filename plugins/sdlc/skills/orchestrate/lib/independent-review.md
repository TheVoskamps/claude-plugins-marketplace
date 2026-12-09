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

A pass on that head is the outcome, and no reviewer runs. A pass
`/sdlc:git-review-pr --skill` ran on the head held no row, so list the
rows the PR holds unanswered:

```bash
sdlc-agent-result-persist --mode attention-list --pr <PR_REF>
```

and hold a row, per `skills/orchestrate/SKILL.md` → "Holding a Needs
Your Attention row until the close-out", at the stage
`independent-review`, for each reviewer `print-head` prints as FAIL or
MISSING that no listed `independent-review` row names as
`<position>:<entry>`. The row names the reviewer and, for a FAIL, carries
the stored detail — its findings, or why its skill failed — as
`sdlc-final-review-persist print-detail --pr <PR_REF> --head-sha
<headRefOid> --reviewer <position>:<entry>` prints it; for a MISSING,
its reason is that it has no result on the head. Then go on to the
attention gate.

With no such pass, run the steps below. On a failure, hold its stderr
verbatim as a row, per the same section, acting on which now runs this
file again, and go on to the attention gate.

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

## Re-run one reviewer

Acting now on a held row for a reviewer whose skill failed runs a new
pass on the same head with that reviewer alone: step 1 above with
`--rerun <position>:<entry>` in place of `--reviewers`, naming the
reviewer as the row does, step 2 for that one reviewer at that
position, and step 3, whose `print-head` reads the re-run's result in
place of the earlier one. Then hold rows for that pass as below.

## After the pass

Unless a reviewer ended the pass on a regression the PR's diff
introduces, hold a row, per `skills/orchestrate/SKILL.md` → "Holding a
Needs Your Attention row until the close-out", for each reviewer of the
pass just run whose result is FAIL or MISSING, at the stage
`independent-review`:

- **A reviewer whose skill reported findings**, its hand-back closing on
  `Return: posted FAIL` — the row names the reviewer as
  `<position>:<entry>` and carries its findings, as
  `sdlc-final-review-persist print-detail --pr <PR_REF> --pass <k>
  --reviewer <position>:<entry>` prints them.
- **A reviewer whose skill failed, or reported something it could not
  read as findings**, its hand-back closing on `Return: skill failed:`,
  or a reviewer with no result — the row names the reviewer and its
  reason: the `skill failed:` reason, or, with no result, the
  hand-back's report, quoted.

Then go on to the attention gate — unless a reviewer ended the pass on
a regression the PR's diff introduces: the regression paragraph of
`skills/orchestrate/SKILL.md` → "Handling review findings — the fix
loop" returns the PR to the loop that fixes it, and no attention gate
runs before the independent pass that loop's end leads back to.
