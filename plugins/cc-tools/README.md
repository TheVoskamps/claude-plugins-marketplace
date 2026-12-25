# cc-tools

Tools for running Claude Code itself: launch a session named after the
repo it runs in, under a named account when you keep more than one,
with settings layers for this machine, that account, the repo's owner
and the repo itself merged on top of your global ones, and with plugins
from unmerged pull requests and branches loaded over the installed
ones; load the global rules a session should be working under; see how
full the session's context is and what each compaction did to it; and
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
  changes every running session at once. An account can hold a GitHub
  token of its own, which `cr --as <name>` hands to that session alone.
- **Trying an unmerged plugin change means installing it.** A change
  can span several plugins on separate pull request branches, and one
  checkout holds one branch, so `claude --plugin-dir` on a checkout
  cannot combine them. `cr` loads a set of plugin overrides, each taken
  from a pull request, branch, tag or commit, over the installed
  plugins of the same names.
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
  name through it, and refuses to launch without it. The plugin
  override script reads pull requests and default branches through it,
  and refuses to start without it. The skills that report on upstream
  Claude Code read `anthropics/claude-code` through it.
- **Claude Code 2.1.280 or later**, if you want `cr`. That is the
  first version that loads a folder of plugins named in
  `CLAUDE_CODE_PLUGIN_DIRS`, which is how `cr` loads plugin overrides.
  `cr` refuses to launch on an older one, whether or not the launch
  loads an override.
- **The `github-tools` plugin, installed and enabled**, if you want
  `cr` or the plugin override skills. Its `github-ref` is what turns
  the repo's `origin` into a host, owner and name, and what the
  override script resolves each source with; that script refuses to
  start without `github-ref` on `PATH`. It is installed with cc-tools
  as a dependency; under `--as <name>` it has to be enabled for that
  account.
- **`jq`**, if you want `cr` or the plugin override skills. The
  resolver at `~/.local/bin/cr` reads `claude plugin list --json`
  through it to find where the enabled cc-tools is installed, the
  launcher merges the settings layers with it, and the override script
  reads GitHub's answers and its markers with it; each refuses with a
  message on stderr without it, rather than guessing a path, launching
  with the layers dropped or acting on an answer it could not read.
- **mikefarah `yq`, v4 or higher**, if you want `cr`, the plugin
  override skills or the account link skills. `cr` reads the cc-tools
  config with it, the override script its markers, and the link skills
  the whitelist; each exits 1 naming `yq` when it is missing, or when
  the `yq` on `PATH` is another tool or an older version. `cr` refuses
  that way on every launch, config file or no.
- **macOS's `security`**, if you want `cr` or the plugin override
  skills. It is what reads an account's GitHub token, and each refuses
  to start without it on `PATH`, whether or not the launch names an
  account.
- **The `sdlc` plugin, enabled**, if you want `cr --issues`,
  `cr --orchestrate` or `cr --orchestrate-groom`. They name the session
  with its `/sdlc:orchestrate-slug`, and the last two start its
  `/sdlc:orchestrate` and `/sdlc:orchestrate-groom`. cc-tools does not
  install it for you, because an install would reach every cc-tools
  user for flags most never pass, and `cr` does not check for it. Under
  `--as <name>` it has to be enabled for that account.
- **A whitelist at `~/.claude/.cc-tools/account-symlinks.yml`**, if you
  want the account link skills. The plugin ships none and never writes
  it; its shape is under "Managing an account's links" below.
- **`curl`, with `security` and `jq`**, if you want an account to hold
  a GitHub token of its own. The token lives in a macOS keychain:
  `cr-account-links gh-login` needs all of them to store it, and exits
  1 naming each one missing before it creates or contacts anything;
  `cr --as <name>` reads it with `security`.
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
- **The plugin override sets and their cache repositories**, under
  `${XDG_STATE_HOME:-~/.local/state}/cc-tools/plugin-overrides/` and
  `plugin-overrides-cache/`, which only `cr-plugin-override` writes. An
  override stays until it is cleared or pruned; nothing here removes a
  cache repository.
