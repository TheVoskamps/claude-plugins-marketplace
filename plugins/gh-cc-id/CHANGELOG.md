# gh-cc-id changelog

## 0.4.1 — 2026-12-18

A `github-ref` that fails is no longer read as a `github-ref` that
refuses. Before, any non-zero exit of it counted as "not a valid host,
owner or repository", so a machine where `github-ref` could not run
reported bad arguments and invalid config keys.

- The mint command, the owner checks of the App scripts and the
  config-key check exit 1, showing `github-ref`'s own error, when it
  fails other than by refusing. Exit 2, and exit 4 for a config key,
  now mean a refusal alone.
- `grant-write.sh` blocks the command, with `github-ref`'s error as
  the reason the agent is shown, when `github-ref` fails on a word of
  the command or on a config key.
- The `git` shim shows `github-ref`'s error above its own refusal.

The plugin also finds `github-ref` when it is loaded as a plugin
override, the copy `cc-tools`' `cr` loads from a folder of plugins.
Before, an override whose set held no `github-tools` looked for the
installed one as if it were installed itself, found nothing, and wrote
no grant.

- With `github-ref` not on `PATH`, an override whose override set
  holds no `github-tools` takes the one installed from the
  `thevoskamps` marketplace under the config directory. The set's own
  `github-tools` still comes first.
- `grant-write.sh` blocks a listed agent's command that could name a
  pull request, by a URL or a `<host>/<owner>/<repo>#<n>` word, when
  it finds no `github-ref` anywhere, and says so. Before, the command
  ran in the default role with no message.

## 0.4.0 — 2026-12-09

The plugin can now apply its identities to a session. A session
launched with the environment `gh-cc-id-session-env` prints runs every
`gh` and `git` call as the App the config names for the repository the
call is about, and as you where it names none. A session launched
without it behaves as before.

- `gh-cc-id-session-env` is new. A launcher runs it before the session
  exists. It prints `PATH` with the plugin's `shim/` directory first,
  `GH_CC_ID_REAL_GH`, `GH_CC_ID_REAL_GIT`, a random `GH_CC_ID_SESSION`,
  and `GIT_CONFIG_*` pairs that, for each host with an entry naming
  Apps, clear the inherited credential helpers, then set
  `gh-cc-id-app-git-credential-helper` and the real
  `gh auth git-credential`, and set `useHttpPath` for that host alone.
  It prints nothing and exits non-zero on an absent, malformed,
  invalid or `schema-version: 1` config.
- A `gh` shim is new. It works out the host, owner and repository each
  call is about as `gh` itself would, runs the mint command with
  `--dry-run`, and runs the real `gh` as you when no App applies, with
  a minted token when one does, and not at all when the mint fails. It
  never chooses a role.
  - `gh api` runs with `GH_HOST` set to the target's host, and its
    `{owner}`, `{repo}` and `{branch}` placeholders are filled from
    the checkout whatever `--hostname` names. A call whose filled
    `--field` value would read as `@<file>`, a number, `true`, `false`
    or `null` is refused.
  - A `gh api graphql` call is read by its `owner=` and `repo=` fields,
    or `name=` for the repository, and `gh repo` verbs by the
    repository their first argument names.
  - A call that names no owner, run where no checkout gives one, runs
    as you.
  - `gh auth token` prints the App's token. Every other `gh auth` verb
    runs as you, so `login`, `logout`, `refresh`, `switch` and
    `status` act on your own login.
  - The checkout's repository is looked up once per origin URL per
    session and cached under the state directory.
- A `git` shim is new. Where an App applies, it sends each SSH URL a
  call can reach over HTTPS, one exact URL at a time, and pins every
  other SSH URL to itself. It writes no git config file and changes no
  remote.
- Both shims retry a call that fails for a transient cause, at most 3
  times, after waits of 2, 4 and 8 seconds. The `gh` shim first reads
  the target, and runs a write again only where that cannot duplicate
  it: a comment, review, issue or pull request GitHub already stored
  is not sent twice, and a GraphQL mutation is never sent again. The
  `git` shim retries only a call that reaches a remote, such as a
  `fetch` or a `push`.
- `gh-cc-id-app-token-mint` takes `--role <role>`, which is now the
  one way to mint in a role other than `default-role`, and
  `--dry-run`, which exits as a mint would and mints nothing. An empty
  `<repo>` asks for the owner alone.
- Markers are removed, and with them the mint command's `<pr-number>`
  argument. Nothing reads a file under the state directory to choose a
  role; a fourth argument is a usage error.
