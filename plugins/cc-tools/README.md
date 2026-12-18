# cc-tools

Tools for running Claude Code itself: launch a session named after the
repo it runs in, under a named account when you keep more than one,
with settings layers for this machine, that account, the repo's owner
and the repo itself merged on top of your global ones, and with
plugins taken from unmerged pull requests loaded ahead of the installed
ones; load the global
rules a session should be working under; see how full the session's
context is and what each compaction did to it; and
find out what changed in the harness and in the issues you track.

## Why you would want it

Each of these gets worse the longer you leave it:

- **Every repo launches with the same settings.** A permission rule or
  an auto-mode line that one repo needs has nowhere to go but your
  global `settings.json`, where every other repo gets it too, and a
  repo's own `.claude/settings.json` does not reach `autoMode`. A rule
  every repo of one org needs lives as a copy in each, and the copies
  drift. The `cr` launcher layers settings files for this machine, the
  account, the repo's owner and the repo itself over the global one at
  launch, so each setting has one home.
- **A second Claude account means a second config directory.** Claude
  Code keeps its state in one directory, `~/.claude` unless
  `CLAUDE_CONFIG_DIR` names another — the **config directory**
  throughout this README. Pointing it elsewhere separates the accounts
  and also leaves your rules, settings and plugins behind. An account
  directory, `~/.claude.<name>`, holds symlinks back to the shared
  configuration beside the state Claude Code writes for that account;
  `cr --as <name>` launches under one, and the link skills keep its
  symlinks in step with a whitelist.
- **Every session writes to GitHub as one user.** `gh` acts as
  whichever login is active machine-wide at the moment a command runs.
  With a second GitHub user on the machine, a session's writes go out
  under whichever login was switched to last, and `gh auth switch`
  changes every running session at once. An account holds a GitHub
  token of its own, which `cr --as <name>` hands to that session alone.
- **An unmerged plugin change cannot be tried without installing it.**
  A change can span several plugins on separate pull request branches,
  and one checkout holds one branch, so
  `claude --plugin-dir <checkout>/plugins` cannot combine them. `cr`
  loads a set of plugin overrides, each taken from a pull request, a
  branch, a tag or a commit, ahead of the installed plugins of the same
  name.
- **Your global rules are on disk but not in the session.** The
  `CLAUDE.md` in your config directory pulls in files with `@~/` lines
  that are not expanded for a model reading it with a file tool, so
  "the rules are loaded" is an assumption, not a fact. There is a skill
  that makes it a fact.
- **A compaction happens out of sight.** The conversation is replaced
  by a summary and nothing on screen says how much it held before or
  holds after. A status line command of your own cannot say either: it
  is handed the context figures but no compaction event, so it can only
  guess one from a drop between two refreshes and never learns the
  figure before it. The context status entry is told of each compaction
  as it happens, with both figures.
- **Claude Code moves faster than you can read its changelog.** Most
  of what ships does not touch any subject you are actually following,
  and the bug you filed six months ago may have quietly closed.

## Before it will work

- **`gh`, authenticated.** `cr` resolves the repo's host, owner and
  name through it, and refuses to launch without it. The skills that
  report on upstream Claude Code read `anthropics/claude-code` through
  it.
- **The `github-tools` plugin, installed and enabled**, if you want
  `cr`. Its `github-ref` is what turns the repo's `origin` into a
  host, owner and name. It is installed with cc-tools as a dependency;
  under `--as <name>` it has to be enabled for that account.
- **`jq`**, if you want `cr`. The resolver at `~/.local/bin/cr` reads
  `claude plugin list --json` through it to find where the enabled
  cc-tools is installed, and the launcher merges the settings layers
  with it; each refuses with a message on stderr without it, rather
  than guessing a path or launching with the layers dropped.
- **mikefarah `yq`, v4 or higher**, if you want `cr` or the account
  link skills. `cr` reads the cc-tools config with it, and the skills
  parse the whitelist with it; each exits 1 naming `yq` when it is
  missing, or when the `yq` on `PATH` is another tool or an older
  version. `cr` checks for it on every launch, whether or not a config
  file exists.
- **`claude`, `git`, `ssh` and macOS's `security`**, if you want `cr`.
  With `gh`, `jq` and `yq` they are `cr`'s prerequisites: it checks
  for every one on every launch, whether or not that launch would run
  it, and refuses naming each one missing. `security` makes `cr`
  macOS only.
- **Claude Code 2.1.265 or later**, if you want plugin overrides. That
  is the first version whose `--plugin-dir` loads every plugin in a
  folder of plugins.
- **The `sdlc` plugin, enabled**, if you want `cr --issues`,
  `cr --orchestrate` or `cr --orchestrate-ready`. They name the session
  with its `/sdlc:orchestrate-slug`, and the last two start its
  `/sdlc:orchestrate` and `/sdlc:orchestrate-ready`. cc-tools does not
  install it for you, because an install would reach every cc-tools
  user for flags most never pass, and `cr` does not check for it. Under
  `--as <name>` it has to be enabled for that account.
- **A whitelist at `~/.claude/.cc-tools/account-symlinks.yml`**, if you
  want the account link skills. The plugin ships none and never writes
  it; its shape is under "Managing an account's links" below.
- **A GitHub token for each account**, if you want `cr --as`. The
  token lives in a macOS keychain: `cr-account-links gh-login` needs
  `security`, `curl` and `jq` to store it, and exits 1 naming each one
  missing before it creates or contacts anything; `cr --as <name>`
  reads it with `security`, and refuses an account that has no
  keychain.
- **`~/.local/bin` on your `PATH`**, if you want `cr`. The deploy hook
  writes the resolver there and says so when the directory is not on
  `PATH`; it never edits `PATH` for you.
- **No `cr()` function in your shell profile.** In zsh a function
  shadows a command on `PATH`, so a shell that still defines one keeps
  running it until the function is removed from the profile and the
  profile is reloaded; only then does `~/.local/bin/cr` take over.
- **A `CLAUDE.md` in your config directory**, if you want rule-loading
  to have anything to load.
- **A list of topics you care about.** The two skills that report on
  upstream Claude Code take their topics from that list and infer none
  from anywhere else; both seed it from a starter set on their first
  run, and you edit it from there — by hand, or by accepting what
  `cc-suggest-topics` proposes. It is
  `${XDG_CONFIG_HOME:-~/.config}/cc-tools/config.yml`, a YAML list of
  topics, each a name and, optionally, the upstream issue numbers to
  follow under it.