- **Temporary files under `${TMPDIR:-/tmp}`**, named `cr.` and a random
  suffix, which `cr` creates for an inline design `--settings` object
  and for the naming run's stderr, and removes when it exits, and a
  directory there named `cr-plugin-override.` and a random suffix,
  which `cr-plugin-override` removes when it exits.
- **A `.git` directory in the directory `cr` is started in**, when that
  directory is outside any repo and `--cr-strict` is not given. `cr`
  removes it when it exits.
- **The config directory's `logs/`**, which `cr` creates when absent,
  and in it the debug log `cr` has each session write, under the name
  `cr` composes for the session, which nothing here removes. The
  context status entry adds a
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
   [--remote-work rc|slack|none]
   [--issues | --orchestrate | --orchestrate-groom]
   [<issue>… | <name-word>…] [<claude-argument>…]
```

`--cr-strict`, `--as <name>`, `--design`, `--name-prefix <text>`,
`--plugin-overrides`, `--no-plugin-overrides` and
`--remote-work <value>`
are `cr`'s own flags, and come first, in any order. At most one of
`--issues`, `--orchestrate` and `--orchestrate-groom` follows them, and
names the session after the issues given, per "Naming a session after
issues" below. Without one, the arguments before the first
`-`-prefixed one are name words, which joined with spaces come ahead
of the repo's name — `cr fix the bug` in a clone of
`my-repo` names the session `fix the bug my-repo`; with no name words
a `%b%d-%H:%M` date stamp takes their place. `--design`,
`--orchestrate` and `--orchestrate-groom` each put a prefix of their
own in front of the name, per "Marking the session's modality" below.
That first `-`-prefixed
argument and everything after it go to `claude`, after the
arguments `cr` adds itself, so a flag of `cr`'s own after the first
name word, or after an issue flag's issues, is `claude`'s and not
`cr`'s. They arrive as typed, except a session name among them when
the session has a modality. The repo name is the last
path component
of the `origin` URL without `.git`, or `(local)` when there is no
`origin`. Outside any repo, `cr` runs `git init` in the current
directory so the session has a repo, and removes that `.git` again
when the session ends, on an interrupt or a termination included;
`--cr-strict` before the first name word refuses instead, and also
refuses a repo with no `origin`. Outside a repo `cr` prints none of
git's own error. When git's check for a repo fails for any other
reason, `cr` refuses the launch and shows git's error, rather than
running `git init` inside a repo git could not read. A signal that
arrives while `claude` runs is `claude`'s to handle: when `claude`
survives it, `cr` cleans up once `claude` returns and exits with
`claude`'s status. The session
gets Claude Code's remote control unless `--remote-work` says
otherwise, per "Working a session remotely" below, a debug log under
the config directory's
`logs/` with the name `cr` composes for the session, and `Grep` and
`Glob` allowed without
a prompt; `cr` creates that `logs/` when it is absent, and refuses to
launch when it cannot. When
`GIT_CONFIG_GLOBAL` is unset and `~/.gitconfig-claude` is readable,
`cr` exports it pointing there, so git inside the session reads that
file as its global config.

**What `cr` checks before anything else.** `cr` checks every
prerequisite it has together, at the start and whatever its flags, so
that no launch fails halfway for want of one: `HOME` set; `claude`,
`git`, `gh`, `jq`, `yq` and `security` on `PATH`; a `yq` that is
mikefarah's, v4 or higher; and Claude Code 2.1.280 or later. It
refuses with exit 1 and one line naming each one missing:

```text
cr: cannot start: yq is not on PATH; Claude Code is 2.1.250, older than 2.1.280
```

It needs the `github-tools` plugin as well, per "Repository identity"
below.

**The environment `cr` refuses to start in.** `cr` sets each of these
variables itself, so one it inherits would change what the launch
uses without the command line saying so. It refuses with exit 1,
naming the variable, when it is started with:

- `CLAUDE_CODE_PLUGIN_DIRS` set, whether plugin overrides are on or
  off.
- `CLAUDE_CONFIG_DIR` set, with or without `--as`. The account is
  named with `--as` and by nothing else.
- `GH_TOKEN` or `GITHUB_TOKEN` set, except under `--as <name>` for an
  account that holds a GitHub token of its own, per "Acting on GitHub
  as the account" below.

The launcher in the plugin, `bin/cr`, accepts one inherited
`CLAUDE_CONFIG_DIR`: `~/.claude.<name>` under `--as <name>`, which is
what the resolver an earlier cc-tools deployed exports before it runs
the launcher. So `cr --as <name>` keeps working until the deploy hook
has replaced that resolver.

**Running under an account.** `cr --as <name>` exports
`CLAUDE_CONFIG_DIR=~/.claude.<name>` for the launch, so `claude` reads
and writes that account's directory, the debug log lands in its
`logs/`, and the account's settings layer applies. A name holds only
ASCII letters, digits, `_` and `-`, and is neither `backup` nor
`default`. `backup` is reserved so that a `~/.claude.backup.<stamp>`
directory is never an account, and `default` because it names the
plugin override set of a launch without `--as`; `~/.claude.default` is
never an account. Neither is a
plain file such as `~/.claude.json`, since the account
directory must already exist, as a directory or a symlink to one;
`cr` creates none, and `/cc-tools:cr-account-add` does. Before the
first name word `cr` refuses each of these with a message and exit 1,
launching nothing: `--as` with no name, an invalid name, a name with
no account directory, a second `--as`, and `--as=<name>` in place of
`--as <name>`. Without `--as`, the session runs in `~/.claude`.

**Acting on GitHub as the account.** When the account holds a GitHub
token of its own, `cr --as <name>` exports it as `GH_TOKEN` for itself
and the session, replacing an inherited one. `gh` and
`gh auth git-credential` use `GH_TOKEN` ahead of the machine's active
login, so the session's `gh` commands and its git pushes act as that
account's GitHub user, whatever `gh auth switch` does elsewhere. An
inherited `GITHUB_TOKEN` stays as it is, and changes nothing: `gh`
reads it only where there is no `GH_TOKEN`. `cr`
reads the token before it resolves the repository identity, so that
lookup runs as the same user. The account opts in by holding the
keychain "Giving an account its own GitHub token" below describes;
when macOS has that keychain locked, it asks for its password. When
the keychain is there and `cr` cannot read a token from it — a
cancelled unlock and an empty token included — `cr` exits 1 without
launching `claude`, printing:

```text
cr: --as: no gh token for <name> in <keychain>; log in with: cr-account-links gh-login <name>
```

An account with no such keychain, and a launch without `--as`, run
`gh` on the machine's own GitHub login: `cr` exports no `GH_TOKEN` and
runs no `security` command. So that the session's `gh` is on that
login and no other, `cr` refuses to start in both cases when `GH_TOKEN`
or `GITHUB_TOKEN` is set in its environment:

```text
cr: set in the environment: GH_TOKEN; unset it, since cr runs gh on the machine's own login here
```

No launch therefore hands the session a `GH_TOKEN` it inherited.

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
not apply, in a repo with no `origin`, in the directory `cr` ran
`git init` in, and when `gh` cannot resolve an `origin` on a host
other than `github.com` and `*.ghe.com`; the first two resolve
nothing, and the last says so on stderr.

An `origin` on `github.com` or `*.ghe.com` that `gh` cannot resolve
refuses the launch instead, with `gh`'s error above `cr`'s own line:

```text
cr: gh repo view could not resolve 'origin', <url>, which is on GitHub; launching nothing
```

A repository on GitHub has an identity, so launching it as `local`
would silently drop its owner and repo layers.

`cr` runs before any session exists, so no plugin's `bin/` is on its
`PATH`. It takes `github-ref` from the plugin override set when the
launch loads a `github-tools` override, and otherwise from the install
path that `claude plugin list --json` reports for the enabled
`github-tools@thevoskamps`, on every launch and before it resolves
anything: inside a repo with an `origin`, inside one with none, and
outside any repo. When the list cannot be read, or names no enabled
`github-tools`, `cr` exits 1 without launching, saying that cc-tools
needs the `github-tools` plugin installed and enabled. It does not
fall back to the `local` identity, because a session launched that way
would silently lose its owner and repo layers. Under `--as <name>` the
list is that account's.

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
value, and `cr` removes it when the session ends, on an interrupt or a
termination included. With no layer present `cr` writes nothing and
passes no `--settings`. `cr`'s `--settings`
precedes the arguments it passes through, and `claude` keeps only the
last `--settings` it is given, so one you pass replaces the layers for
that launch. Against your global `settings.json` the merged file lands
as any `--settings` does: list keys add to the global lists and scalar
keys override them.

**The config file.** `cr`'s own keys live in the cc-tools config,
`${XDG_CONFIG_HOME:-~/.config}/cc-tools/config.yml`, each prefixed
`cr-`. `cr` reads the file with mikefarah `yq` on every launch that
finds one, and never creates or writes it; with no file, every key
takes its default. It refuses each of these with exit 1, launching
nothing, and a message naming what is at fault:

- a config file that exists and cannot be read, or is malformed:
  unparseable, or not a single YAML mapping;
- a `schema-version` that is absent, not an integer, or below 1;
- a `cr-plugin-overrides` or `cr-plugin-overrides-confirm` that is not
  a boolean.

**Design mode.** `cr --design` adds a set of `claude` arguments you
keep for design sessions, and names the session with the prefix
`[Design]`, per "Marking the session's modality" below. The arguments
are the `cr-design-args` key of the
config file: one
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
`cr`'s own and before the ones you pass through, as written except a
session name among them, which gets the session's modality prefix.

A `--settings <value>` or `--settings=<value>` in the string is not
passed on, because `claude` honours one `--settings` and `cr` already
passes the merged file. Its value — a JSON object given inline, or
otherwise the path of a file holding one — becomes the last settings
layer instead, after the committed one, merged by the rules "The
merged file" above gives; with more than one, they apply in the order
written. With design settings and no other layer, `cr` writes the
merged file and passes it all the same.

Under `--design`, `cr` also refuses each of these with exit 1,
launching nothing, and a message naming what is at fault:

- a second `--design`;
- a `cr-design-args` that is not a string, or holds an unbalanced
  quote;
- a `--settings` in it with no value, or with one that is neither a
  JSON object nor a readable file holding a single one;
- a design settings key whose type differs from the same key's in
  another layer, named as any other layer conflict is.

**Working a session remotely.** `--remote-work <value>` chooses how
the session can be worked from somewhere other than its terminal:

- `rc` passes `--remote-control` to `claude`, which is Claude Code's
  own remote control. A launch without `--remote-work` gets the same.
- `slack` is for working the session from Slack through the
  `slack-remote-control` plugin. `cr` passes no `--remote-control`,
  passes
  `--dangerously-load-development-channels plugin:slack-remote-control@thevoskamps-remote-work`,
  and sets `SLACK_REMOTE_CONTROL=1` in `claude`'s environment, which
  tells the plugin that the session is to run in Slack.
- `none` passes neither flag, so the session has no remote control.

`slack` checks nothing about Slack. `cr` launches wherever it launches
without it, outside a git repo and in a repo with no `origin` included,
and refuses what it refuses without it, with the same messages: it does
not look for the plugin, for a repository the plugin can route or for a
Slack route. So a session launches also where Slack cannot work. When
the plugin is not installed, Claude Code says so at startup, showing
`plugin not installed` for the channel; any other reason the session
itself says, through the plugin.

Because the channel is loaded as a development channel, Claude Code
shows a "Development channels warning" at each `slack` launch, which
the person launching has to accept.

The channels flag reads every bare word after it as another channel.
`cr` therefore places it where an option always follows its one value,
so a prompt, the design arguments and the arguments you pass through
reach `claude` as they do without `slack`.

Only `slack` touches `SLACK_REMOTE_CONTROL`. Under any other launch
`cr` neither sets nor unsets it, so a value already in the environment
reaches `claude` as it is. The naming run of an issue flag gets neither
the channels flag nor the variable.

`cr` refuses each of these before it launches, with one line on stderr
and exit 1:

- a value other than `rc`, `slack` and `none`, or `--remote-work` with
  no argument after it; the line lists the values it takes;
- a second `--remote-work`;
- `--remote-work=<value>` in place of `--remote-work <value>`.

**Naming a session after issues.** `--issues`, `--orchestrate` and
`--orchestrate-groom` each take the arguments after them, up to the
next `-`-prefixed one, as issues of the repo, each `N` or `#N`, at
least one. The session is then named for what the issues are about
rather than by name words:

