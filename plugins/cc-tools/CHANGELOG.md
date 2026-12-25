# cc-tools changelog

## 0.21.0 — 2026-12-25

`cr` puts the session's modality at the front of its name, so design,
groom and run sessions can be told apart in the prompt box, the
`/resume` picker and the terminal title:

- `--orchestrate` names the session `[Run] <name>`.
- `--orchestrate-groom` names it `[Groom] <name>`.
- `--design` with neither of those names it `[Design] <name>`. With an
  orchestrate flag, that flag's prefix wins, and the session still gets
  the design arguments and settings.
- A launch with none of these is named as before.

The prefix comes ahead of the whole name, the `--name-prefix` text
included: `cr --name-prefix wip --orchestrate-groom 7` names the
session `[Groom] wip: <slug-line> <repo>`. The debug log takes that
name, so the logs of such sessions have new file names.

In a modality, `cr` also puts the prefix in front of a session name you
pass to `claude` or keep in `cr-design-args`, spelled `--name <text>`,
`--name=<text>`, `-n <text>` or `-n<text>`, and adds nothing else to
it: `cr --orchestrate 7 --name foo` names the session `[Run] foo`. The
debug log keeps the name `cr` composes. A `--name` or `-n` with nothing
after it, and everything after a bare `--`, reaches `claude` as typed.

The `claude -p` run that names a session for an issue flag keeps the
name `cr naming <issues> <repo>`, with no prefix.

## 0.20.0 — 2026-12-23

`cr --orchestrate-ready` is now `cr --orchestrate-groom`, following the
rename of the `sdlc` skill it starts. `cr --orchestrate-groom <issue>…`
names the session as before and starts it with
`/sdlc:orchestrate-groom <issue>…` as its first prompt.

The old flag has no alias. `cr` no longer knows `--orchestrate-ready`,
so it passes it to `claude` like any other flag it does not know, and
does not name the session after the issues.

The new flag needs an `sdlc` plugin that has `/sdlc:orchestrate-groom`,
which is 0.124.0 or later.

## 0.19.0 — 2026-12-20

`cr` takes `--remote-work rc|slack|none`, which chooses how a session
can be worked remotely. Until now every session got Claude Code's
remote control.

- `--remote-work rc`, like a launch without the flag, passes
  `--remote-control` to `claude`.
- `--remote-work slack` launches the session for the
  `slack-remote-control` plugin instead: `cr` passes
  `--dangerously-load-development-channels plugin:slack-remote-control@thevoskamps-remote-work`
  and sets `SLACK_REMOTE_CONTROL=1` for the session. It checks nothing
  about the plugin or Slack, so the session launches also where Slack
  cannot work; Claude Code names a missing plugin at startup, and the
  session says any other reason. Claude Code shows a "Development
  channels warning" at each such launch, which you have to accept.
- `--remote-work none` launches with no remote control.

`cr` refuses a value other than those, `--remote-work` with no value,
a second `--remote-work` and `--remote-work=<value>`.

## 0.18.0 — 2026-12-19

`cr` can load plugins from unmerged pull requests, branches, tags and
commits over the installed ones. It also checks more before it
launches, and refuses several launches it used to make.

Plugin overrides:

- Each account has an override set, a folder of plugins under
  `${XDG_STATE_HOME:-~/.local/state}/cc-tools/plugin-overrides/<account>/`,
  with `default` as the account of a launch without `--as`. `cr` hands
  it to `claude` in `CLAUDE_CODE_PLUGIN_DIRS`, and a plugin in it takes
  precedence over the installed plugin of the same name.
- `cr-plugin-override` is new, with `add`, `clear`, `list` and `prune`
  subcommands and a skill for each: `/cc-tools:cr-plugin-override-add`,
  `-clear`, `-list` and `-prune`. `add` takes a pull request, an issue
  that one open pull request closes, or a branch, tag or commit of the
  current checkout, and overrides every plugin that source touches.
  Sources are fetched into a cache repository of the account's, never
  into your checkout.
- Before each launch `cr` prunes the set, clearing an override whose
  pull request is merged or closed or whose commit is on the default
  branch, prints the overrides it will load, and waits for Enter.
- `cr --plugin-overrides` and `cr --no-plugin-overrides` turn loading
  on or off for one launch. The new config keys `cr-plugin-overrides`
  and `cr-plugin-overrides-confirm`, both `true` when absent, turn
  loading and the wait for Enter off otherwise.
