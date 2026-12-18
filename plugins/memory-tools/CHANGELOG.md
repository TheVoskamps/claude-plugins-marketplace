# memory-tools changelog

## 0.1.2 — 2026-12-18

Nothing the plugin does changed. `github-ref` now fails where `ssh`
is missing, fails or reports no hostname for an SSH `origin`, while the
capture hook goes on filing the record under the host as written, so
a comment in the hook and the README no longer say the two fold a host
alike in that case.

## 0.1.1 — 2026-12-09

A capture's host is now folded as `github-ref` folds it. For an SSH
`origin`, the host a record is filed under is the hostname `ssh -G`
reports, with `ssh.github.com` as `github.com`. A repository reached
through an SSH alias, through `ssh.github.com` or over HTTPS therefore
has one record directory, where each spelling of the host had its own.

`/memory-tools:memory-grade` reads the directory under the folded host
and the one under the host as written, so records captured before this
version are still graded. It also reads `origin` both as git reports
it and as the config holds it, which differ when an `insteadOf`
rewrites the URL.

## 0.1.0 — 2026-11-27

The plugin is new. It keeps a copy of every memory Claude Code writes,
outside any repository, and grades those copies without changing
anything.

- A `PostToolUse` hook records each successful `Write` or `Edit` into a
  memory directory: an agent's project, local or user memory, and the
  main session's auto memory, an `autoMemoryDirectory` set in a
  settings file included. It follows `CLAUDE_CONFIG_DIR`.
- Each recorded call is one YAML file under
  `${XDG_STATE_HOME:-$HOME/.local/state}/memory-tools/<host>/<owner>/<repo>/`,
  filed by the repository's `origin`, so a memory written in a worktree
  outlives it. A record holds the memory's kind, its path, the tool,
  the session, the branch, the capture time and the file's whole text
  after the call.
- The hook only observes. It prints nothing, never blocks a tool call
  and exits 0 on every input. A write with no `origin` to file it under
  is not recorded.
- `/memory-tools:memory-grade [<checkout-path>]` grades the latest
  record of each memory captured for a checkout's repository as delete,
  durable or no code home. A delete comes with the check that shows it;
  the other two come with the file the memory would land in and the
  constraint as it would be written there. The skill writes, deletes
  and commits nothing.

It needs `jq` and `git` on `PATH`, memory turned on in Claude Code, and
the `cc-tools` plugin, which is installed and enabled with this one.
