---
name: orchestrate-analysis
description: Report where an /sdlc:orchestrate run's wall-clock time went for one PR — a begin-to-end timeline, totals, per-round review phases, the generator tier of every round, the round-0 seed included, every wait on the human, and each ruling on a theorem or on a fixer-brief finding that names none — by running the read-only sdlc-orchestrate-analysis script.
---

# Orchestrate Analysis

Run `sdlc-orchestrate-analysis` over one PR and present what it prints.
The script owns the whole report — which sources it reads, how it
attributes time, and what it names as missing — so this skill adds
nothing to its output, and reads no source of its own to supplement
it.

## Invocation

```text
/sdlc:orchestrate-analysis <PR>
```

`<PR>` is the PR as `N` or `#N`. This skill acts only on the
repository Claude Code runs in, so it refuses every longer form —
`repo#N`, `owner/repo#N`, `host/owner/repo#N`, a URL: say that it
takes a PR only as `N` or `#N`, and stop. If `$ARGUMENTS` carries none,
ask which PR before running anything.

## Process

1. Resolve the PR once, its operand quoted, since an unquoted `#`
   starts a shell comment that drops it and every argument after it:

   ```bash
   github-ref item --type pr '<PR>'
   ```

   On a non-zero exit, say the PR could not be resolved, with the exit
   status, and stop. On exit 0 it prints
   `host|owner|repo|number|type`, and `<PR_REF>` is
   `<host>/<owner>/<repo>#<number>` built from the fields.

2. Run the script on `<PR_REF>`, spelled as a bare name:

   ```bash
   sdlc-orchestrate-analysis <PR_REF>
   ```

3. **Exit 0** — print its stdout to the user unchanged. It is Markdown,
   and its "Missing sources" section is part of the report, not an
   error. Its "Generator tiers" section names the tier each round's
   generator ran at, round 0's seed included, as the `effort` its
   generate-stage `spawn` record carries.

4. **Non-zero exit** — the script produced no report. Show its stderr
   verbatim and stop; do not assemble a report from any other source.