```text
cr --issues 887                          Add cr design mode #887 my-repo
cr --name-prefix wip --issues 887 '#12'  wip: Tidy the cr launcher #887 #12 my-repo
```

The name is `<slug-line> <repo>`, or `<text>: <slug-line> <repo>` with
`--name-prefix <text>`, under every one of the issue flags, after the
prefix of the session's modality when it has one, per "Marking the
session's modality" below. `<slug-line>` is what the `sdlc`
plugin's `/sdlc:orchestrate-slug <issue>…` prints for the issues in
the order given: a short phrase drawn from their titles, then each
issue as `#N`.

The issue flags differ in how the session starts:

- `--issues` starts it with no prompt.
- `--orchestrate` starts it with `/sdlc:orchestrate <issue>…` as its
  first prompt.
- `--orchestrate-groom` starts it with
  `/sdlc:orchestrate-groom <issue>…` as its first prompt.

The issues reach the prompt as you typed them, in the order given.
`--design` combines with each: the session gets the design arguments
and settings too.

*The naming run.* To get `<slug-line>`, `cr` runs `claude -p` on that
skill before it launches the session, so an issue flag costs one short
headless run first. It runs from the repo root and, under `--as`, in
the account's config directory with the `GH_TOKEN` `cr` exported, so
it reads the issues as the same account and GitHub user the session
runs as. It loads the same plugin overrides as the session, and starts
only after `cr` has pruned them, printed them and been given Enter.
It is a saved
session named `cr naming <issues> <repo>`, with `<issues>` each issue
as `#N` in the order given — `cr naming #887 #12 my-repo` — so it
appears in `/resume` under that name. That name has no modality
prefix, whatever the session's modality. The run is allowed
exactly the tool calls the skill makes, so it finishes without a
permission prompt, and it gets nothing else of the session's: no
settings layers, no design arguments and none of the arguments you
pass through.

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

