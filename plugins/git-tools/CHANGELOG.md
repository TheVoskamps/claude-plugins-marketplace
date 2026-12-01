# git-tools changelog

## 0.12.4 — 2026-11-30

`git-default-branch` now reads the default-branch setting of `origin`'s
repository, on `origin`'s own host. It asked `gh` with no repository
named, so on a GitHub Enterprise checkout, or in a fork whose `gh`
default repository is another remote's, it could print another
repository's default branch.

The read goes through `github-repo-view`, so the plugin now depends on
the `github-tools` plugin. Any failure of that read, `github-repo-view`
being absent from `PATH` included, still falls back to the branch
`origin`'s `HEAD` symref points at. When neither names a branch, the
error line names `github-repo-view` where it named `gh repo view`.

## 0.12.3 — 2026-11-30

A worktree removed during the holder search no longer aborts
`git-branch-sync`. `checkout` and `reclaim` list the clone's worktrees
and then read each one, and a worktree another session removed in
between made the read fail and the whole command exit 1. Such a
worktree now counts as holding no branch, and is never named as the
holder. A read that fails while the worktree's directory is still there
exits 1 as before, relaying git's error.

## 0.12.2 — 2026-11-25

`git-branch-sync abort` and `continue` now exit 1, naming the failed
command, when git cannot report where its rebase state lives. They
exited 6, "no rebase is in progress", which a caller would read as
nothing left to abort or continue.

The README is now a user manual: it no longer carries the rules for
changing the plugin, the scripts' internals or the test catalogues.

## 0.12.1 — 2026-11-23

Internal only: agents no longer read this plugin's READMEs. The rule
for editing the plugin loads from its own `CLAUDE.md`:
`git-branch-create` encodes the issue set in the branch name,
`git-issues-from-branch` is its inverse, and other plugins depend on
that encoding. No script or skill changes.

## 0.12.0 — 2026-11-16

A branch left held by a worktree whose agent ended without `release`
can now be reclaimed, and `git-branch-sync checkout` says when a branch
is held.

- `checkout` exits 13 when another worktree has the branch checked out
  or is rebasing it, naming that worktree's path. Nothing is checked
  out or recorded.
- New `reclaim [--holder-ended] [--exclude <pathspec>]… <branch>`
  detaches the holder's HEAD, deletes the local branch and its recorded
  tip, and prints the holder's path, or nothing when no worktree held
  the branch. It removes no worktree and no lock.
- `reclaim` exits 14, changing nothing, when the holder is mid-rebase,
  has uncommitted changes outside the paths `--exclude` matches, or the
  local branch has commits `origin` lacks. `--holder-ended` does not
  override this.
- `reclaim` exits 15, changing nothing, when the holder's harness lock
  names a running process with a matching start time. `--holder-ended`
  overrides it. The start time is read in UTC, as the harness writes
  it. No lock, another kind of lock, or a PID that is gone or started
  at another time does not refuse.
- A holder whose directory is gone, or whose `.git` is missing or names
  a gitdir that is gone, is released through its administrative
  directory. It is never read as dirty, and one left mid-rebase is
  still refused with 14.
- Finding the holder works whether git wrote its `gitdir` file absolute
  or, under `worktree.useRelativePaths`, relative.

## 0.11.0 — 2026-10-18

Adds the `git-default-branch` executable, which prints the repo's default
branch for a script that must never remove it. It asks GitHub's setting
through `gh` first and falls back to the `origin/HEAD` symref, exiting
non-zero when neither names a branch. It has no skill of its own.

## 0.10.0 — 2026-10-12

Adds `/git-branch-sync`, the fixed git steps around work on an existing
branch, with one exit-status contract. The sequences arrive from `sdlc`'s
agents, which spelled them out for the model to run.

- `checkout` is fast-forward only and records the remote tip it saw. A
  diverged local branch is refused with nothing reset.
- `rebase`, `continue` and `abort` handle a rebase without ever opening
  an editor. A stop exits with the conflicted paths on stdout, and
  resolving them stays with the caller. `continue` keeps the commit's
  message and author, and skips a commit the resolution leaves empty.