- The cache holds `default-role` tokens only. A token of any other
  role is minted afresh each time and never written to disk by the
  mint command. A cached token is now served only once the App's
  `app-id` and key file check out.
- A token of a role other than `default-role` is minted for the target
  repository alone, with the `pull_requests` write permission and no
  other, so GitHub refuses it for any other repository.
- Every API call the plugin makes with `curl`, a mint's included, gives
  up after 30 seconds. A call it makes through `gh`, as
  `gh-cc-id-owner-resolve` and the `gh` shim do, has no such limit.
- Grant hooks are new. For an agent `agent-roles` gives a role other
  than `default-role`, `grant-write.sh` mints in that role for the
  first pull request the agent's Bash command names as
  `<host>/<owner>/<repo>#<n>` or a URL, and the `gh` shim makes that
  command's calls about that pull request with it. `grant-revoke.sh`
  revokes the token when the command ends, its agent stops, its
  session ends, or its `claude` process is gone. A missing grant
  refuses every `gh` call of the command.
  - A grant for a command run in the background is not revoked when
    its call reports back, which happens as the command starts. It
    lasts until its agent stops, its session ends or its `claude`
    process is gone.
  - A `grant-write.sh` that mints a token and cannot hand the command
    its grant revokes the token and leaves no grant. One killed
    part-way leaves a temporary file whose token a later hook run
    revokes.
  - `grant-write.sh` revokes grants left by ended sessions in a
    detached process, so a revoke that cannot reach GitHub holds up no
    Bash command.
- `file-guard.sh` is new. It denies Read, Edit, Write, Grep and
  NotebookEdit on the key of a role other than `default-role` and on
  the grants directory, through a symlink and under another spelling
  of the same file, as a case-insensitive file system allows.
- The `gh` shim refuses every call while the session can read the key
  of a role other than `default-role`. Each such key needs an entry
  `{"path": "<key file>", "mode": "mask"}` under
  `sandbox.credentials.files` in your Claude Code settings, with
  `sandbox.enabled` true. A config that defines one role needs none.
- The credential helper answers `quit=1` when a mint fails, so git
  stops instead of falling through to your login.
- The mint command and both shims find `github-ref` in the
  `github-tools` plugin installed beside this one when `PATH` lacks
  it. The `gh` shim needs `awk` on `PATH`.

## 0.3.0 — 2026-12-01

An App identity now reaches a machine as create, then push, then pull,
and the config format changes with it. A config written for 0.2 is
refused until you carry it over, as the last bullet says.

- `/gh-create-identity-app --role=contributor|approver [--label=<X>]
  [--enterprise]` is rewritten. It registers an org-owned App through
  GitHub's App manifest flow, with the role's permissions preset, waits
  for you to install it on the org, and with `--enterprise` waits for
  you to transfer it to the org's enterprise. It saves the private key
  and the App's identifiers in an App directory under
  `${XDG_STATE_HOME:-$HOME/.local/state}/gh-cc-id/apps/`, and never
  touches the config. It no longer aborts at its first step, and it
  refuses a personal account.
- `/gh-push-identity-app <app-dir>` is new. It puts a registered App
  into one 1Password vault as an API Credential item tagged `gh-cc-id`,
  and updates the item when the vault already holds it.
- `/gh-pull-identity-app` is new. It writes this machine's config and
  key files from the `gh-cc-id` items you pick in a vault, or from
  every item carrying a `--label`. It merges into an existing config,
  into the key already there when one matches ignoring case, and writes
  nothing when the selection gives one entry the same role twice or
  leaves the config with no contributor role.
- The scripts the skills run are on `PATH`, and none prompts:
  `gh-cc-id-owner-resolve`, `gh-cc-id-app-name`,
  `gh-cc-id-app-register`, `gh-cc-id-app-installed`,
  `gh-cc-id-app-owner`, `gh-cc-id-1password-push` and
  `gh-cc-id-1password-pull`. The two 1Password scripts list accounts
  with `--list-accounts` and vaults with `--list-vaults`, and the pull
  lists a vault's items with `--list`. Every row begins with an ID, and
  `--account`, `--vault` and `--item` take that ID, or else a URL or
  email, a vault name, or an item title.
- An App can now be configured for an enterprise. For a repository the
  mint command applies its `repo:` entry, otherwise its owner's `org:`
  entry, and otherwise the first `enterprise:` entry on its host, in
  file order, whose App is installed on the repository.
- A key's host and owner now match ignoring case, where they matched
  exactly. Two keys of one kind that name the same thing that way make
  the config invalid.
- Tokens are cached for each entry, role and repository, where an
  owner's entry had one token for all its repositories. A token is
  never served for a repository other than the one it was minted for.
