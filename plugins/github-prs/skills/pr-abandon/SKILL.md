---
name: pr-abandon
description: Abandon an open GitHub pull request - delete its local and remote branch, return the issues it closes to Backlog unassigned, and close it without merging.
---

# PR Abandon

Abandon an open pull request of the current repository, so that nothing
it leaves behind stops its issues from being worked again.

## Invocation

```text
/pr-abandon <PR>
```

- `<PR>` (required): the pull request, in any form
  `skills/lib/pr-reference.md` lists.

## Execution

Run the bundled script, spelled as a bare name, from inside the repo's
working tree:

```bash
pr-abandon <PR>
```

The script refuses a PR that is closed, merged, from a fork, or of
another repository, and one whose head is the default branch.
Otherwise, in this order, it:

1. reads the issues the PR closes, as `/pr-closing-issues` reports them;
2. detaches the worktree that has the head branch checked out, even when
   it is the one it runs in, and deletes the local branch if there is
   one, commits that were never pushed included;
3. sets each issue to `Backlog` and removes its assignees;
4. closes the PR and re-reads it;
5. deletes the branch on the remote and re-reads the remote.

The first command that fails ends the run. Until the PR is closed, the
script can be run again and finishes what is left.

## Output and exit status

- **Exit 0** — the PR is abandoned. Stdout is one line for each thing
  the script did; report them back:
  - `Detached the worktree <path> from branch <branch>`
  - `Deleted local branch <branch>`
  - `Set status on issue #<N> to Backlog.`, or, in a repository whose
    repo-config has a `github-project:` block with no status slot, a
    line saying there was nothing to do
  - `Removed the assignees of issue #<N>: <login>, <login>`
  - `PR <PR> is now closed`
  - `Deleted branch <branch> on <owner>/<repo>`
- **Exit 1** — a command the script ran failed, and its own error is on
  stderr above the script's line. Surface it verbatim, with the stdout
  lines, which say what was already done. Setting an issue's status
  fails this way, with the PR still open, in a repository whose
  repo-config has no `github-project:` block.
- **Exit 2** — a usage error; nothing was changed.
- **Exit 3** — a change did not land: the re-read still shows the PR
  open, or the branch is still on the remote after the delete. Stderr
  says which; report it.
- **Exit 4** — the PR is refused, and nothing was changed. Stderr says
  why; report it.

When stdout says the PR is closed and the exit is not 0, the branch on
the remote may still be there; nothing else is left, and another run
refuses the PR.
