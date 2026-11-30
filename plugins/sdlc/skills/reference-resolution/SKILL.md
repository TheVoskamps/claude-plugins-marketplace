---
name: reference-resolution
description: The rule for an issue or PR reference an sdlc skill or agent receives — resolved once with github-ref item, its operand quoted, and named by the canonical reference or the number field in every command after — with the fields github-ref prints and what a failed resolve reports. Preloaded into the sdlc agents that receive a reference via their skills frontmatter, and invoked by name from the sdlc skills that do; not invoked from the user's slash menu.
user-invocable: false
---

# Reference Resolution

A brief, a spawn prompt or a skill's arguments name an issue or a PR as
`#N`, or in another form `github-ref item` accepts. Resolve each one
once, before any command names it, with its operand in single quotes:

```bash
github-ref item --type <issue|pr> [--in <host>/<owner>/<repo>] '<reference>'
```

Unquoted, the `#` of `#N` starts a shell comment, which drops the
reference and every argument after it from the command.

On exit 0 it prints one line, `host|owner|repo|number|type`. Every
command after names the item by one of two values built from those
fields, never by the reference as it was received:

- the **canonical reference**, `<host>/<owner>/<repo>#<number>`, which
  an sdlc file spells `<PR_REF>` for a PR and `<ISSUE_REF>` for an
  issue;
- the **number field**, `<number>` alone.

## A failed resolve

On a non-zero exit, nothing after it runs. Stop, asking nothing, and
make this the whole report of the run:

```text
Unresolved reference: <the command, as run> exited <n>
<its stderr, verbatim>
```

It stands in place of every outcome the agent's or skill's own report
lists, and carries nothing else that report names: no command ran on
the item, so there is nothing else to report.

The report is an escalation, never a terminal outcome and never a run
still in progress. Whoever spawned or invoked the run that stopped runs
nothing more on the item, and, when it reports to a spawner of its own,
returns that report verbatim as its own whole report, naming the agent
or skill that stopped beside it. A run with no spawner to report to
puts the report to the human.