- Registering an App needs `python3` and `gh`, and pushing or pulling
  one needs the 1Password CLI, `op`.
- The config moves to `schema-version: 2`, in which every `identities`
  key carries its kind as a prefix: `repo:<host>/<owner>/<repo>`,
  `org:<host>/<owner>` or `enterprise:<host>/<enterprise>`. The mint
  command exits 4 on a `schema-version: 1` config, and on a key without
  a prefix. To carry a config over, prefix each `<host>/<owner>` key
  with `org:` and each `<host>/<owner>/<repo>` key with `repo:`, and
  set `schema-version: 2`.

## 0.2.1 — 2026-11-30

`/gh-create-identity-app` now names `github-repo-view`, of the
`github-tools` plugin, as how it reads the current repository's owner
and name, where it named `gh repo view` with no repository. The values
are then those of the checkout's `origin` repository, on `origin`'s own
host. The skill still aborts at its first step, before it reads either,
so no run behaves differently.

## 0.2.0 — 2026-11-30

The plugin is renamed from `github-claude-identity` to `gh-cc-id`,
which stands for GitHub identity for Claude Code. Install it under the
new name; the entries below this one were released under the old one.

It now supports an App per host, owner or repository, and per role,
where it supported one App per machine.

- The config is `${XDG_CONFIG_HOME:-$HOME/.config}/gh-cc-id/config.yml`.
  It maps a `<host>/<owner>` or `<host>/<owner>/<repo>` key to the
  `contributor` and `approver` Apps for it, or to `user` to run as
  yourself there. The flat config under `~/.config/claude-github-app/`
  is no longer read, and no installation ID is stored: the installation
  is looked up for each repository.
- `gh-cc-id-app-token-mint <host> <owner> <repo> [<pr-number>]` prints
  an installation token. It exits 1 when a configured App cannot mint,
  2 on a usage error, 3 when no App applies to the repository, and 4
  when the config is invalid. It picks the role itself: the config's
  `default-role`, or the role a live marker file names for that pull
  request. A marker that is malformed or expired, one whose `role` or
  `expires-at` ends in a newline included, is ignored.
- `gh-cc-id-app-git-credential-helper` is a git credential helper that
  answers with that token, and answers nothing where no App applies.
  Nothing configures git to use it.
- `github.com` and `ghe.com` tenants are both supported.
- `gh_wrapper` and `git_wrapper` are removed, along with the scripts
  `/gh-create-identity-app` deployed: `get-token.sh`,
  `credential-helper.sh`, `init-repo.sh` and `config.template`. The
  plugin no longer writes git config or rewrites a remote, and no
  longer runs `gh` as you when a mint fails.
- `/gh-create-identity-app` is unchanged, so it still sets up the old
  layout and aborts at its first step, where it looks for the removed
  scripts.
- The plugin now depends on the `github-tools` plugin, and needs
  mikefarah `yq` v4 or higher on `PATH`. `jq` is no longer needed.

## 0.1.3 — 2026-11-29

The plugin's shell scripts are reformatted to the repo's shell style,
with no behavior change. The scripts `/gh-create-identity-app` deploys
differ from the ones an earlier run left only in formatting and in one
added `shellcheck` comment in `init-repo.sh`, so a re-run reports them
as `updated` and what they do stays the same.

## 0.1.2 — 2026-11-25

The plugin gains a README that says what it does, what it needs before
it works, what a setup run looks like and what it leaves alone.

`payload/README.md` is gone. `/gh-create-identity-app` is now the only
statement of how the config is rendered, and it gives the exact message
it aborts with when a placeholder in the config template has no value.
What the skill provisions is unchanged.

## 0.1.1 — 2026-11-23

Internal only: agents no longer read this plugin's READMEs.
`/gh-create-identity-app` no longer cites `payload/README.md` for its
templates: it aborts on a config with an unresolved `__...__`
placeholder without deferring to that file. What the skill provisions
is unchanged.

## 0.1.0 — 2026-06-22

Runs `git` and `gh` against GitHub as Claude's own bot identity, a
dedicated GitHub App account distinct from your personal identity, so
Claude's commits, pushes, PRs and issue comments are attributed to it.

- `gh_wrapper` and `git_wrapper` run the two tools under that identity.
- `/gh-create-identity-app` provisions it. The skill walks the UI-gated
  App registration, deploys the token-minting and credential-helper
  scripts to `~/.config/claude-github-app/`, renders the config from
  your App identifiers, applies the per-repo bot-identity override and
  verifies the bot acts correctly. It is idempotent: on a machine or
  repo already configured, it converges instead of starting over.
