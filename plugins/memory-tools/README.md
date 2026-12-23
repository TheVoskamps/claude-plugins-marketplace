# memory-tools

Records every memory Claude Code writes with `Write`, outside any
repository, refuses the write itself, and grades the records on request
without changing anything.

## Why you would want it

Left to itself, Claude Code puts memory where it is loaded unreviewed
and is easy to lose:

- **Nothing grades a memory before it is used.** Claude Code loads a
  memory file into every later session of its project, whether or not
  anyone has judged it worth keeping.
- **An agent's memory can die with its worktree.** An agent that runs
  under `isolation: worktree` has its `.claude/agent-memory/` inside a
  throwaway worktree. Unless something carries the entry out before
  the worktree is removed, it is gone.
- **Nothing collects auto memory.** The main session's own memory sits
  under the config directory, per project, where no review ever sees
  it.
- **Curating memory in place is destructive.** A pass that deletes
  entries and moves others into `CLAUDE.md` acts on its own judgment,
  and its edits reach a branch without a review round.

The plugin separates the two halves. A hook records each memory the
moment Claude Code tries to write it, then refuses the write, so the
record is the only copy and no memory file is created ungraded. A skill
reads the records and reports what each memory is worth; acting on the
report is yours.

## What you need first

- `jq` on `PATH`. Without it the hook does nothing, so memory writes
  land unrecorded.
- `git` on `PATH`, and a session whose working directory is in a
  repository with an `origin` remote. Records are filed by repository,
  and a memory `Write` with no `origin` to file it under is refused
  without a record.
- Memory turned on in your Claude Code settings. With it off, nothing
  writes a memory file, so the hook has nothing to record.
- The `cc-tools` plugin, which is installed and enabled with this one.

## What gets recorded and refused

The hook, `memory-capture.sh`, runs on `PreToolUse` before every
`Write` and `Edit` call, and acts only when the call's target lies in a
memory directory:

- **A `Write` to a memory file is recorded and then refused.** The
  record holds the text the call carried.
- **An `Edit` of a memory file is refused and not recorded.** An `Edit`
  carries a change and not the memory, so there is nothing whole to
  record; a memory is recorded when it is written whole with `Write`.
- **The hook never refuses a write outside memory.** A `Write` or
  `Edit` of any other file goes ahead as if the plugin were not
  installed.

Every refusal gives Claude a reason. After a recorded `Write` it gives
the record's path and says the memory file is not to be written by any
other means.

`<config>` is `CLAUDE_CONFIG_DIR` when that is set and not empty, and
`~/.claude` otherwise. The memory directories are:

| Kind | Directory | Whose memory |
| --- | --- | --- |
| `agent-user` | `<config>/agent-memory/<agent>/` | An agent declaring `memory: user` |
| `auto` | `<config>/projects/<project>/memory/`, or your `autoMemoryDirectory` | The main session's auto memory |
| `agent-local` | `<dir>/.claude/agent-memory-local/<agent>/` | An agent declaring `memory: local` |
| `agent-project` | `<dir>/.claude/agent-memory/<agent>/` | An agent declaring `memory: project` |

A path is matched against the kinds in that order and takes the first
that fits, so a file under `~/.claude/agent-memory/` is `agent-user`
although it also has the `agent-project` shape.

`autoMemoryDirectory` is read from `.claude/settings.local.json` and
`.claude/settings.json` in the session's working directory, then from
`<config>/settings.json`. The first file that sets it wins, and a
leading `~` is expanded. A value set only through `--settings` or a
policy file is not seen, so auto memory redirected that way is neither
recorded nor refused.

A `Write` to a memory file is refused without a record when:

- the call's working directory is not an absolute path;
- the call's `tool_use_id` is empty or holds a character other than a
  letter, a digit, `_` or `-`;
- the call's `content` is not a string;
- no `origin` remote of the working directory can be read, or its URL
  does not reduce to a host, an owner and a repository made of letters,
  digits, `.`, `_` and `-`;
- the state directory is not an absolute path or cannot be created, or
  the record cannot be written in it.

The reason then names the fault and says the memory was not recorded.

## Where records land

Each recorded `Write` is one YAML file:

```text
${XDG_STATE_HOME:-$HOME/.local/state}/memory-tools/<host>/<owner>/<repo>/<stamp>-<tool-use-id>.yml
```

`<host>/<owner>/<repo>` comes from the `origin` URL of the session's
working directory, for every kind of memory. Records are therefore
filed by repository and not by checkout: a memory written from a
worktree is filed with its repository's and outlives the worktree.

An SSH URL's host is folded as `github-ref` folds it: it is the
hostname `ssh -G` reports, with `ssh.github.com` as `github.com`, and
the host as written when `ssh` is missing or reports none. A
repository reached through an SSH alias and the same one reached over
HTTPS therefore share a directory.

`<stamp>` is the UTC capture time as `YYYYMMDDTHHMMSSZ`, so a directory
listing is in capture order.

A record holds these keys, in this order:

```yaml
kind: agent-project
source-path: /abs/path/to/the/memory/file
tool: Write
session-id: "0b1c2d3e"
captured-at: "2026-11-26T05:14:25Z"
content: "the whole text the refused Write carried"
```

- `source-path` is the path the `Write` named. The write was refused,
  so no file there holds the memory.
- `content` is the text the refused `Write` carried. It is always a
  double-quoted scalar with JSON string escapes, so a YAML parser reads
  back exactly what was captured, whatever its whitespace, line endings
  or control characters.

Every recorded `Write` is a record of its own, so a memory written five
times has five records and its history can be read off them. Nothing
prunes the directory. Records hold your memories verbatim; delete the
files yourself when you no longer want them.

## Grading what was captured

```text
/memory-tools:memory-grade [<checkout-path>]
```

`<checkout-path>` is a local checkout of the repository whose memories
you want graded, and the current directory when omitted. The skill
finds the repository's records through the checkout's `origin`, reads
them all, and judges each memory against the code and rules in that
checkout. For an SSH `origin` it reads the directory under the folded
host and the one under the host as written, where a record captured
before the fold was filed.

A memory is one `source-path`. Only its latest record is graded, and
the report says how many records it has. The record's `content` is what
is graded: no file at `source-path` holds a graded memory.

Each memory gets exactly one grade:

- **Delete** — it restates what the code or a rule already says, names
  a document or another repository as the source of truth, narrates
  finished work, or duplicates another memory. The report names which,
  with the check that shows it: the file and lines, the quoted text, or
  the memory it duplicates. A delete the skill cannot substantiate is
  not graded delete.
- **Durable** — a deliberate choice in the repository's own code that
  the code cannot state about itself.
- **No code home** — a preference, a workflow correction or a tooling
  gotcha about something outside the repository's code.

A durable or no-code-home memory comes with the file it would land in —
the nearest `CLAUDE.md` governing the code it is about, else an
on-demand `docs/rules/*.md`, else the root `CLAUDE.md`, and never a
README — and the constraint worded as it would be written there.

With no records for the repository, the skill says so and names the
directories it looked in.

## What it deliberately does not do

- **The grade is never applied.** The skill writes, deletes, moves and
  commits nothing, in the checkout or among the records. Moving a
  durable memory into `CLAUDE.md` and deleting a stale one are edits
  you make, or hand to a reviewed change.
- **It does not touch memory files that already exist.** A file written
  before the plugin was enabled has no record and stays where it is.
- **It does not see a memory file written by other means.** Only
  `Write` and `Edit` calls reach the hook; a memory file written by a
  shell command is neither recorded nor refused.
- **It does not turn memory on.** Whether agents and the main session
  write memory at all is your Claude Code configuration.