`cc-whats-new` keeps a watermark file, `whats-new.yml`, beside that
list, which it creates on its first run. Outside its own tree the
plugin also writes:

- **The resolver at `~/.local/bin/cr`**, which the deploy hook writes
  through a temporary file beside it, named `.cr.` and a random suffix,
  creating `~/.local/bin` when absent. The hook renames the temporary
  file into place, or removes it when the write fails.
- **The merged settings file** `cr` builds for each launch under
  `${XDG_STATE_HOME:-~/.local/state}/cc-tools/`. The file lives only as
  long as that launch; the directories `cr` creates to hold it stay.
- **The plugin override sets and their caches**, under
  `${XDG_STATE_HOME:-~/.local/state}/cc-tools/plugin-overrides/` and
  `plugin-overrides-cache/`. `cr-plugin-override add` creates both, and
  `prune` creates a cache that is missing when it judges a branch, tag
  or commit override. `clear` and `prune` remove overrides from a set;
  nothing here removes a cache.
- **Temporary files under `${TMPDIR:-/tmp}`**, named `cr.` and a random
  suffix, which `cr` creates for an inline design `--settings` object
  and for the errors of the naming run, and removes when it exits, and a
  folder named `cr-plugin-override.` and a random suffix, which
  `cr-plugin-override` creates and removes when it exits.
- **A `.git` directory in the directory `cr` is started in**, when that
  directory is outside any repo and `--cr-strict` is not given. `cr`
  removes it when it exits, unless another `.git` has taken its place.
- **The config directory's `logs/`**, which `cr` creates when absent,
  and in it the debug log `cr` has each session write, named after the
  session, which nothing here removes. The context status entry adds a
  line to a session's debug log when its own work fails.
- **The saved session** the naming run of each issue-flag launch leaves
  among the config directory's sessions, which nothing here removes.
- **The account directories `~/.claude.<name>`**, which only
  `cr-account-add` creates and nothing here removes, and the symlinks
  in them, which only `cr-account-add` creates and only
  `cr-account-remove` removes.
- **An account's `gh/` directory and the keychain in it**, which only
  `cr-account-links gh-login` creates and nothing here removes, and the
  token in that keychain, which only `gh-login` stores and replaces.

## The entry points

### Launching a session

`cr` starts an interactive Claude Code session from the root of the
repo you are in, named after that repo. Its shape:

```text
cr [--cr-strict] [--as <name>] [--design] [--name-prefix <text>]
   [--plugin-overrides | --no-plugin-overrides]
   [--issues | --orchestrate | --orchestrate-ready]
   [<issue>… | <name-word>…] [<claude-argument>…]
```

`--cr-strict`, `--as <name>`, `--design`, `--name-prefix <text>`,
`--plugin-overrides` and `--no-plugin-overrides`
are `cr`'s own flags, and come first, in any order. At most one of
`--issues`, `--orchestrate` and `--orchestrate-ready` follows them, and
names the session after the issues given, per "Naming a session after
issues" below. Without one, the arguments before the first
`-`-prefixed one become the session
name's prefix, joined with spaces — `cr fix the bug` in a clone of
`my-repo` names the session `fix the bug my-repo`; with no name words
the prefix is a `%b%d-%H:%M` date stamp. That first `-`-prefixed
argument and everything after it go to `claude` unchanged, after the
arguments `cr` adds itself, so a flag of `cr`'s own after the first
name word, or after an issue flag's issues, is `claude`'s and not
`cr`'s. The repo name is the last
path component
of the `origin` URL without `.git`, or `(local)` when there is no
`origin`. Outside any repo, `cr` runs `git init` in the current
directory so the session has a repo, and removes that `.git` again
when the session ends, on a hangup, an interrupt or a termination
included;
`--cr-strict` before the first name word refuses instead, and also
refuses a repo with no `origin`. On the `git init` path `cr` prints
nothing of git's "not a git repository" error, since that is the
answer it expects there. When git fails to say whether the directory
is in a repo for any other reason, `cr` refuses the launch, below
git's own error. A `.git` that git cannot use, in the directory or in
any directory above it, is such a failure, and so is a `GIT_DIR` that
names no repo: git's search passes over a damaged `.git` in silence,
and a `git init` there would build a repo on top of it or inside a
repo that is only broken. A repo that `GIT_CEILING_DIRECTORIES` or a
mount point keeps git from reaching is one git was told not to look
for, so the directory below it counts as outside any repo.

The only `.git` `cr` removes is the one it created, a partial one a
failed `git init` left included. `cr` creates the `.git` directory
itself, in one step that fails when anything of that name is already
there, and only then has `git init` fill it: `git init` alone accepts
a `.git` that already exists, so it cannot say whose the directory is.
When something named `.git` appears in the directory between the repo
check and that step, `cr` refuses the launch and leaves it alone, and
it refuses, below the system's own error, when it cannot create the
directory. `cr` marks the `.git` it created with a file named `cr-`
and its process ID, and on the way out removes the `.git` only while
that file is still in it, so a `.git` put in place of `cr`'s own
during the session is left alone too.

A hangup, an interrupt or a termination that arrives before `claude`
starts ends `cr` once it has removed what it created, with exit 129,
130 or 143. One that arrives while `claude`
runs is `claude`'s to handle: when `claude` survives it, `cr` cleans up
once `claude` returns and exits with `claude`'s status. The session
gets `--remote-control`, a debug log under the config directory's
`logs/` named after the session, and `Grep` and `Glob` allowed without
a prompt; `cr` creates that `logs/` when it is absent, and refuses to
launch when it cannot. When
`GIT_CONFIG_GLOBAL` is unset and `~/.gitconfig-claude` is readable,
`cr` exports it pointing there, so git inside the session reads that
file as its global config.

**What `cr` checks before it launches.** `cr` checks every
prerequisite on every launch, whatever its arguments and whether or
not that launch would use it, and refuses with exit 1 before it does
anything else, naming each one missing: `CLAUDE_CONFIG_DIR` unset,
`HOME` set, and `claude`, `git`, `gh`, `jq`, `security`, `ssh` and
mikefarah `yq` v4 or higher on `PATH`. Nothing is looked for elsewhere
when one is missing, and no launch goes ahead on part of them: a
launch that started without a tool would fail later, at whichever step
first needed it, or would quietly drop what the tool was for.