- With `cc-tools` itself overridden, `cr` runs that override's
  launcher, and a session deploys that override's resolver to
  `~/.local/bin/cr` until a session without it restores the installed
  one.
- An override uses a Claude Code data folder of its own, and a plugin
  that managed settings force on or off cannot be overridden.

`default` is now a reserved account name, as `backup` is: `--as default`
is refused, and `~/.claude.default` is never listed or linked as an
account.

Launches `cr` now refuses, each with a message naming the cause:

- One started with `CLAUDE_CONFIG_DIR` set in the environment, which
  `cr` used to run in. Name the account with `--as` instead.
- One started with `CLAUDE_CODE_PLUGIN_DIRS` set.
- One started with `GH_TOKEN` or `GITHUB_TOKEN` set, without `--as` or
  for an account with no GitHub token of its own. `cr` used to hand an
  inherited `GH_TOKEN` to the session. An account with its own token
  still launches, on that token.
- One in a checkout whose `origin` is on `github.com` or `*.ghe.com`
  and cannot be resolved, which used to launch without the owner and
  repo settings layers. An `origin` on any other host still does.
- One where git's check for a repository fails for any reason but
  there being none. `cr` used to treat every failure as no repository
  and run `git init`.
- One with a malformed `config.yml`, a `schema-version` that is absent,
  not an integer or below 1, or a `cr-plugin-overrides` or
  `cr-plugin-overrides-confirm` that is not a boolean. `cr` now reads
  the file on every launch, where it read it under `--design` only.
- One whose prune fails, such as when GitHub cannot be reached.
  `--no-plugin-overrides` launches without the set.
- One without mikefarah `yq` v4 or higher or without macOS's `security`
  on `PATH`, whatever the flags. `cr` used to need `yq` under
  `--design` only, and `security` only for an account with a token.
- One on a Claude Code older than 2.1.280.

`cr` and the resolver each check all their prerequisites together
before any other work, and name every one missing in one line.

## 0.17.1 — 2026-12-09

Documentation only; `cr` behaves as before. The README now gives the
reason `cr`'s merged settings file is keyed on the launch: a later
launch that read it would act on a wrong value.

## 0.17.0 — 2026-12-05

`cr` gains a design mode, and can name a session after the issues it
is for and start `/sdlc:orchestrate` on them. A launch with none of the
new flags is exactly as before.

- `cr --design` adds the `claude` arguments held by the new
  `cr-design-args` key of
  `${XDG_CONFIG_HOME:-~/.config}/cc-tools/config.yml`, a string written
  as you would type the arguments in a shell. With no file or no key
  it is
  `--effort medium --settings '{"autoCompactEnabled": false, "idleCompaction": false}'`.
  The string is split by shell quoting rules with nothing expanded or
  run. A `--settings` value in it, a JSON object inline or the path of
  a file holding one, is merged as the last settings layer rather than
  passed on; every other argument reaches `claude` after `cr`'s own
  and before yours.
- `--design` needs mikefarah `yq` v4 or higher, and `cr` refuses
  without it. It also refuses a config it cannot read or parse, a
  `schema-version` that is absent, not an integer or below 1, a
  `cr-design-args` that is not a string or has an unbalanced quote,
  and a `--settings` in it with no value or one that is neither form.
  Without `--design`, `cr` reads no config and runs no `yq`. `cr`
  never writes the config.
- `cr --issues <issue>…` names the session after the issues, each `N`
  or `#N`: `<slug-line> <repo>`, where `<slug-line>` is what
  `/sdlc:orchestrate-slug` prints for them. `--name-prefix <text>`
  makes that `<text>: <slug-line> <repo>`.
- `cr --orchestrate <issue>…` and `cr --orchestrate-ready <issue>…`
  name the session the same way and start it with
  `/sdlc:orchestrate <issue>…` or `/sdlc:orchestrate-ready <issue>…`
  as its first prompt. `--design` combines with all of the issue flags.
- The name comes from a headless `claude -p` run before the session
  launches, at the repo root and under the `--as` account. It is saved
  as `cr naming <issues> <repo>`, each issue as `#N`, so it appears in
  `/resume`.
- Any result of that run that is not empty names the session; `cr`
  checks nothing about its content. `cr` refuses, launching nothing,
  when the run exits non-zero, reports an error, prints output `cr`
  cannot read, or returns an empty result, quoting the run's stderr.
  There is no fallback name.
- The issue flags need the `sdlc` plugin enabled, for the account
  under `--as`. cc-tools does not install it, and `cr` does not check
  for it.
