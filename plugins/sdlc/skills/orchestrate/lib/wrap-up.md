# Wrap-up

The post-merge tail that runs once after the last PR's monitor loop
ends — or, under `merge-wait: skip`, after the last PR's ready flip —
and the summary that closes the run.

## The post-merge tail, once per run

After the last PR's monitor loop ends, or its ready flip under
`merge-wait: skip`, and before you write the summary, run the cleanup
once for each PR the run merged, `<n>` being its number field:

```text
/sdlc:orchestrate-cleanup <n>
```

Ask the human nothing about it. Relay one line per PR: what it
removed, and any `failed` line quoted, adding no count or list of your
own. A PR the run did not see merge gets no cleanup.

Then write the summary.

## Summary

Once all waves are complete, all review loops have settled, and the
post-merge tail has run, deliver a summary:

```text
## Issue Fix Summary

### Merged
| Batch | Issues | PR | Review Verdict | Review Rounds | Style-fix Rounds | In-loop Rebases | Readiness Remedies | Independent Pass | Doc Changes |
|-------|--------|----|-----------------|---------------|------------------|-----------------|--------------------|------------------|-------------|
| A | <link-prefix>101 | <PR1> | Approved | 1 code, 1 documentation | 0 | 0 | 0 | PASS (1:code-review:high PASS) | README.md — documents the new flag |
| B | <link-prefix>106, <link-prefix>104 | <PR2> | Approved (both) | 2 code (fixed high on 104), 1 documentation | 1 | 1 | 1 (BEHIND, rebased) | FAIL (1:code-review:high FAIL, 2:security-review PASS) | docs/api.md — records the changed endpoint |

### Ready, not monitored
| Batch | Issues | PR | Review Verdict | Review Rounds | Style-fix Rounds | In-loop Rebases | Readiness Remedies | Independent Pass | Doc Changes |
|-------|--------|----|-----------------|---------------|------------------|-----------------|--------------------|------------------|-------------|
| E | <link-prefix>107 | <PR4> | Approved | 1 code, 1 documentation | 0 | 0 | 0 | off | none |

### Left Draft
| Batch | Issues | PR | Review Verdict | Review Rounds | Human's Pick |
|-------|--------|----|-----------------|---------------|--------------|
| C | <link-prefix>102 | <PR3> | Needs changes (medium on 102) | 10 code | stop at the code loop's round cap |

### Needs Your Attention
| Issue | PR | Problem |
|-------|----|---------|
| <link-prefix>108  | <PR5> | Closed without merging; the last poll found it CLOSED |

### Sequential Queue (not yet started)
| Batch | Issues | Waiting On | Reason |
|-------|--------|-----------|--------|
| D | <link-prefix>103 | Batch C to merge | same file conflict |

Every PR under Merged merged while this run watched it; this run merged
nothing itself.

To start the sequential queue, reply: "continue with <link-prefix>103"
```

The `Independent Pass` cell is the PR's head as
`sdlc-final-review-persist print-head --pr <PR_REF> --head-sha <headRefOid>`
prints it, `<headRefOid>` read with
`/github-prs:pr-view <PR_REF> --json headRefOid`: the verdict, then
each reviewer with its latest verdict, a reviewer with no result
included. It reads `off` when `independent-review` is `off`. It then
names each row
`sdlc-agent-result-persist --mode attention-list --pr <PR_REF> --all`
prints `unfixed`, with the reviewer and head its first problem line
names, saying the independent reviewer reported a regression the fix
loop found nothing to fix. That line alone decides it, never the PR's
head as the cell is written.

Under `merge-wait: skip`, every PR the run flipped ready goes under
**Ready, not monitored** rather than **Merged**: it is ready and
unmerged, and nothing is watching it. Leave that table out when it has
no rows.

Decide the **Left Draft** rows by each PR's state at the end of the
run. A PR goes there only when it is still draft then, a pick the human
put to a decision left it so — at a loop end any pick but starting the
next stage, and at the attention gate a pick to leave the PR draft —
and no later stage moved it on; its `Human's Pick` cell
names the last such pick as the reply gave it. A PR that such a pick
sent round again and that later went ready or merged is listed under
the table that state puts it in, and not here. Leave that table out
when it has no rows too.

A **Needs Your Attention** row is something the human must act on to
merge, unblock, or trust a PR of this run that never reached the human
as a decision. Anything put to the human as a decision — through
`sdlc-decision`, answered or resolved by a standing ruling — gets no
row: the human already ruled on it. An observation the loop
already had a chance to act on does not qualify — the loop was where
it was cheap to settle, and holding it to the end spends the human's
turn on work that was yours.
The summary lists no Low finding, and asks nothing about one.
The rows are the ones `skills/orchestrate/SKILL.md` → "Holding a Needs
Your Attention row until the close-out" sends to the summary, and each
row the first call below still prints for a PR once its stages have
ended, save one already put to the human: acting on a row leaves it
listed, and the `attention-item` records the second call names quote the
`row <id>` line of each row put to the human:

```bash
sdlc-agent-result-persist --mode attention-list --pr <PR_REF>
sdlc-decision print --pr <PR_REF>
```

A row a stage names for a pick that ended the PR's stages — a failing
required check left as it is, a monitor loop the human stopped waiting
on — states what that pick left the PR in, which the human still has to
act on, and qualifies.
A row for a PR closed without merging or for a declined wait names
which it was and the state the last poll found, so the human reading
the summary knows whether the PR is gone or still open, ready, and
unmerged; a script error's row quotes the error verbatim, and the state
the last poll found if any poll ran, since the error leaves the PR's
state unknown.

Every cell in those tables is a claim to the human, and most arrive
from a teammate's report — the `Doc Changes` list is `docs-writer`'s,
and the `Review Verdict` and the severity detail behind it are the
reviewer's — while `Review Rounds`, `Style-fix Rounds`,
`In-loop Rebases` and `Readiness Remedies` are your own counts, the
first one per loop, as each loop's bound counts them, `In-loop Rebases`
the PR's rebase rounds, and the last one counting close-out
`pr-merge-readiness` remedies only, naming each state
`pr-merge-readiness` reported and the remedy it drove. Fill them as
the claims they are: verify the PR column and its merged state
against the live PR, since the human reads the table as
the record of what landed; say what a finding's provenance was when it
is not the review's own — a defect you observed yourself is never "the
review found" it, while one the human raised and you relayed as an
adjustment comment is the review's finding by the round that minted
and broke its theorem; and give a discrepancy your re-read could not
settle its own **Needs Your Attention** row, naming both versions.