**Marking the session's modality.** A design session, a grooming run
and an orchestrated run otherwise look alike in the prompt box, the
`/resume` picker and the terminal title. `cr` therefore puts the
modality's prefix, with one space after it, at the front of the
session name:

| Flags | Prefix |
| --- | --- |
| `--orchestrate`, with or without `--design` | `[Run]` |
| `--orchestrate-groom`, with or without `--design` | `[Groom]` |
| `--design` with neither of those | `[Design]` |
| none of these | none |

An orchestrate flag's prefix wins over `--design`'s, so no name
carries two. The prefix comes ahead of the whole name, the
`--name-prefix` text included:

```text
cr --design fix the bug                     [Design] fix the bug my-repo
cr --design                                 [Design] Dec24-10:15 my-repo
cr --design --issues 887                    [Design] Add cr design mode #887 my-repo
cr --design --orchestrate 887               [Run] Add cr design mode #887 my-repo
cr --name-prefix wip --orchestrate-groom 887
                                            [Groom] wip: Add cr design mode #887 my-repo
```

A session name you pass to `claude` yourself replaces the one `cr`
composes. In a modality `cr` puts the prefix in front of that name
too, and adds nothing else to it: `cr --orchestrate 887 --name foo`
names the session `[Run] foo`. It does so for each `--name <text>`,
`--name=<text>`, `-n <text>` and `-n<text>` among the arguments
you pass through and among the `cr-design-args` ones. With no
modality, such a name reaches `claude` as typed.