- `cr` refuses a second `--design` or `--name-prefix`,
  `--name-prefix=<text>`, an empty `--name-prefix`, `--name-prefix`
  without an issue flag, an issue flag with no issue, an issue that is
  not `N` or `#N`, and a second issue flag.
- `--as` is found wherever it stands among `--cr-strict`, `--design`
  and `--name-prefix <text>`.

## 0.16.0 — 2026-12-01

An account can now hold a GitHub token of its own, so a session
launched with `cr --as <name>` acts on `github.com` as that account's
GitHub user rather than as whichever `gh` login is active machine-wide.
It is optional and macOS only: an account without a token launches
exactly as before.

- `cr-account-links gh-login <name>` is new. It creates a keychain at
  `~/.claude.<name>/gh/<name>.keychain-db`, for which macOS asks you
  for a password, runs GitHub's device flow for the scopes `repo`,
  `read:org` and `project`, stores the token in that keychain and
  prints the GitHub login it belongs to. Approve the code signed in as
  the GitHub user the account should act as. It needs `curl`, `jq` and
  `security`, and neither `yq` nor the whitelist.
- `gh-login` exits 1 when the device flow ends in an error, storing
  nothing, and when the token cannot be stored, a repeat login whose
  replacement fails and leaves the old token included.
- `cr --as <name>` exports that token as `GH_TOKEN`, replacing an
  inherited one, when the account has the keychain. `gh` and its git
  credential helper use it ahead of the machine's active login. When
  the keychain is there and no token can be read from it, `cr` exits 1
  without launching, naming the `gh-login` command to run.
- `cr-account-links list`, and so `/cc-tools:cr-account-list`, ends
  each account's block with a `gh present` or `gh missing` line naming
  the account's keychain path.
- Deleting `~/.claude.<name>/gh/` returns the account to the machine's
  active `gh` login. The token is revoked in the GitHub user's
  settings, under the GitHub CLI authorization.

## 0.15.0 — 2026-11-29

`cr` now needs the new `github-tools` plugin, which cc-tools depends on
and which is installed and enabled with it. `cr` no longer works out
the repo's host, owner and name itself: it runs `github-tools`'
`github-ref origin`, the same lookup the `issues`, `github-prs` and
`sdlc` plugins now use, so all of them agree on which repository a
checkout is.

- On every launch, before it resolves anything, `cr` finds
  `github-ref` through `claude plugin list --json`. When the list
  cannot be read, or names no enabled `github-tools`, `cr` exits 1
  without launching and says that cc-tools needs the plugin installed
  and enabled. That holds inside a repo with an `origin`, inside one
  with none, and outside any repo. `cr` does not fall back to the
  `local` identity, which would drop the owner and repo settings layers
  without saying so.
- The session name, the settings layers and the state directory are as
  before, an ssh config alias and `ssh.github.com` still resolving to
  the host they reach.
- The "cannot split" refusal is gone. A repository URL that does not
  begin `https://`, or that, one trailing `/` set aside, holds fewer
  than two `/` after it, is refused with the "is not a valid host,
  owner or repo name" message instead, naming the whole URL as the
  invalid part. `https://host/owner/` is such a URL, where it used to
  be refused for an empty repo name.
- A repository URL ending in one `/` after its repo name is now
  accepted, where it used to be refused for that name.
- A host, an owner and a repo name are each checked against a rule of
  their own, where all three used to be checked against one shared
  character set. Each of these is now refused, with the same message
  as before:
  - an owner holding a `.`, a `_` other than the one that joins a name
    to an enterprise shortcode of letters and digits, or a leading,
    trailing or doubled `-`, and one over 39 characters;
  - a host holding a `_`, an empty label, or a label that begins or
    ends with `-` or is over 63 characters, and one over 253
    characters;
  - a repo name over 100 characters.
- A `github-ref` run that ends any other way than resolving the
  repository, refusing it, or finding that `gh` cannot resolve
  `origin` stops the launch, with a message naming the script and its
  exit status.

## 0.14.0 — 2026-11-29

Every session now shows a context status entry beside your status
line:

```text
ctx 84k/200k (42%) · compacted auto 182k→31k · precomputed 150k→28k
```

- It shows the tokens the main conversation holds against its context
  window, the trigger and the before and after figures of its latest
  compaction, and the figures of the latest compaction Claude Code
  precomputed, until the next compaction completes. A part with nothing
  to show is left out.
