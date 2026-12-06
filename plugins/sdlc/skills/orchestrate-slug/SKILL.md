---
name: orchestrate-slug
description: "Print a Claude Code session name for one or more issues — a complete plain-English phrase drawn from their titles, followed by each issue as #N in the order given, the whole line at most 80 characters. Read-only."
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

3. Compose the name, a phrase that reads as normal English:
   - Sentence case: only the first word is capitalized.
   - Words separated by single spaces, with no punctuation.
   - An identifier keeps its own spelling, such as `sdlc` or
     `sdlc-config`; a hyphen inside one is part of the word, not
     punctuation. Drop the slash and colon around a command name, so
     `/sdlc:orchestrate-config` becomes `orchestrate-config`.
   - A complete phrase: it never ends on a word that needs another
     after it — a preposition, an article or a conjunction — and is
     never a title cut off at a word count.

   Which phrase:
   - **One issue:** the title, kept whole when the line in step 4 fits
     in 80 characters, so `Move sdlc config resolution into
     sdlc-config and add /sdlc:orchestrate-config` becomes
     `Move sdlc config resolution into sdlc-config and add
     orchestrate-config`. When it does not fit, reword it into a
     shorter complete phrase.
   - **Several issues:** a phrase you compose from the titles, naming
     the change surface the issues share. Choose it yourself; ask
     nothing.

4. Print one line, the issues in the order given, at most 80
   characters in total with the issue references counted:

   ```text
   <name> #<N1> #<N2> …
   ```

   The more issues there are, the shorter the phrase has to be.
