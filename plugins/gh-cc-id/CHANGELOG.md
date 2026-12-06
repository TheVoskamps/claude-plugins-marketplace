# gh-cc-id changelog

## 0.4.0 — 2026-12-05

A session can now do its GitHub work as the configured Apps. Launch it
with the environment `gh-cc-id-session-env` prints, and its `gh` and
`git` calls run as the App the config names for the repository each
call is about, or as you where it names none. A session launched
without that environment behaves as before.

- `gh-cc-id-session-env` is new. It prints `PATH` with the plugin's
  `shim/` directory first, `GH_CC_ID_REAL_GH` and `GH_CC_ID_REAL_GIT`
  naming the real tools, a random `GH_CC_ID_SESSION`, and git config as
  `GIT_CONFIG_COUNT` pairs. For each host with an App, that config
  clears the host's credential helpers, then sets the plugin's helper,
  then your `gh` login for a repository no App covers. It prints
  nothing and exits non-zero on an invalid config. Nothing is written
  to a git config file.
- A `gh` shim is new. It works out each call's host, owner and
  repository as `gh` 2.106.1 derives them: from a pull-request or issue
  URL, `--repo`, `GH_REPO`, a `gh api` endpoint or `--hostname`, the
  `owner=` and `repo=` fields of `gh api graphql`, and otherwise the
  checkout. It runs the real `gh` with the App's token, or with no
  token where no App applies. When an App applies and cannot mint, it
  runs no `gh` and exits with the mint command's status.
- A `git` shim is new. It sends each SSH URL a call can reach over
  HTTPS when an App applies to that repository, one exact URL at a
  time, and leaves every other URL on SSH under your key. It reads the
  repository's remotes and the call's own arguments, where an argument
  written `<host>:<owner>/<repo>` counts only with a `<user>@` ahead of
  it. No remote and no git config file is changed.
- Both shims read an SSH remote's host as `ssh -G` reports it, with
  `ssh.github.com` as `github.com`, so an alias from your SSH config
  resolves to the host it reaches.
- Both shims retry a call that fails for a transient cause, a
  connection error, a timeout, an HTTP 5xx or 429 status, or a rate
  limit, at most 3 times, after waits of 2, 4 and 8 seconds. The `git`
  shim runs the same call again. The `gh` shim first reads the target
  repository, then runs the call again only when it reads, is a
  `gh api` `PATCH`, `PUT` or `DELETE`, or creates a comment, a review,
  an issue or a pull request that a read-back of items created since a
  minute before the call does not find. A GraphQL mutation is never
  sent twice. The stderr of every failed run reaches the caller, and a
  shim ended by a signal passes on the stderr of the run under way.
- Marker hooks are new. While a Bash command of an agent listed under
  `agent-roles` runs, each pull request the command names by host,
  owner, repository and number has a marker giving it that agent's
  role, so the approver App is used for that pull request alone. A
  marker expires 10 minutes after it is written. The hooks print
  nothing and never decide whether a command runs.
- `gh-cc-id-app-token-mint --dry-run` is new. It resolves the applying
  entry and the role as a mint would, mints nothing, prints nothing on
  stdout, and exits 0 when an App applies and 3 when none does.
- The mint command takes an empty `<repo>` for a call about an owner
  alone. It then reads the org's installation, and the user account's
  when the owner is no org.
- A marker's host is read in lower case, with a leading `www.` dropped
  and a subdomain of `github.com`, `github.localhost` or a `ghe.com`
  tenant folded to that host, so a call that names `api.github.com`
  finds the marker written for `github.com`.
- The credential helper answers `quit=1` when a configured App cannot
  mint, so git stops there and never falls through to your own login.
- Applying the Apps to a session needs `gh` and `git` on `PATH`.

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
