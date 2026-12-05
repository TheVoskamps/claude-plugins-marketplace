---
name: orchestrate-slug
description: "Print a Claude Code session name for one or more issues — a kebab-case slug of at most five words drawn from their titles, followed by each issue as #N in the order given. Read-only."
---

# Orchestrate Slug

Print one session name for the issues given, and nothing else. This
skill only reads: it writes no file and changes no issue, branch or PR.

## Invocation

```text
/sdlc:orchestrate-slug <issue>…
```

One or more issues, space-separated, each `N` or `#N`, used in the
order given. This skill acts only on the repository Claude Code runs
in, so it refuses every longer form — `repo#N`, `owner/repo#N`,
`host/owner/repo#N`, a URL: say that it takes an issue only as `N` or
`#N`, print no session name, and stop before resolving anything. If
`$ARGUMENTS` carries no issue, ask for them before proceeding.

## Process

1. Resolve each issue per the `sdlc:reference-resolution` skill,
   invoking it first, with:

   ```bash
   github-ref item --type issue '<issue>'
   ```

   `<N>` below is its number field. On a non-zero exit, relay its
   stderr verbatim, print no session name, and stop.

2. Read each issue's title from the first line of:

   ```text
   /issues:issue-view <N>
   ```

   The title is the text after `#<N>` and before the trailing
   `(<state>)`. On a non-zero exit, relay its stderr verbatim, print no
   session name, and stop.

3. Compose the slug, kebab-case and at most five words:
   - **One issue:** the title lowercased and made kebab-case — for
     example `Orchestrator manages PR draft/ready state` becomes
     `orchestrator-manages-pr-draft-ready`.
   - **Several issues:** a compound slug you compose from the titles,
     naming the change surface the issues share. Choose it yourself;
     ask nothing.

4. Print one line, the issues in the order given:

   ```text
   <slug> #<N1> #<N2> …
   ```