Once its arguments name the account, `cr` also needs that account's
plugin list to hold an enabled `github-tools`, per "Repository
identity" below, and an enabled cc-tools unless the account's override
set holds cc-tools. A `claude plugin list --json` that fails, or whose
output `jq` cannot read, refuses the launch below `claude`'s or `jq`'s
own error.

`cr` sets `CLAUDE_CONFIG_DIR` itself, from `--as` and from nothing
else, so it refuses one it inherits, with or without `--as`, naming
the variable and its value. An inherited value would run the session
in a config directory no `--as` named, with no account's settings
layer and no account's token.

**Running under an account.** `cr --as <name>` exports
`CLAUDE_CONFIG_DIR=~/.claude.<name>` for the launch, so `claude` reads
and writes that account's directory, the debug log lands in its
`logs/`, and the account's settings layer applies. A name holds only
ASCII letters, digits, `_` and `-`, and is neither `backup` nor
`default`. Both are reserved: a `~/.claude.backup.<stamp>` directory
is never an account, and `default` names the plugin override set of a
launch without `--as`. A plain file such as `~/.claude.json` is no
account either, since the account
directory must already exist, as a directory or a symlink to one;
`cr` creates none, and `/cc-tools:cr-account-add` does. Before the
first name word `cr` refuses each of these with a message and exit 1,
launching nothing: `--as` with no name, an invalid or reserved name, a
name with no account directory, an account with no GitHub keychain, a
second `--as`, and `--as=<name>` in place of `--as <name>`.

**Acting on GitHub as the account.** `cr --as <name>` reads the
account's GitHub token from its keychain and exports it as `GH_TOKEN`
for itself and the session, replacing an inherited one. `gh` and
`gh auth git-credential` use `GH_TOKEN` ahead of the machine's active
login, so the session's `gh` commands and its git pushes act as that
account's GitHub user, whatever `gh auth switch` does elsewhere. `cr`
reads the token before it resolves the repository identity, so that
lookup runs as the same user.

The keychain is the one "Giving an account its own GitHub token" below
describes, and `--as` requires it. `cr` refuses an account without
one while it reads its arguments, printing:

```text
cr: --as: no gh keychain for <name> at <keychain>; log in with: cr-account-links gh-login <name>
```

When macOS has the keychain locked, it asks for its password. When
`cr` cannot read a token from it — a cancelled unlock and an empty
token included — `cr` exits 1 without launching `claude`, printing
this below `security`'s own error, when it gave one:

```text
cr: --as: no gh token for <name> in <keychain>; log in with: cr-account-links gh-login <name>
```

`--as` is the only source of the session's token. Without `--as`, `cr`
exports no `GH_TOKEN` and runs no `security` command, so the session
uses the machine's active `gh` login, and `cr` refuses to start when
`GH_TOKEN` is set in the environment it is started in, naming the
variable. An inherited token would otherwise reach the session
unannounced, and its writes would go out as whichever user the token
belongs to.

**The settings layers.** `cr` applies these settings files, each
optional, in this order, where `<config>` is
`${XDG_CONFIG_HOME:-~/.config}/cc-tools/cr-settings`:

- `<config>/host.json` — this machine, every repo.
- `<config>/accounts/<name>.json` — one account, every repo; with
  `--as <name>` only.
- `<config>/<host>/<owner>.json` — every repo of one owner or org.
- `<config>/<host>/<owner>/<repo>.json` — one repo, this machine only.
- `<repo-root>/.cc-tools/cr-settings.json` — one repo, committed.

Under `--design`, the design settings come after all of them, per
"Design mode" below. Each file in the list is a Claude Code settings
file, with the format and keys of a
user `settings.json`, `permissions` and `autoMode` included, and
nothing deploys the per-user ones. A setting shared by every repo of
an org — an AWS estate, a package registry, the `autoMode` rules that
name them — has one home in the owner layer rather than a copy in each
repo, and a setting that belongs to one machine, or to a repo that
must not carry a committed file (a fork whose branches become upstream
pull requests), has the per-machine layers. The account layer is
selected by `--as` and by nothing else. A scalar in it overrides
`host.json`'s and is overridden by the owner layer's and both repo
layers'. This is the one route by which a per-repo setting reaches
`autoMode` — a repo's
`.claude/settings.json` does not — and an `autoMode.environment` line
passed this way lands in every model request of the session, subagent
requests included. Only the committed file at the repo root counts;
one in a subdirectory is ignored. A change to a layer takes effect at
the next `cr`; nothing in a running session re-reads it.

**Repository identity.** `<host>`, `<owner>` and `<repo>` are the
repository `github-ref origin` resolves the `origin` remote to.
`github-ref` belongs to the `github-tools` plugin, and resolves
`origin` itself rather than whichever remote `gh` would choose, such
as a fork's `upstream`; an `origin` given as an ssh config alias
becomes the host the alias reaches. `cr` refuses an identity whose
host, owner or name `github-ref` refuses, naming the part and the URL,
or the whole URL as the part when it cannot be split into the three.
The identity is `local`, and the owner and per-machine repo layers do
not apply, in a repo with no `origin` and in the directory `cr` ran
`git init` in; neither resolves anything.

An `origin` that is there and cannot be resolved refuses the launch,
with exit 1 and `github-ref`'s own error above `cr`'s line: `gh` cannot
resolve it after `github-ref`'s retries, an `origin` not hosted on
GitHub included, or `ssh -G` fails or reports no hostname for an ssh
`origin`. So does a failure to list the repo's remotes or to read
`origin`'s URL, below git's error. `cr` does not fall back to the
`local` identity in any of these, because a session launched that way
would silently lose its owner and repo layers.

`cr` runs before any session exists, so no plugin's `bin/` is on its
`PATH`. It finds `github-ref` under the install path that
`claude plugin list --json` reports for the enabled
`github-tools@thevoskamps`, on every launch and before it
resolves anything: inside a repo with an `origin`, inside one with
none, and outside any repo. When the list names no enabled
`github-tools`, `cr` exits 1 without launching, saying that cc-tools
needs the `github-tools` plugin installed and enabled, for the same
reason. Under `--as <name>` the list is that account's.