- `/cc-context-status [on|off]` turns the entry off and on for the
  session, and flips it when given no argument. It is on at the start
  of every session.
- Your `statusLine` setting is neither read nor changed.

## 0.13.0 — 2026-11-27

Memory curation is gone from this plugin. The `memory-tools` plugin
takes its place: it records every memory write as it happens and grades
what it recorded without changing anything.

- `/cc-tools:agent-memory-cleanup` is removed. Nothing in this plugin
  deletes memory entries or moves them into `CLAUDE.md` any more;
  `/memory-tools:memory-grade` grades each memory as delete, durable or
  no code home and applies nothing, so the edits are yours.
- The session inbox is removed with its two steps,
  `agent-memory-inbox-capture` and `agent-memory-inbox-cleanup`. An
  agent of yours that names either skill has to stop doing so.
- The plugin no longer depends on `github-prs`, which only memory
  curation used.

## 0.12.2 — 2026-11-26

The README no longer says an orchestration flow drives the session
inbox's capture and curation steps. No `sdlc` run invokes either any
more, so the inbox route does something only where your own agents run
both. No command or skill behaves differently.

## 0.12.1 — 2026-11-25

The README is a user manual: it no longer carries the rule for what
belongs in this plugin, the reasons behind the hook's layout, or
pointers into the plugin's own files, and it states what to check
before running `/cc-tools:agent-memory-cleanup` on a PR. No command or
skill behaves differently.

The first session after updating rewrites the resolver at
`~/.local/bin/cr` and asks for a shell restart, although `cr` itself is
unchanged: a comment in the resolver changed, and the deploy hook
compares it byte for byte.

## 0.12.0 — 2026-11-24

`cr --as <name>` launches Claude Code under a named account, and three
skills manage the symlinks an account directory holds into `~/.claude`.
An account directory is `~/.claude.<name>`; a name holds only ASCII
letters, digits, `_` and `-`, and is not `backup`.

- `cr [--cr-strict] [--as <name>] …` exports
  `CLAUDE_CONFIG_DIR=~/.claude.<name>` for both the plugin lookup and
  the session. The two flags come before the name words, in either
  order, so `--cr-strict` no longer has to be the first argument. `cr`
  refuses a missing or invalid name, a name with no account directory,
  a second `--as` and `--as=<name>`. Without `--as`, an inherited
  `CLAUDE_CONFIG_DIR` is left as it is.
- With `--as`, `accounts/<name>.json` under
  `${XDG_CONFIG_HOME:-~/.config}/cc-tools/cr-settings` is a settings
  layer applied after `host.json` and before the owner layer. It
  applies in a repo with no resolvable `origin` too.
- The debug log goes under the `logs/` of the config directory,
  `${CLAUDE_CONFIG_DIR:-~/.claude}`, which `cr` creates when absent.
- `claude-home` prints the absolute path of that config directory.
  `/cc-tools:cc-all`, `/cc-tools:cc-suggest-topics` and agent-memory
  curation read from the directory it prints rather than from
  `~/.claude`.
- `/cc-tools:cr-account-list` reports the state of each account's
  links, `/cc-tools:cr-account-add <name>` creates the account
  directory and its missing links, and
  `/cc-tools:cr-account-remove <name>` removes the links and leaves
  everything else. The link set is the whitelist in
  `~/.claude/.cc-tools/account-symlinks.yml`, which the plugin neither
  ships nor writes, and these skills need mikefarah `yq` v4 or higher.

The resolver at `~/.local/bin/cr` changes, so the deploy hook rewrites
it at the next session start and asks for a shell restart.

## 0.11.0 — 2026-11-23

Agent-memory curation no longer writes a durable note into a README,
and agents no longer read this plugin's READMEs. A README is
documentation for people; a note has to land where a session loads it.

- A transfer lands in the nearest governing `CLAUDE.md`: the nearest
  one above the code the note is about. When the note governs one part
  of the repo and that tree has none, curation creates one there, as an
  H1 title, then `@` imports of always-loaded rule files, then one
  routing entry per on-demand file, then always-loaded imperatives.
- A note that applies only when a trigger comes up, or that spans
  trees, goes to an on-demand `docs/rules/*.md` instead, and that
  `CLAUDE.md` gains a routing entry for the file when it has none.
  Failing both, it goes to the root `CLAUDE.md`.
- `/cc-tools:agent-memory-cleanup`, the inbox cleanup, the grading
  rubric and the plugin description each name those destinations in
  place of "the repo's own documentation".