The debug log keeps the name `cr` composes, prefix included, whatever
name you pass to `claude`.

`cr` reads the `cr-design-args` arguments and the ones you pass
through as the one list `claude` receives. A session name in a
combined short flag, such as `-cn foo`, gets no prefix. Otherwise `cr`
takes the list as `claude` does:

- A bare `--` ends the options, so nothing after it is prefixed. One
  in `cr-design-args` ends them for the arguments you pass through as
  well.
- The argument after `--name` or `-n` is its value whatever it is, a
  `--` included, so in `--name -- -n a` both `--` and `a` are names
  and the options have not ended. A `--name` that
  ends `cr-design-args` takes the first argument you pass through.
- A `--name` or `-n` with no argument after it reaches `claude` as
  typed.
- The value of another option that `cr` knows to require one is no
  session name, however it is spelled: the text of
  `--append-system-prompt "-n foo"` reaches `claude` as typed.

To tell such a value from a session name, `cr` carries the `claude`
options that require a value. `claude --help` omits some options, so
the value of one `cr` does not know, when it is spelled like a session
name, gets the prefix.

**How `cr` reaches the shell.** The launcher lives in the plugin as
`bin/cr`, which puts it on `PATH` inside sessions — but the plugin
cache path changes with every cc-tools version, so nothing in a shell
profile can name it. What the shell runs is a resolver, deployed to
`~/.local/bin/cr`, that carries no launcher logic beyond what choosing
the `bin/cr` to run takes. It asks
`claude plugin list --json` where the enabled `cc-tools@thevoskamps` is
installed and execs that install's `bin/cr` with its arguments
unchanged, so a
cc-tools update reaches the very next `cr` with nothing redeployed.
When plugin overrides are on and the account's override set holds
`cc-tools`, it execs that override's `bin/cr` instead, and asks for no
plugin list.