**The merged file.** `claude` honours exactly one `--settings`, so
`cr` merges the layers that exist into one file with `jq` and passes
that: list keys concatenate across layers in layer order, dropping an
entry equal to an earlier one so the first occurrence keeps its
position; object keys merge key by key; a later layer's scalar
overrides an earlier one's. A key that is a list in one layer and an
object or scalar in another, or an object in one and a scalar in
another, has no merge, so `cr` refuses, naming the key and each
layer's kind for it, as it refuses a layer that is not valid JSON,
naming the file. The merged file is
`<state>/cc-tools/<host>/<owner>/<repo>/cr-settings-<stamp>-<pid>.json`,
with `<state>` `${XDG_STATE_HOME:-~/.local/state}`, `cc-tools/local/`
in place of the identity for a `local` one, `<stamp>` the launch time
as `%Y%m%dT%H%M%S` and `<pid>` `cr`'s process ID. It is keyed on the
launch because a later launch that read it would act on a wrong
value, and `cr` removes it when the session ends, on a hangup, an
interrupt or a termination included. With no layer present `cr` writes nothing and
passes no `--settings`. `cr`'s `--settings`
precedes the arguments it passes through, and `claude` keeps only the
last `--settings` it is given, so one you pass replaces the layers for
that launch. Against your global `settings.json` the merged file lands
as any `--settings` does: list keys add to the global lists and scalar
keys override them.

**Design mode.** `cr --design` adds a set of `claude` arguments you
keep for design sessions. They are the `cr-design-args` key of the cc-tools
config, `${XDG_CONFIG_HOME:-~/.config}/cc-tools/config.yml`: one
string, written as you would type the arguments in a shell.

```yaml
schema-version: 1
cr-design-args: "--effort high"
```

With no config file, or none with that key, the string is:

```text
--effort medium --settings '{"autoCompactEnabled": false, "idleCompaction": false}'
```

`cr` splits the string by shell quoting rules — single quotes, double
quotes and backslash escapes — and by nothing else: no variable, glob,
tilde or command substitution is expanded, and nothing is run. An
empty string adds no argument. The arguments reach `claude` after
`cr`'s own and before the ones you pass through.

A `--settings <value>` or `--settings=<value>` in the string is not
passed on, because `claude` honours one `--settings` and `cr` already
passes the merged file. Its value — a JSON object given inline, or
otherwise the path of a file holding one — becomes the last settings
layer instead, after the committed one, merged by the rules "The
merged file" above gives; with more than one, they apply in the order
written. With design settings and no other layer, `cr` writes the
merged file and passes it all the same.

`cr` reads the config on every launch whenever the file exists, with
mikefarah `yq`, and never creates or writes it. With or without
`--design`, it refuses each of these with exit 1, launching nothing,
and a message naming what is at fault:

- a config file that exists and cannot be read, or is malformed —
  unparseable, or not a single YAML mapping;
- a `schema-version` that is absent, not an integer, or below 1;
- a `cr-plugin-overrides` or `cr-plugin-overrides-confirm` that is not
  a boolean.

Under `--design` it refuses these too, on the same terms:

- a second `--design`;
- a `cr-design-args` that is not a string, or holds an unbalanced
  quote;
- a `--settings` in it with no value, or with one that is neither a
  JSON object nor a readable file holding a single one;
- a design settings key whose type differs from the same key's in
  another layer, named as any other layer conflict is.

**Naming a session after issues.** `--issues`, `--orchestrate` and
`--orchestrate-ready` each take the arguments after them, up to the
next `-`-prefixed one, as issues of the repo, each `N` or `#N`, at
least one. The session is then named for what the issues are about
rather than by name words:

```text
cr --issues 887                          Add cr design mode #887 my-repo
cr --name-prefix wip --issues 887 '#12'  wip: Tidy the cr launcher #887 #12 my-repo
```

The name is `<slug-line> <repo>`, or `<text>: <slug-line> <repo>` with
`--name-prefix <text>`, under every one of the issue flags, and the
debug log takes the same name. `<slug-line>` is what the `sdlc`
plugin's `/sdlc:orchestrate-slug <issue>…` prints for the issues in
the order given: a short phrase drawn from their titles, then each
issue as `#N`.

The issue flags differ in how the session starts:

- `--issues` starts it with no prompt.
- `--orchestrate` starts it with `/sdlc:orchestrate <issue>…` as its
  first prompt.
- `--orchestrate-ready` starts it with
  `/sdlc:orchestrate-ready <issue>…` as its first prompt.

The issues reach the prompt as you typed them, in the order given.
`--design` combines with each: the session gets the design arguments
too.

*The naming run.* To get `<slug-line>`, `cr` runs `claude -p` on that
skill before it launches the session, so an issue flag costs one short
headless run first. It runs from the repo root and, under `--as`, in
the account's config directory with the `GH_TOKEN` `cr` exported, so
it reads the issues as the same account and GitHub user the session
runs as. It is a saved
session named `cr naming <issues> <repo>`, with `<issues>` each issue
as `#N` in the order given — `cr naming #887 #12 my-repo` — so it
appears in `/resume` under that name. The run is allowed
exactly the tool calls the skill makes, so it finishes without a
permission prompt, and it loads the plugin override set the session
loads, so an overridden `sdlc` names the session. It gets nothing else
of the session's: no settings layers, no design arguments and none of
the arguments you pass through.

`cr` takes the run's result, trailing whitespace removed, as
`<slug-line>` and checks nothing about its content: any result that is
not empty names the session. It refuses, with exit 1 and launching
nothing, when the naming run:

- exits non-zero;
- reports an error;
- prints output `cr` cannot read a result from;
- returns an empty result.

There is no fallback name. The message says which of these happened
and quotes the run's stderr, and its result when it has one:

```text
cr: the session-naming skill failed: /sdlc:orchestrate-slug <issue>…: <what failed>; launching nothing
cr: the naming run's stderr: <stderr, or (empty)>
cr: the naming run's result: <result>
```

Before any naming run, `cr` refuses each of these too, with a message
and exit 1:

- an issue flag with no issue after it;
- an argument after an issue flag, before the next `-`-prefixed one,
  that is not `N` or `#N` — name words do not combine with an issue
  flag;
- a second issue flag directly after the issues;
- a second `--name-prefix`, `--name-prefix=<text>` in place of
  `--name-prefix <text>`, and `--name-prefix` with no text or empty
  text;
- `--name-prefix` without an issue flag.

**Loading plugin overrides.** With plugin overrides on, `cr` loads the
account's override set, per "Overriding plugins from pull requests"
below, ahead of the installed plugins. They are on unless the
`cr-plugin-overrides` key of the cc-tools config is `false`;
`--plugin-overrides` and `--no-plugin-overrides` decide for one launch,
whatever the key says. `cr` refuses both together, and either one
given twice. The config keys, both optional booleans beside
`cr-design-args`:

```yaml
schema-version: 1
cr-plugin-overrides: true
cr-plugin-overrides-confirm: false
```

- `cr-plugin-overrides`, default `true`: whether `cr` loads the
  override set.
- `cr-plugin-overrides-confirm`, default `false`: whether `cr` waits
  for Enter after printing the overrides it is about to load.

With overrides on, `cr`:

- runs `cr-plugin-override prune`, so an override whose change has
  merged gives way to the installed plugin, and relays what it cleared
  and warned of on stderr;
- prints each override that remains on stderr, as
  `cr: plugin override: <plugin> from <source> at <commit>`, so no
  session runs an override unannounced;
- under `cr-plugin-overrides-confirm`, and only when an override
  remains, waits for Enter;
- passes `--plugin-dir <set>` to the session, and to the naming run,
  when the set holds a plugin.

With overrides off, or the set empty or absent, `cr` runs no prune,
prints and asks nothing, and builds the `claude` command line it would
without this feature.

`cr` refuses the launch, with exit 1, rather than launch without
overrides it was asked to load:

- when the prune fails, which it does whenever it cannot judge an
  override. `cr`'s line names `--no-plugin-overrides` as the way to
  launch without them.
- when reading the set afterwards fails, on the same terms.
- when input ends before Enter is pressed at the confirmation, as it
  does with stdin closed or redirected from an empty file.
- when the prune clears the cc-tools override that this very `cr` runs
  from. `cr` launches nothing and says so: run `cr` again for the
  installed cc-tools, or add another cc-tools override first.

An overridden `github-tools` or `cc-tools` reaches `cr` itself, not
only the session: with overrides on, `cr` runs `github-ref` and
`cr-plugin-override` from the set when it holds their plugin, and from
the installed plugin otherwise.

**How `cr` reaches the shell.** The launcher lives in the plugin as
`bin/cr`, which puts it on `PATH` inside sessions — but the plugin
cache path changes with every cc-tools version, so nothing in a shell
profile can name it. What the shell runs is a resolver, deployed to
`~/.local/bin/cr`, that carries no launcher logic beyond what choosing
a launcher takes. With plugin overrides on and the account's override
set holding cc-tools, it execs that override's `bin/cr`. Otherwise it
asks
`claude plugin list --json` where the enabled `cc-tools@thevoskamps` is
installed and execs that install's `bin/cr`. Either gets the resolver's
arguments unchanged, `--as`
included, so a
cc-tools update reaches the very next `cr` with nothing redeployed.

To make that choice the resolver reads what `bin/cr` reads, by the
same rules and with the same messages, so a launch fails the same way
whichever of the two meets the fault first: the prerequisites under
"What `cr` checks before it launches", `--as` and the account's
keychain, the two override flags, an inherited `GH_TOKEN` without
`--as`, and the config's `schema-version` and override keys. Under
`--as` it sets `CLAUDE_CONFIG_DIR` on its `claude plugin list` call
alone, so the lookup answers for the account being launched and
`bin/cr` still starts with the variable unset.
When any of those is refused, no enabled cc-tools is installed, or the
plugin
list cannot be read, the resolver says which on stderr and exits 1; it
never falls back to plain `claude`, because a session launched without
the settings layers would look like one launched with them.

**Keeping the resolver current.** The plugin runs a deploy hook at
every session start. While `~/.local/bin/cr` matches the resolver the
plugin ships byte for byte, the hook does nothing and prints
nothing. When the target is missing or differs, it creates
`~/.local/bin` if absent, writes an executable copy to a temporary file
beside the target and renames it into place, and reports through a
`systemMessage` that `cr` was updated and the shell should be
restarted, adding that `~/.local/bin` is not on `PATH` when it is not.
A write that fails, and a `HOME` that is unset or empty, each get a
`systemMessage` saying the launcher could not be updated. The hook
exits 0 on every path, so it never blocks a session, and it works
without `jq`. A change to the resolver therefore reaches a machine at
its next session start, and a change to the launcher reaches it at the
next `cr`.

The hook deploys the resolver of the cc-tools the session loaded. A
session with cc-tools overridden therefore deploys that override's
resolver as `cr`, and the next session without the override restores
the installed one. An override that changes the resolver is thereby
tested as the `cr` the shell runs, and stays deployed until a session
without the override starts.

### Managing an account's links

An account directory shares your configuration through symlinks: each
points at the same name under `~/.claude`, so every account sees the
one copy of each shared entry and keeps only its own state apart. Which
names are linked is a whitelist,
`~/.claude/.cc-tools/account-symlinks.yml` — always under `~/.claude`,
whatever `CLAUDE_CONFIG_DIR` holds, so the skills act the same inside a
session launched with `--as`:

```yaml
schema-version: 1
symlinks:
  - CLAUDE.md
  - settings.json
```

The plugin carries no copy of that list and never writes the file, so
adding a name to it changes what the skills cover with no change to the
plugin. Each skill exits 1, naming the file and changing nothing, when
the whitelist is absent or malformed, its `schema-version` is absent or
below 1, or an entry is empty, `.`, `..`, or holds a `/` or a line
break.

- `/cc-tools:cr-account-list` reports, for each account on the machine,
  each whitelisted entry as linked, missing, wrong target, dangling, or
  a real file or directory, and each symlink into `~/.claude` that the
  whitelist does not name. A last line per account reads `gh present`
  or `gh missing`, with the path of the keychain that would hold the
  account's GitHub token; it reports whether the file exists, not
  whether a token is in it. An account is a `~/.claude.<name>`
  directory whose name passes the rule `--as` applies, so no backup
  directory is listed, and neither is `~/.claude.default`.
- `/cc-tools:cr-account-add <name>` creates the account directory if
  absent and each missing link, and reports each real file or directory
  standing where a link would go as kept — that is how an account
  overrides one shared entry with its own. It never replaces or deletes
  anything, and running it again changes nothing. It changes nothing
  and exits 1, naming each problem, when a whitelisted entry is a
  symlink with a wrong or dangling target, or has no source under
  `~/.claude` — an entry the account keeps as a real file included. It
  finds every problem before it creates anything, the account directory
  included.
- `/cc-tools:cr-account-remove <name>` removes each symlink whose
  target is the same name under `~/.claude`, whitelisted or not, and
  leaves the directory, every real file and every other symlink in it.