- `push` decides against the recorded tip, so a commit another writer
  pushed after the checkout is refused rather than replaced. It refuses
  a branch behind that tip, or one with no tip recorded. It confirms the
  push against the remote and checks the tree is clean, skipping paths
  given with `--exclude`. It never uses `--force`.
- `release` drops the local branch and its record, discarding whatever
  the branch still holds.

## 0.9.0 — 2026-10-11

The branch-name grammar and the claimed-list reconciliation now live in
one tested script, `git-issue-branch`, behind `/git-branch-create` and
`/git-issues-from-branch`. `encode` prints a branch's name and `decode`
reads its issues and slug back. This plugin is now the grammar's only
statement: `sdlc`, `github-prs` and `issues` stop restating it.

- Issue arguments are `N` or `#N`, space-separated. A comma-separated
  list, a cross-repository reference and an issue URL are rejected.
- Creating a branch requires every issue to exist and be open.
- The branch prefix comes from the `issues` plugin's
  `issue-branch-prefix`, and the skill no longer asks for its value.
- Reading a branch back needs no config and accepts any leading prefix
  segment, so a branch with another user's prefix still decodes.

## 0.8.0 — 2026-10-08

Adds `/git-range`, which fetches `origin`, confirms a branch still
points at the head you read, and prints that head's merge base and its
own commits since a previous head. A commit the base gained is never
reported as the branch's own, even after a rebase, and a moved head
exits distinctly so the caller can re-read. It takes over the git
sequence `sdlc`'s reviewer spelled out by hand.

## 0.7.0 — 2026-09-28

`/git-branch-create` reads an issue's title through `/issues:issue-view`
rather than its own `gh` call, so the plugin now depends on the `issues`
plugin.

## 0.6.0 — 2026-09-27

`/git-cleanup-branches-and-worktrees` is gone: it moved to the `sdlc`
plugin as `/sdlc:cleanup-interim-work`, which also covers scratch
directories and session scratchpads and asks before removing anything.
This plugin no longer makes any pull-request call.

## 0.5.2 — 2026-09-19

Documentation only: the plugin gains a README.

## 0.5.1 — 2026-09-11

Internal only: skill text no longer cites documents outside the plugin.

## 0.5.0 — 2026-09-04

`/git-cleanup-branches-and-worktrees` also removes worktrees directly
under `.claude/worktrees/` left at a detached HEAD, which is how an
agent leaves its worktree behind, so a run's worktrees are now
reclaimed. One counts as pushed only when its commit is reachable from a
remote-tracking ref, and the existing gates on uncommitted changes and
locks still apply. Nested worktrees stay for a human to inspect.

## 0.4.0 — 2026-08-24

The branch skills read `.issues/repo-config.md` instead of
`.claude/rules/repo-config.md`. There is no fallback: a repo that has not
moved its file gets the abort naming `/repo-config`.

## 0.3.2 — 2026-08-20

Internal only: skill text names the renamed PR reviewer.

## 0.3.1 — 2026-08-11

Internal only: skill text names the new review pipeline and drops a
reference to a rules file outside the plugin.

## 0.3.0 — 2026-08-03

Adds batches: several issues worked on one branch and delivered as one
PR.

- `/git-branch-create` takes several issues in implementation order and
  names the branch `issue-<N1>-<N2>-…-<slug>`. A batch supplies its own
  slug. A single issue behaves as before.
- It rejects a slug that starts with a digit or is not kebab-case, and a
  branch name over 100 characters.
- New `/git-issues-from-branch` recovers the ordered issue set and slug
  from a branch name. Given a claimed issue list, it reports what
  resolves, what falls outside the branch's set and what went unclaimed.

## 0.2.0 — 2026-07-16

`/git-branch-create` arrives from the retired `gh` plugin, where it was
`branch-create`; invoke it as `/git-tools:git-branch-create`.

It creates the branch for an issue, named `issue-<N>-<slug>` with the
slug derived from the issue title and an optional configured prefix. It
reads the source branch and prefix mode from the repo-config, and roots
the branch explicitly at the fetched source branch rather than wherever
the worktree happens to be.

## 0.1.0 — 2026-06-22

The plugin at the start of this history:

- `/git-cleanup-branches-and-worktrees` cleans up merged branches and
  stale worktrees.
- `/test-generate` generates unit tests.
