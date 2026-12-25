---
name: pr-abandon
description: Abandon an open GitHub pull request for a stated reason - delete its local and remote branch, return the issues it closes to Backlog unassigned with the reason in their bodies, comment the reason on the PR, and close it without merging.
---

# PR Abandon

Abandon an open pull request of the current repository, so that nothing
it leaves behind stops its issues from being worked again, and each issue
says what has to change.

## Invocation

```text
/pr-abandon <PR> --reason "<text>"
/pr-abandon <PR> --reason-file <path>
```

- `<PR>` (required): the pull request, in any form
  `skills/lib/pr-reference.md` lists.
- `--reason "<text>"` or `--reason-file <path>` (exactly one required):
  why the PR is abandoned, as Markdown. Write it for whoever works the
  issues next. Pass a reason holding backticks, `$` or several lines by
  file, so that the shell does not read it. When your caller gave no
  reason, ask for one rather than inventing it.

## Execution

Run the bundled script, spelled as a bare name, from inside the repo's
working tree:

```bash
pr-abandon <PR> --reason-file <path>
```

The script refuses a PR that is closed, merged, from a fork, or of
another repository, and one whose head is the default branch.
Otherwise, in this order, it:

1. reads the issues the PR closes, as `/pr-closing-issues` reports them;
2. detaches the worktree that has the head branch checked out, even when
   it is the one it runs in, and deletes the local branch if there is
   one, commits that were never pushed included;
3. for each issue, puts the reason's section at the top of its body, sets
   it to `Backlog` and removes its assignees;
4. posts the reason as a comment on the PR and re-reads the comment;
5. closes the PR and re-reads it;
6. deletes the branch on the remote and re-reads the remote.

The first command that fails ends the run. Until the PR is closed, the
script can be run again and finishes what is left. A run repeated after
the comment landed posts it again.

The section in an issue's body, with the reason as given:

```markdown
<!-- github-prs:pr-abandon-reason -->
## Abandoned

PR: #<N>

<reason>
<!-- /github-prs:pr-abandon-reason -->
```

It replaces a section an earlier run left, from the opening marker to the
closing one, and the rest of the body stays as it was.

## Output and exit status

- **Exit 0** — the PR is abandoned. Stdout is one line for each thing
  the script did; report them back:
  - `Detached the worktree <path> from branch <branch>`
  - `Deleted local branch <branch>`
  - `Put the reason in the body of issue #<N>`
  - `Set status on issue #<N> to Backlog.`, or, in a repository whose
    repo-config has a `github-project:` block with no status slot, a
    line saying there was nothing to do
  - `Removed the assignees of issue #<N>: <login>, <login>`
  - `Posted the reason on PR <PR>: <comment URL>`
  - `PR <PR> is now closed`
  - `Deleted branch <branch> on <owner>/<repo>`
- **Exit 1** — a command the script ran failed, and its own error is on
  stderr above the script's line. Surface it verbatim, with the stdout
  lines, which say what was already done. Setting an issue's status
  fails this way, with the PR still open, in a repository whose
  repo-config has no `github-project:` block.
- **Exit 2** — a usage error; nothing was changed. No reason, more than
  one, an empty one, and one that holds the closing marker line are each
  one; stderr says what the script needs.
- **Exit 3** — a change did not land: the comment on the PR is not the
  reason, the re-read still shows the PR open, or the branch is still on
  the remote after the delete. Stderr says which; report it.
- **Exit 4** — the PR is refused, and nothing was changed. Stderr says
  why; report it.

When stdout says the PR is closed and the exit is not 0, the branch on
the remote may still be there; nothing else is left, and another run
refuses the PR.