A link counts as pointing at the same name under `~/.claude` by where
its target physically is, so a relative link you made by hand counts as
linked, and is removed, like an absolute one.

`cr-account-add` and `cr-account-remove` run only when you type them —
a model cannot invoke either — and act without asking first.
`cr-account-list` changes nothing, and a model may run it.

The script behind these skills is `cr-account-links`:

```text
cr-account-links list
cr-account-links add <name>
cr-account-links remove <name>
cr-account-links gh-login <name>
```

`gh-login` has no skill; it is the subject of the next section.

### Giving an account its own GitHub token

`cr --as <name>` requires this: it refuses an account with no
keychain, so a session never runs under an account while writing to
GitHub as whichever `gh` login is active machine-wide. It is what lets
a machine hold more than one GitHub user — your own and one Claude
works as, say — with each account's session writing as the user the
account stands for. It covers `github.com` only, and needs macOS.

Run this once per account, yourself:

```text
cr-account-links gh-login <name>
```

`cr-account-links` is on `PATH` inside a session that has this plugin
enabled; from a shell of your own it is in the `bin/` of the install
path `claude plugin list --json` reports for cc-tools. The account
directory must already exist. `gh-login` reads no whitelist and needs
no `yq`. It then:

- creates `~/.claude.<name>/gh/`, readable by you alone, and in it the
  keychain `<name>.keychain-db`. macOS asks you for a password for the
  new keychain: choose one, and keep it, because macOS asks for it
  again whenever the keychain is locked. The keychain is set to lock
  neither on sleep nor after a timeout. An account that already has
  the keychain keeps it, and is not asked.
- prints a one-time code and `https://github.com/login/device`. Open
  the page and approve the code **signed in as the GitHub user this
  account should act as** — the token belongs to whoever approves it,
  not to whoever ran the command.
- stores the token in that keychain, replacing one an earlier
  `gh-login` stored, and prints the GitHub login it belongs to, so you
  can see that the right user approved it.

The token carries the scopes `repo`, `read:org` and `project`, and is
issued to the GitHub CLI's own OAuth app, so GitHub lists it as a
GitHub CLI authorization. It is never written to a file, passed as a
command argument or printed.

`gh-login` exits 1 when GitHub refuses or the code expires, storing
nothing, and when the token cannot be stored — a repeat login whose
replacement fails, leaving the old token in place, included. When the
token is stored but GitHub then fails to name its user, it exits 1
saying the token is stored.

From then on `cr --as <name>` exports the token as `GH_TOKEN`, per
"Acting on GitHub as the account" above.

To undo it, delete `~/.claude.<name>/gh/`: `cr --as <name>` then
refuses the account until `gh-login` runs again. That leaves the token
valid at GitHub: revoke it in the GitHub user's settings, under the
GitHub CLI authorization.

### Overriding plugins from pull requests

A **plugin override** is a copy of one plugin, taken from a pull
request, a branch, a tag or a commit, that `cr` loads ahead of the
installed plugin of the same name. Overrides from different sources
combine, which is the point: a change spanning several plugins on
separate pull request branches runs in one session, with no branch
checked out and nothing installed.

Claude Code decides the precedence: a plugin loaded with
`--plugin-dir` wins over an installed plugin of the same name. The one
exception is a plugin that managed settings force on or off, which
cannot be overridden.

**The override set.** Each account has its own, at
`${XDG_STATE_HOME:-~/.local/state}/cc-tools/plugin-overrides/<account>/`,
where `<account>` is the `--as` name, and `default` for a launch
without `--as` — which is why `default` is reserved as an account
name. The set holds one folder per overridden plugin, named by the
`name` in the plugin's manifest. To have two accounts share one set,
make one account's folder a symlink to the other's: every write goes
through the link and never replaces it.

Each override folder holds a marker, `.cr-plugin-override.yml`, saying
where the plugin came from:

- `source` — the source as you gave it.
- `kind` — `pr`, `branch`, `tag` or `commit`.
- `repository` — the `<host>/<owner>/<repo>` it came from.
- `commit` — the full commit the plugin was taken from.
- `ref` — `refs/pull/<N>/head`, the branch's or tag's full ref, or the
  commit. Two overrides come from the same source when their
  `repository` and `ref` match.

**The skills.** Each runs the `cr-plugin-override` subcommand of its
name and relays what it prints:

- `/cc-tools:cr-plugin-override-add <source>…` adds or refreshes
  overrides. When a plugin is already overridden from another source
  it asks whether to replace that override, and replaces it only on a
  yes.
- `/cc-tools:cr-plugin-override-list` prints each override's plugin,
  source, kind, repository and commit.
- `/cc-tools:cr-plugin-override-clear [<plugin>…]` removes the named
  overrides, or every override with none named.
- `/cc-tools:cr-plugin-override-prune` removes the overrides whose
  change has reached the default branch or was abandoned.

`add`, `clear` and `prune` run only when you type them — a model cannot
invoke any of them — and act without asking first, the replace
question aside. `list` changes nothing, and a model may run it.

A change to the set reaches a running session only when `cr` launched
it with the set loaded; any other session takes it up at the next
`cr`. In a session with the set loaded, Claude Code decides when:

- An override added for a plugin the set did not hold loads on its
  own, and one that is cleared or pruned unloads on its own, each with
  a message. When that would invalidate the prompt cache, Claude Code
  holds the change, and the message says to run `/reload-plugins`.
- An override that replaces one already loaded, a new push picked up
  included, loads at the next `/reload-plugins`.

**The script.**

```text
cr-plugin-override [--as <name>] add [--replace] <source>…
cr-plugin-override [--as <name>] clear [<plugin>…]
cr-plugin-override [--as <name>] list
cr-plugin-override [--as <name>] prune
```

It works on the set of the account it runs under: `<name>` when
`CLAUDE_CONFIG_DIR` is `~/.claude.<name>`, as it is in a session
`cr --as <name>` launched, and `default` when `CLAUDE_CONFIG_DIR` is
unset. `--as <name>` names an account outright, and requires its
GitHub keychain, as `cr --as` does. Without `--as`, any other
`CLAUDE_CONFIG_DIR`, `~/.claude` spelled out included, is refused,
naming the value: it names no account, so there is no set to pick.

It needs `git`, `gh`, `jq`, `security` and `github-tools`'
`github-ref` on `PATH`, and exits 1 naming each one missing before it
reads its arguments. Its `gh` calls and fetches run as the account's
GitHub user: under `--as` it reads the account's token as `cr --as`
does, and without `--as` it uses the `GH_TOKEN` it inherits, which
`cr --as` set for the session. Every `gh` call and every fetch from a
remote is tried three times, ten seconds apart, and a failure quotes
`gh`'s or git's error from the last try.