Choosing takes some of what the launcher reads. The resolver exports
`CLAUDE_CONFIG_DIR` from `--as`, so the plugin list answers for the
account being launched. It reads `--plugin-overrides` and
`--no-plugin-overrides`, wherever they stand among `cr`'s leading
flags. And it reads `cr-plugin-overrides` from the config file. It
accepts and refuses each exactly as `bin/cr` does, so a bad `--as`, a
malformed config file or both override flags at once fails the same
way whichever of the two meets it first. To find those flags it steps
over `--remote-work` and the argument after it without reading the
value: it refuses no use of `--remote-work` and prints nothing about
one, which is `bin/cr`'s to do. It also refuses to start with
`CLAUDE_CODE_PLUGIN_DIRS` or `CLAUDE_CONFIG_DIR` set in its
environment, and checks its own prerequisites together before any
other work: `HOME` set, `claude`, `jq` and `yq` on `PATH`, and a `yq`
that is mikefarah's, v4 or higher.

When it refuses, no enabled cc-tools is installed, or the plugin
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

The hook that runs is the loaded cc-tools' own. A session with
cc-tools overridden therefore deploys that override's resolver as
`cr`, for every account and every shell on the machine, and the next
session without the override restores the installed one. Each says so
through the same `systemMessage`.

### Loading plugins from unmerged work

`cr` loads an account's **override set** over the installed plugins: a
folder of plugins, each taken from a pull request, a branch, a tag or a
commit. A plugin in the set takes precedence over an installed plugin
of the same name for that session, and the installed copy is left as it
is. `cr` hands the set to `claude` in `CLAUDE_CODE_PLUGIN_DIRS`.

```text
/cc-tools:cr-plugin-override-add 925   override every plugin pull request 925 touches
cr                                     prune, print the overrides, wait for Enter, launch
/cc-tools:cr-plugin-override-clear     go back to the installed plugins
```

A change to the set reaches the next `cr` launch, not the session it
was made in.

**Where the set lives.** Each account has its own, where `<state>` is
`${XDG_STATE_HOME:-~/.local/state}/cc-tools` and `<account>` is the
`--as` name, or `default` for a launch without `--as`:

- `<state>/plugin-overrides/<account>/` is the override set, with one
  folder per overridden plugin, named by the `name` in the plugin's
  manifest.
- `<state>/plugin-overrides-cache/<account>/<host>/<owner>/<repo>.git`
  is a bare repository per source repository, which every fetch goes
  into. Nothing is fetched into your checkout: it gains no object and
  no ref from any source, a pull request of its own repository
  included.

Each override folder holds the plugin's complete tree at one commit and
a marker, `.cr-plugin-override.yml`, with these keys:

- `source` — the source as you gave it.
- `kind` — `pr`, `branch`, `tag` or `commit`; `pr` for a source given
  as an issue.
- `repository` — `<host>/<owner>/<repo>`, spelled as GitHub returns it.
- `commit` — the full commit the plugin was taken from.
- `ref` — `refs/pull/<N>/head` for a pull request, the full ref of a
  branch or a tag, and the full commit for a commit.
