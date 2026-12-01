# gh-cc-id changelog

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
