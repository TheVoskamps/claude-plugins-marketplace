---
name: pr-draft
description: Convert a ready-for-review GitHub pull request back to a draft (ready -> draft).
---

# PR Draft

Convert a ready-for-review GitHub pull request back into a draft. Use
this manually when a PR that was flipped to ready turns out to still
need work (e.g. it looks untested), to re-arm the draft safety gate:
the repo's auto-merge workflow filters `isDraft == false`, so a draft
PR cannot be auto-merged.

## Invocation

```text
/pr-draft <PR>
```

- `<PR>` (required): the pull request, in any form
  `skills/lib/pr-reference.md` lists.

## Execution

Run the bundled script, spelled as a bare name:

```bash
pr-draft <PR>
```

The script converts the PR, then re-reads it. A PR that is already a
draft is left as it is — `gh` warns about it on stderr and succeeds —
so the script is safe to run more than once.

**A failed attempt is retried.** When the `gh` call or the re-read
fails, or the re-read still shows the PR ready, the script waits
**10 s** and converts and re-reads again, then waits a further **30 s**
and tries a third time. A failure a retry recovers from prints nothing.
Once the third attempt fails, the script exits with the status and
stderr of that failure alone, as a run with no retry would.

## Output and exit status

- **Exit 0** — the re-read shows the PR a draft. Stdout is one line,
  `PR <PR> is now a draft`, whether or not a retry ran; report it back.
- **Exit 1** — a command the script ran failed on every attempt, such
  as the `gh` call, and its own error is on stderr above the script's
  line. Surface it verbatim.
- **Exit 2** — a usage error; nothing was sent to GitHub.
- **Exit 3** — the conversion did not land: the third re-read still
  shows the PR ready. Stderr says so; report it.