**What a source is.** `add` reads each source as an item reference
first — `N`, `#N`, `repo#N`, `owner/repo#N`, `host/owner/repo#N`, a
pull request URL or an issue URL:

- A pull request is used as given, one opened from a fork included.
- An issue stands for the one open pull request whose closing
  references name it. An issue with none, or with more than one, is
  refused, listing the closing pull requests found. Several issues
  closed by one pull request add it once.

Any other text is a branch, a tag or a commit in the current checkout,
whose repository is the one the checkout's `origin` resolves to. The
item reading wins an overlap, so a branch named only with digits is
given as `refs/heads/<name>`, and a digits-only commit prefix as a
longer hash. `add` refuses:

- a text that is none of these, as "`<source>` is not a PR reference,
  branch, tag or commit in this checkout";
- a remote-tracking branch, such as `origin/main`, which is neither a
  branch, a tag nor a commit of the checkout;
- a branch, tag or commit in a checkout whose `origin` does not
  resolve, telling an `origin` that `github-ref` refuses or cannot
  resolve from a lookup that failed;
- a reference with a host, owner or repository name that is not
  valid, and a short one in a checkout whose `origin` does not
  resolve, each naming the source;
- a pull request whose head cannot be fetched, as "cannot fetch pull
  request `<source>`" with git's error.

**Which plugins a source overrides.** `add` takes the files the source
changes — a pull request's against its base branch, a branch's, tag's
or commit's against the repository's default branch. Each changed file
belongs to the plugin whose root is the nearest folder above it, in
the source's tree, holding `.claude-plugin/plugin.json`, and that
manifest's `name` names the plugin. A changed file under no manifest
is skipped, and so is a plugin the source deletes. A source that
touches no plugin is refused. The whole plugin is copied as it stands
at the source's commit, not the changed files alone.

**Conflicts.** `add` checks every source before it writes anything:

- Two sources touching the same plugin are refused, with exit 3.
- A plugin already overridden from another source is refused, with
  exit 4, unless `--replace` is given.
- A plugin overridden from the same source is replaced without
  `--replace`, which is how a new push is picked up.

A conflict names the plugin and both sources, and leaves the set as it
was.

**Where the fetches go.** Every fetch goes into a bare cache
repository, one per account and repository, at
`${XDG_STATE_HOME:-~/.local/state}/cc-tools/plugin-overrides-cache/<account>/<host>/<owner>/<repo>.git`.
Nothing is fetched into your checkout, which gains no object and no
ref from any source, a pull request of its own repository included.
Fetches from a remote authenticate through `gh`'s git credential
helper.

Each plugin is written into a staging folder inside the set and
renamed into place, so a session that reloads its plugins meanwhile
never loads a partly written one, though it can find the plugin
briefly absent.

**Pruning.** `prune` judges each override:

| The override's source | What `prune` does |
| --- | --- |
| A pull request merged into the default branch | Clears it, and says so. |
| A pull request closed without merging | Clears it, and says so. |
| A pull request merged into another branch | Keeps it, warning and naming that branch. |
| An open pull request whose head moved past `commit` | Keeps it, warning that it is stale; `add` the source again to pick the new head up. |
| A branch, tag or commit whose `commit` is on the default branch | Clears it, and says so. |

Merged means merged into the repository's default branch, whether or
not the installed marketplace has picked the change up yet. A pull
request merged into another branch has not reached what a marketplace
installs from, so its override is still the only way to run it. The
ancestry test for a branch, tag or commit holds because these
repositories never squash merge: a squash would put the change on the
default branch under another commit.

`prune` fails loud. When it cannot judge an override — `gh` or the
remote is still unreachable after the retries, `gh`'s answer cannot be
read, or the ancestry test itself fails — it clears nothing, not even
the overrides it could judge, names each one it could not and why,
and exits 1. Guessing either way would be wrong: keeping silently
leaves a session on a plugin that may have been superseded, and
clearing drops one that may still be needed.

**Exit statuses.**

| Exit | Meaning |
| --- | --- |
| 0 | Done. |
| 1 | A failure; stderr names it. |
| 2 | A usage error, an invalid `--as` name or a malformed reference included; nothing was done. |
| 3 | `add`: two of the sources touch the same plugin; nothing was written. |
| 4 | `add`: a plugin is overridden from another source and `--replace` is absent; nothing was written. |

**The plugin's data folder.** Claude Code gives an override a data
folder of its own, `<config-dir>/plugins/data/<name>-inline`, separate
from the installed plugin's. It is empty the first time the override
loads, so the override starts without the state the installed plugin
has built up, and every source of that plugin shares it: replacing an
override from one pull request with one from another keeps the data.
`clear` and `prune` leave it alone.

### Finding the config directory

`claude-home` takes no arguments and prints the absolute path of the
config directory: `CLAUDE_CONFIG_DIR` when it is set and not empty,
and `~/.claude` otherwise. A relative `CLAUDE_CONFIG_DIR` is taken from
the current directory. It exits 1 with a message when `CLAUDE_CONFIG_DIR` and
`HOME` are both unset or empty. It is on `PATH` inside every session
that has this plugin enabled, so a skill or an agent of any plugin can
find per-account files by running it; `~/.claude` spelled out is the
wrong directory under `--as`.

### Watching context use and compaction

Every session with this plugin enabled gets a status entry, beside
whatever status line you have configured:

```text
ctx 84k/200k (42%) · compacted auto 182k→31k · precomputed 150k→28k
```

Token figures are in thousands, rounded. The parts are joined by ` · `,
and a part with nothing to show is left out, so the entry is absent
altogether until one of them has something:

- **Context** — the tokens the main conversation holds, the size of its
  context window, and the percent of the window in use as Claude Code
  reports it. It reads `ctx 84k/200k`, with no percent, while Claude
  Code reports none, and is left out before the session's first
  response and whenever the figures cannot be read.
- **Compaction** — the main conversation's latest compaction: what
  triggered it — `manual`, `auto` or `plugin` — and the tokens before
  and after, with `-` for a figure Claude Code did not give. It is left
  out until the session's first compaction.
