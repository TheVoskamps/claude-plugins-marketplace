---
name: pr-abandon
description: Abandon an open GitHub pull request - delete its branch locally and on the remote, move the issues it closes back to Backlog unassigned, and close it without merging.
---

# PR Abandon

Abandon an open GitHub pull request of the repository you are in,
together with the work it carries: its head branch goes, locally and on
the remote, and the issues its body closes go back to the backlog.

## Invocation

```text
/pr-abandon <PR>
```

- `<PR>` (required): the pull request, in any form
  `skills/lib/pr-reference.md` lists.

## Execution

Run the bundled script, spelled as a bare name, from inside a checkout
of the PR's repository:

```bash
pr-abandon <PR>
```

A run the script refuses, per exit 4 below, is refused before anything
changes. Otherwise the script reads the set of issues the PR closes, as
`/pr-closing-issues` reports it, then runs these steps in order:

1. **Delete the local branch** named like the PR's head branch, commits
   that were never pushed included. It is released first: the checkout
   the script runs in is switched to the default branch when it has the
   branch checked out, and every other worktree that has it checked out
   gets its `HEAD` detached, its files left as they are. A default branch
   that is not a local branch is first created from `origin`'s.
2. **Reset the issues**: set each one's status to `Backlog`, and remove
   every assignee.
3. **Close the PR**, and re-read it.
4. **Delete the head branch on the remote**, and re-read that. It is
   deleted even when another open PR uses it.

A failure before the close lands leaves the PR open: fix what stderr
names and run the script again, which finishes the job, since a local
branch already gone and an issue already reset are no failure. Once the
PR is closed a second run is refused, so when step 4 fails, the remote
branch is left to delete by hand.

## Output and exit status

- **Exit 0** — the PR is abandoned. Stdout is these lines, in this
  order; report them back:
  - for each checkout released, `Switched <path> to <default branch>` or
    `Detached <path> from <branch>`, whose `<path>` reads
    `the main worktree of the repository whose git directory is <dir>`
    when the script cannot tell that worktree's path
  - `Deleted local branch <branch>`, or
    `Local branch <branch> is already gone`
  - for each issue, `Reset issue #<N>: status <status>, assignees removed`,
    `<status>` being `Backlog` as the repo-config spells it
  - `PR <PR> is now closed`
  - `Deleted branch <branch> on <owner>/<repo>`, or
    `Branch <branch> on <owner>/<repo> is already gone`
- **Exit 1** — a command the script ran failed, such as a `gh` or `git`
  call or an `issues` script, and its own error is on stderr above the
  script's line. Surface it verbatim. Stdout holds the lines of the
  steps that finished.
- **Exit 2** — a usage error; nothing was sent to GitHub.
- **Exit 3** — a change did not land: the re-read still shows the PR
  open, or the head branch is still on the remote after the delete.
  Stderr says which; report it.
- **Exit 4** — the run is refused, and no PR, branch or issue changed.
  Stderr names the reason; report it. The reasons:
  - the PR is merged, already closed, from a fork, in a repository other
    than the current one, or has the default branch as its head
  - the repository has no `.issues/repo-config.md`, that file configures
    no `status` slot, or the slot has no `Backlog` option; from a
    checkout of the head branch, the file is the one the switch to the
    default branch leaves
  - the script runs in a checkout of the head branch whose
    `.issues/repo-config.md` differs from the default branch's, and that
    file has an uncommitted change, or is left out by a sparse checkout
    that holds no untracked copy of the default branch's
  - the script runs in a checkout of the head branch while another
    worktree has the default branch checked out; stderr names that
    worktree, and running the script from there works
  - the script runs in a checkout of the head branch, and the default
    branch is neither a local branch nor a remote-tracking branch of
    `origin`; stderr gives the command that fetches it
  - a rebase or a bisect of the head branch is unfinished in a worktree,
    which stderr names
  - the PR's body has a closing line whose number, which stderr names,
    is not an issue

On exit 1 or 3 from step 4, stderr ends by saying that the remote branch
is all that is left to delete.