- `url` — the address the source was fetched from.

Two overrides come from the **same source** when their `repository`
and `ref` are the same. A pull request and an issue it closes are
therefore one source, as is one pull request spelled in two letter
cases.

**Sharing `default`'s overrides with an account.** Once `default`'s
override folder and cache folder exist, make both of the account's
symlinks to them:

```text
ln -s default <state>/plugin-overrides/<account>
ln -s default <state>/plugin-overrides-cache/<account>
```

Every write goes through the links and never replaces one.

**Managing the set.** The script is `cr-plugin-override`, and each
subcommand has a skill that runs it and relays its output:

```text
cr-plugin-override [--as <name>] add [--replace] <source>…
cr-plugin-override [--as <name>] clear [<plugin>…]
cr-plugin-override [--as <name>] list
cr-plugin-override [--as <name>] prune
```

- `/cc-tools:cr-plugin-override-add <source>…` overrides each plugin
  each source touches. When a plugin is already overridden from another
  source, it asks before it replaces that override.
- `/cc-tools:cr-plugin-override-clear [<plugin>…]` removes the named
  overrides, or every one with none named. When a name has no override,
  it removes nothing and exits 1, naming each such name.
- `/cc-tools:cr-plugin-override-list` prints one line per override: the
  plugin, `source`, `kind`, `repository` and `commit`, separated by
  tabs.
- `/cc-tools:cr-plugin-override-prune` clears the overrides that are
  done with, per "What `prune` clears" below.

Each skill runs only when you type it; a model cannot invoke one.
`clear` and `prune` act without asking first.

The script works on the set of the account `--as <name>` names, by the
rule `cr` applies to `--as`. Without `--as` it works on `<name>`'s set
when `CLAUDE_CONFIG_DIR` is `~/.claude.<name>`, which is what a session
launched with `cr --as <name>` has, and on `default`'s when the
variable is unset. It refuses any other `CLAUDE_CONFIG_DIR`, `~/.claude`
included, naming the value. Under `--as`, `gh` runs on the token in the
account's keychain, or, for an account with none, on the machine's own
login with `GH_TOKEN` and `GITHUB_TOKEN` unset. Like `cr`, it checks
its prerequisites together before any other work and names each one
missing: `HOME` set, and every tool it runs on `PATH`, `github-tools`'
`github-ref` included. Inside a session with both plugins enabled the
script and `github-ref` are on `PATH`; from a shell of your own they
are in the `bin/` of each plugin's install path.

**What a source is.** `add` takes each source as the first of these it
fits:

- A pull request, in any form `github-ref item --type pr` accepts: `N`,
  `#N`, `repo#N`, `owner/repo#N`, `host/owner/repo#N` or a pull URL.
- An issue, as its URL or in any of those forms, since GitHub numbers
  issues and pull requests in one sequence. It stands for the one open
  pull request whose closing reference names it. `add` refuses an issue
  that no open pull request closes, or that more than one does, listing
  the closing pull requests it found.
- A branch, a tag or a commit of the current checkout, which need not
  be pushed. Its repository is the one the checkout's `origin` resolves
  to, and `add` refuses it when `origin` does not resolve.

A text that reads both as a pull request and as a branch is the pull
request: give a branch named only with digits as `refs/heads/<name>`,
a tag as `refs/tags/<name>`, and a digits-only commit prefix as a
longer hash. A text that is none of these is refused:

```text
cr-plugin-override: `<source>` is not a PR reference, branch, tag or commit in this checkout
```

**What `add` does.** For each source it:

- Resolves the source to a commit: a pull request's head, fetched from
  the pull request's own repository, so one opened from a fork works.
- Finds the plugins the source touches. The changed files are those
  that differ between the commit and its merge base, with the pull
  request's base branch, or with the repository's default branch for a
  branch, tag or commit. A changed file belongs to the plugin whose
  root is the nearest folder above it holding
  `.claude-plugin/plugin.json`. A changed file under no manifest is
  skipped, as is a plugin the source deletes, and a source that touches
  no plugin is refused.
- Checks every conflict before it writes anything. Two sources that
  touch one plugin exit 3. A plugin already overridden from another
  source exits 4, unless `--replace` is given. An override from the
  same source is replaced without `--replace`, which is how a new push
  is picked up. Each conflict names the plugin and both sources.