- **Precompute** — the latest compaction Claude Code prepared ahead of
  need, with the tokens it ran over and the tokens it would leave. A
  precompute replaces nothing in the conversation: Claude Code keeps
  the result for the next compaction, which uses it only if the
  conversation still holds what the precompute ran over. So this part
  is a forecast, and the next compaction to complete drops it, whether
  or not that compaction used it. A precompute that lacks either figure
  leaves the part as it was.

A compaction or precompute that Claude Code skipped changes no part,
and neither does anything a subagent does: the entry describes the main
conversation only.

The entry is redrawn when a turn of the main conversation ends and
when a compaction or precompute of it completes, so during a long turn
the context part still shows the figures from the end of the turn
before.

`/cc-context-status [on|off]` turns the entry off and on for the
session: `off` clears it, `on` draws it again, and no argument flips
it. Each answers with the state it left, `context status entry: on` or
`context status entry: off`; any other argument changes nothing and is
answered with a usage line. While the entry is off the plugin goes on
following compactions, so turning it back on shows the latest figures.
The entry is on at the start of every session.

### Loading the global rules

`/cc-tools:cc-all` runs `claude-home` and reads the `CLAUDE.md` in the
directory it prints and every file it includes, directly or through
another included file. Run it at the top of a session where you want
the global principles genuinely in context rather than nominally in
effect.

### Finding out what changed

Which you want depends on whether you are asking about the harness or
about your own filed issues:

- `/cc-tools:cc-whats-new` reports what changed in Claude Code since
  the skill last ran, **filtered to the topics you configured**, and
  drops changelog lines none of them names. Takes an optional
  `--since YYYY-MM-DD` to widen the window for one run. A typical run:
  it reads the watermark, diffs the upstream CHANGELOG forward from
  your last version, searches issues on every configured topic, prints
  the report — offering what it found as candidates to track — and
  advances the watermark.
- `/cc-tools:cc-watchlist` reports which of the upstream feature
  requests and bugs your topics list names are still open and which
  have shipped, with the closure date, one group per topic. Pass extra
  issue numbers as arguments to fold them into one run without editing
  the list.

### Widening the topics list

`/cc-tools:cc-suggest-topics` is the one skill that mines the machine
for topics to track. It reads your **global** Claude configuration —
settings, installed plugins and marketplaces, the always-loaded
rules — from the config directory `claude-home` prints, derives
candidate topics from the harness surfaces it finds there, and shows
each one with the file and key it came from, so you can tell a claim
about your own setup from a topic the skill invented. It appends only
what you accept. A candidate that restates a topic you already track
under different wording becomes a proposal to rename that topic to the
broader term instead, carrying its issue numbers over — and that rename
takes its own yes. Decline everything and no topic changes.

## What it deliberately does not do

- **`cr` does not validate a layer's keys.** It refuses what `jq`
  cannot merge — a layer that is not valid JSON, a key whose type
  differs between layers — and nothing more: the merged file goes to
  `claude --settings` as it stands, so an unknown or ill-typed key
  fails the way `claude` fails on any bad settings file, and the keys a
  layer may hold are Claude Code's to define.
- **The resolver does not run `claude` without cc-tools.** A missing
  or disabled cc-tools is an error, never a plain `claude` launch.
- **The deploy hook does not touch your profile.** It writes
  `~/.local/bin/cr` and nothing else; putting that directory on `PATH`
  and removing an older `cr()` function are yours.
- **`cr --as` does not create an account.** It refuses a name with no
  account directory; `cr-account-add` makes one.
- **`cr` does not launch on a fallback.** A missing tool, an `origin`
  it cannot resolve, a prune that cannot judge an override and an
  account with no token each refuse the launch, with the failing
  command's own error above `cr`'s line where it gave one. A session
  launched on a substitute would look like one launched as asked.
- **Plugin overrides are never installed.** An override is a folder
  `cr` hands to `claude --plugin-dir`; no marketplace, no installed
  plugin and no settings file changes, and clearing the override is all
  it takes to go back.
- **The link skills do not decide what an account shares.** The
  whitelist does, and nothing here writes it. `cr-account-remove`
  deletes symlinks only, never a real file, a real directory or the
  account directory itself.
- **`cr` does not log in to GitHub.** It reads an account's token and
  nothing more: it never runs `gh auth` or the device flow, and never
  writes to the keychain. Neither `cr` nor `cr-account-links` reads or
  changes your default keychain, the keychain search list, `gh`'s own
  stored logins or `GH_CONFIG_DIR` — each names the account's keychain
  by its full path. `gh` keeps its own logins in the default keychain
  and can write nowhere else, which is why the per-account token
  reaches it through `GH_TOKEN` rather than through a `gh` config
  directory per account.
- **The context status entry does not touch your status line.** It is
  an entry of its own beside it, and the plugin reads and writes no
  settings file for it. Nothing remembers that you turned it off,
  either: the next session starts with it on.
- **It does not decide what your rules should say.** `cc-all` loads
  the config directory's `CLAUDE.md`; authoring it is yours.
- **The topics list is hand-maintained.** Past the starter set that
  seeds it, nothing reaches it on your behalf: the watchlist discovers
  nothing, and every other write asks first. An issue nobody added is
  an issue neither reporter will mention.
- **The reporting skills do not read your machine.** `cc-watchlist`
  and `cc-whats-new` consult your settings, installed plugins and
  hooks for nothing, so a surface this machine exercises but your
  topics do not name goes unmentioned in their reports. That is the
  trade: the tools report, you curate. `cc-suggest-topics` is the one
  place those surfaces are read, and it only proposes — you run it
  deliberately, and it writes nothing you did not accept.
- **Suggestions come from configuration, not from use.** The candidates
  are derived from what the machine is configured for; no transcript
  history and no usage frequency stands behind them, so a surface you
  set up once and never exercise is proposed exactly like one you hit
  daily.
- **Nothing removes a topic.** Every write that touches an entry
  already in the file takes its own yes and drops nothing, so a tracked
  topic that has stopped mattering stays until you delete it by hand.
  The one exception is a list that exists but cannot be read: the skill
  that met the denial offers to seed a fresh one, and says that
  accepting may overwrite a list it could not see.
- **The topics list is machine-wide.** It lives under your user config
  directory, and no repo-local layer sits over it, so every repo you
  run these skills in reports on the same topics — including the ones
  that matter in one repo and nowhere else. For the same reason the
  suggester reads only the global rung of your Claude configuration and
  never a repo-local `.claude/settings.json`: a candidate derived from
  one repo's settings would have nowhere repo-local to be written.
