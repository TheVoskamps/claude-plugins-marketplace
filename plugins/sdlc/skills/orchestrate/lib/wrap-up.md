# Wrap-up

The post-merge tail that runs once no PR of the run has a stage left and
no stop is open, and the summary that closes the run.

## The post-merge tail, once per run

Before you write the summary, run the cleanup
once for each PR the run merged, `<n>` being its number field:

```text
/sdlc:orchestrate-cleanup <n>
```

Ask the human nothing about it. Relay one line per PR: what it
removed, and any `failed` line quoted, adding no count or list of your
own. A PR the run did not see merge gets no cleanup here; an abandoned
one had its own when it was abandoned.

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

### Abandoned
| Batch | Issues | PR | Review Rounds | Reason |
|-------|--------|----|---------------|--------|
| C | <link-prefix>102, <link-prefix>105 | <PR3> | 10 code | <link-prefix>105 — its two criteria on the retry count cannot both hold |

Restart: `/sdlc:orchestrate-groom <N>` on each issue, then
`/sdlc:orchestrate <N>`.

### Needs Your Attention
| Issue | PR | What | What I would do |
|-------|----|------|-----------------|
| <link-prefix>101 | <PR1> | The help text of a neighbouring command names a flag that is gone; it does not block | File an issue of its own |

### Sequential Queue (not yet started)
| Batch | Issues | Waiting On | Reason |
|-------|--------|-----------|--------|
| D | <link-prefix>103 | Batch E to merge | same file conflict |

Every PR under Merged merged while this run watched it; this run merged
nothing itself.

To start the sequential queue, reply: "continue with <link-prefix>103"
```

The `Independent Pass` cell is the PR's last pass as `print-pass`
printed it: the pass's verdict, then each reviewer with its verdict,
a reviewer with no result included. It reads `off` when
`independent-review` is `off`.

Under `merge-wait: skip`, every PR the run flipped ready goes under
**Ready, not monitored** rather than **Merged**: it is ready and
unmerged, and nothing is watching it. Leave that table out when it has
no rows.

**Abandoned** lists each PR the human abandoned, its `Reason` cell what
stopped the run and, in a batch, in which issue. Leave the table and its
restart line out when it has no rows.

**Needs Your Attention** holds what the human should know or act on once
the run is over, whatever state the PR ended in: every finding the
ruling table of `skills/orchestrate/SKILL.md` left as not blocking, with
what you would do about it, every theorem left unsettled, with its claim
and why it could not be settled, a
discrepancy your re-read could not settle, a PR closed without merging,
with the state the last poll found, a batch whose seed failed, with what
failed, and anything else of that kind. A row asks for nothing: it says
what is so and what you would do.

Read the unsettled theorems when you write the summary, for each PR of
the run, an abandoned one included: they are the entries under
`## Theorems that could not be settled` in the review file of the code
loop's last reviewed round and of the documentation loop's, each printed
with:

```bash
sdlc-agent-result-persist --mode print-review --pr <PR_REF> --round <N>
```

A review file without that heading left none.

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
