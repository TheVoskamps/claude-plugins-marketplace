---
name: pr-abandon
description: Abandon a GitHub pull request - close it without merging and delete its head branch on the remote.
---

# PR Abandon

Abandon a GitHub pull request: close it without merging, then delete
its head branch on the remote. No local branch is deleted or changed.

## Invocation

```text
/pr-abandon <PR>
```

- `<PR>` (required): the pull request, in any form
  `skills/lib/pr-reference.md` lists.

## Execution

Run the bundled script, spelled as a bare name:

```bash
pr-abandon <PR>
```

A merged PR is refused before anything is sent. Otherwise the script
closes the PR and re-reads it, then deletes the head branch and
re-reads the remote. A PR already closed is not closed again, and a
branch already gone is no failure, so the script is safe to run more
than once.

The head branch is kept, with the PR still closed, when it is the
repository's default branch, when it is in a fork, including one since
deleted, or when another open PR has it as its head.

## Output and exit status

- **Exit 0** — the PR is closed, and its head branch is gone or kept.
  Stdout is two lines; report them back. The first is one of:
  - `PR <PR> is now closed`
  - `PR <PR> is already closed`

  The second is one of:
  - `Deleted branch <branch> on <owner>/<repo>`
  - `Branch <branch> on <owner>/<repo> is already gone`
  - `Kept branch <branch>: it is the default branch`
  - `Kept branch <branch>: it is in the fork <owner>/<repo>`
  - `Kept branch <branch>: its fork by <owner> was deleted`, when
    GitHub reports no head repository; `<owner>` is the login of the
    fork's owner
  - `Kept branch <branch>: open PR <ref> uses it`, `<ref>` the first
    such PR's canonical reference, `<host>/<owner>/<repo>#<N>`
- **Exit 1** — a command the script ran failed, such as a `gh` call,
  and its own error is on stderr above the script's line. Surface it
  verbatim.
- **Exit 2** — a usage error; nothing was sent to GitHub.
- **Exit 3** — a change did not land: the re-read still shows the PR
  open, and no branch was deleted; or the head branch is still on the
  remote after the delete. Stderr says which; report it.
- **Exit 4** — the PR is merged. Stderr reads
  `PR <PR> is merged; a merged pull request is not abandoned.`, and
  nothing was sent that changes the PR or its branch.