- Writes each plugin's tree at the commit, with its marker, and renames
  it into the set whole. A session that runs `/reload-plugins`
  meanwhile never loads part of a plugin, though it can briefly find
  the plugin absent.

Its other exit statuses are 0, 1 for a failure, with stderr naming it,
and 2 for a usage error, with nothing done.

**Where a source is fetched from.** A source whose repository is the
one the checkout's `origin` resolves to is fetched from the address
`origin` has, SSH or HTTPS. Any other is fetched from
`https://<repository>.git`. Every fetch runs on your own git
configuration and whatever login git has for that address, with or
without `--as`: the script hands git no credential helper and no
address rewrite. `prune` fetches from the address in the marker, in any
directory. Every `gh` call and every fetch from a remote that the
script makes is retried twice, ten seconds apart, before it counts as
failed, and the refusal quotes the last attempt's error.

**What `prune` clears.** For each override:

- A pull request merged into its repository's default branch is
  cleared, whether or not the installed marketplace has picked the
  merge up.
- A pull request closed without merging is cleared.
- A pull request merged into another branch is kept, with a warning
  naming that branch.
- A pull request whose head has moved past the marker's `commit` is
  kept, with a warning that it is stale. Add the source again to update
  it.
- A branch, tag or commit is cleared when the marker's `commit` is on
  its repository's default branch.

`prune` names each override it clears and says why. It judges every
override before it clears any, so when GitHub or a remote is still
unreachable after the retries it changes nothing and exits 1, naming
what it could not reach.

**What a launch does with the set.** With overrides on, `cr`:

- Runs `cr-plugin-override prune`, and refuses the launch when it
  fails, so no session starts on a set `cr` could not check.
  `--no-plugin-overrides` launches without the set.
- Refuses the launch when the prune cleared the `cc-tools` override the
  running `cr` came from, and says to relaunch, or to add another
  `cc-tools` override and relaunch.
- Prints each remaining override on stderr, as its plugin, source and
  commit, and, unless `cr-plugin-overrides-confirm` is `false`, waits
  for Enter before it launches. It refuses when stdin ends without
  one.
- Sets `CLAUDE_CODE_PLUGIN_DIRS` to the set for `claude`.
- Runs `github-ref` from an overridden `github-tools`, and
  `cr-plugin-override` from an overridden `cc-tools`.

With no plugin in the set, `cr` prints nothing about overrides and does
not wait. With overrides off, `cr` runs no prune. With overrides off,
or the set empty or absent, `cr` builds the `claude` command line and
environment it builds without this feature.

**Turning overrides on and off.** These keys of the config file
decide, each a boolean that is `true` when absent:

- `cr-plugin-overrides` — whether `cr` loads the override set.
- `cr-plugin-overrides-confirm` — whether `cr`, having printed the
  overrides it is about to load, waits for Enter.

`cr --plugin-overrides` and `cr --no-plugin-overrides` decide for one
launch, whatever `cr-plugin-overrides` says. `cr` refuses both at once.

**What an override does not carry over.**

- **The plugin's data.** An override uses a Claude Code data folder of
  its own, `<config-dir>/plugins/data/<name>-inline`, separate from the
  installed plugin's. It is empty the first time the override loads,
  and every source of that plugin shares it. `clear` leaves it alone.
- **A plugin your managed settings decide.** A plugin that managed
  settings force on or off cannot be overridden: Claude Code loads the
  installed one, or none, whatever the set holds.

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
  directory whose name passes the rule `--as` applies, so neither a
  backup directory nor `~/.claude.default` is listed.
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

This is optional, and most accounts need none: an account without a
token uses the machine's active `gh` login, as every session did
before. It is for a machine that holds more than one GitHub user —
your own and one Claude works as, say — where a session should write
to GitHub as the user its account stands for. It covers `github.com`
only, and needs macOS.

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

To undo it, delete `~/.claude.<name>/gh/`: the account goes back to
the machine's active `gh` login. That leaves the token valid at
GitHub: revoke it in the GitHub user's settings, under the GitHub CLI
authorization.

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