- Grading no longer reads READMEs, so an entry is no longer deleted
  because a README already says it.
- The inbox cleanup's commit message is now `Transfer agent memory into
  instruction files`.

A note an earlier version wrote into a README stays there.

## 0.10.0 — 2026-10-20

`cr` now merges up to four optional settings layers, so a setting shared
by every repo of an owner, or belonging to one machine, has one home.

In order, under `${XDG_CONFIG_HOME:-~/.config}/cc-tools/cr-settings`
except the last:

- `host.json`: this machine, every repo.
- `<host>/<owner>.json`: every repo of one owner or org.
- `<host>/<owner>/<repo>.json`: one repo, this machine only.
- `<repo-root>/.cc-tools/cr-settings.json`: one repo, committed.

The merged file is passed as a single `--settings` and removed when the
session ends. Lists concatenate and drop repeated entries, objects merge
key by key, and a later scalar wins. A `--settings` you pass yourself
replaces the layers for that launch.

- The repo's identity comes from its `origin` URL through `gh repo view`,
  so a fork's `upstream` is never picked. An ssh host alias is resolved
  through `ssh -G`.
- With no `origin`, in a directory `cr` ran `git init` in, or when `gh`
  cannot resolve the `origin`, only the host and committed layers apply.
- `cr` now refuses to launch when `git`, `gh` or `jq` is missing, a
  layer is not valid JSON, a key has a different type across layers, or
  an identity segment holds other characters than letters, digits, `.`,
  `_` and `-`.
- When `claude` survives an interrupt or termination, `cr` cleans up and
  exits with `claude`'s status.

## 0.9.0 — 2026-10-20

Adds `cr`, a launcher that starts a session from the repo root, named
after the repo, and loads `<repo-root>/.cc-tools/cr-settings.json`
through `--settings` when that file exists. This gives a repo a route to
settings its own `.claude/settings.json` does not reach, such as
`autoMode`.

- Name words before the first `-`-prefixed argument prefix the session
  name, and everything from that argument on goes to `claude` unchanged.
- Outside a repo, `cr` runs a throwaway `git init` and removes the
  `.git` when the session ends. `--cr-strict` refuses instead.
- A `SessionStart` hook keeps a resolver current at `~/.local/bin/cr`,
  which runs the launcher from the enabled cc-tools install. Updates
  therefore need no redeploy. The hook tells you when `~/.local/bin` is
  not on `PATH` and never edits `PATH`, and it never blocks a session.
- The resolver needs `jq`. It fails with a message rather than falling
  back to plain `claude` when it cannot find an enabled cc-tools.
- A `cr()` function in your zsh profile shadows the launcher until you
  remove it.

## 0.8.4 — 2026-09-27

cc-tools now depends on the `github-prs` plugin. Memory curation aimed
at a PR resolves that PR's branch through its PR-view skill, so that
plugin must be installed and enabled wherever this one runs.

## 0.8.3 — 2026-09-13

The topics and watermark instructions no longer say a Bash read of those
files is always denied, since the permission gate's operator carve-out
now covers Bash too. A denied read is reported the same way as before.

## 0.8.2 — 2026-09-11

Memory curation now reads and transfers into `docs/rules/*.md` rather
than `docs/*.md`. Instructions that pointed at files outside the plugin
were removed.

## 0.8.1 — 2026-09-10

`/cc-suggest-topics` now says a read of `~/.claude.json` is denied only
where the operator has not listed it under the permission gate's `home`
carve-out, and still assumes the deny, since the gate ships no default
entries.

## 0.8.0 — 2026-09-06

Adds `/cc-suggest-topics`, which proposes topics to track from this
machine's global Claude configuration and appends only what you accept.

It reads your global settings, installed plugins and marketplaces and
`~/.claude/CLAUDE.md`, and shows each candidate with the file and key
behind it.

- Accepted candidates are appended as search-only topics.
- A candidate that restates a tracked topic becomes a proposal to rename
  that topic to the broader term, keeping its issue numbers.
- Each append and rename takes its own yes. Declining everything changes
  no topic.
- Repo-local settings are not read, because the topics list is
  machine-wide.
- If the topics config cannot be read, the skill reports the denial and
  stops without offering to seed it. A settings file it cannot read is
  reported, and it continues on the rest.

## 0.7.0 — 2026-09-04

The tracked topics move out of the shipped plugin into your own
`${XDG_CONFIG_HOME:-$HOME/.config}/cc-tools/config.yml`, which is now
the only source of topics for `/cc-watchlist` and `/cc-whats-new`. Your
list survives plugin updates, and you can add and remove from it.

- An absent config is seeded from a starter set on first use.
- If the config cannot be read, either skill reports the error and the
  path, offers to seed it in case it does not exist, and otherwise stops
  with no report.
- `/cc-watchlist` groups its report under your topic names in file
  order, dropping the lettered prefixes. Extra issue numbers report under
  a trailing group of their own.
- `/cc-whats-new` no longer builds a profile from your settings and
  plugins, or caps its searches. Its `[extra-topic]` argument and source
  citations are gone, and `--since` stays. It offers what it finds as
  candidates, and appends only what you accept.
- The `/cc-whats-new` watermark becomes `whats-new.yml`. There is no
  migration, so the next run counts as a first run.

## 0.6.0 — 2026-09-02

Memory curation can now transfer lore into a README, and the plugin has
a user-facing README of its own.

- A transfer lands in the narrowest fit: the README governing the tree
  it applies to, then a `docs/*.md`, then `CLAUDE.md`. If no README
  governs that tree, curation creates one.
- A memory entry can now be deleted because a governing README already
  says what it says, and a transfer stages the README it touched.
- Curation names no path specific to this marketplace, so it works in any
  repository. A version bump travels with a README transfer only where
  the host repository's own rules require it.

## 0.5.0 — 2026-08-27

Adds `/cc-whats-new`, which reports what changed in Claude Code since it
last ran, filtered to what this machine uses.

It builds a profile from your settings, installed plugins and
`~/.claude/CLAUDE.md`, drops changelog entries that touch none of it, and
searches `anthropics/claude-code` issues on what survives, up to ten
searches. Each report line cites the file and key behind it. A watermark
at `${XDG_CONFIG_HOME:-$HOME/.config}/cc-tools/whats-new.md` is written
only after a successful report, so a failed run keeps its window. A
first run covers 30 days or 30 entries and says so.

## 0.4.0 — 2026-08-25

Memory capture and curation now judge what they keep.

- Capture drops any entry that would mean nothing to a reader who was not
  in the run, and names each drop in its report.
- Curation applies a retention test to content already in a destination
  file, deleting what fails. It stages files it only cut from and reports
  them in a `Cut from <destination>` group.
- `agent-memory-inbox-cleanup` reports a `Commit:` line on every path: a
  SHA, or `none` and why nothing was staged.

## 0.3.1 — 2026-08-21

Fixes `agent-memory-inbox-capture` aborting every capture in a repo that
commits `.claude/agent-memory/`. It now captures only the calling agent's
own directory, and other agents' entries are neither an error nor
copied.

## 0.3.0 — 2026-08-19

Adds a session inbox for agent memory, so memory no longer has to travel
on the issue branch. The capture step `sdlc`'s agents each ran at the end
of a run, committing their entries, arrives here without the commit.

- `agent-memory-inbox-capture` copies the calling agent's entries into a
  per-branch inbox under the session scratchpad, and commits nothing.
- `agent-memory-inbox-cleanup` grades each entry transfer or delete,
  commits and pushes the transfers on the branch, and empties the inbox.
  An absent or empty inbox is not a failure.

Both are driven by an orchestration flow, not typed by you. The inbox
lasts only as long as the session. `/agent-memory-cleanup` keeps its
modes and reaches the same verdicts.

## 0.2.1 — 2026-08-01

Formatting only: tables and line wrapping in the `/cc-watchlist` skill.
Behavior is unchanged.

## 0.2.0 — 2026-07-25

Adds `/agent-memory-cleanup`, which curates a repo's
`.claude/agent-memory/` in one acting pass. Curation arrives here from
the `sdlc` plugin's `doc-updater` agent.

It grades each entry persist, scrub or transfer. Scrubbed entries are
deleted, each backed by a check it can produce. Durable lore moves into
`CLAUDE.md` or `docs/*.md` as present-tense constraints, and the
`MEMORY.md` indexes and any wikilinks its deletions broke are repaired.

- With a PR number, it commits and pushes onto that PR's branch.
- With no argument, it curates the working tree and leaves the result
  uncommitted for your review.

## 0.1.0 — 2026-06-22

Claude Code meta-skills.

- `/cc-all` loads your global rules from `~/.claude/CLAUDE.md` and the
  files it includes.
- `/cc-watchlist` reports the status of a tracked set of Claude Code
  feature requests and bugs: which are open and which have shipped.
