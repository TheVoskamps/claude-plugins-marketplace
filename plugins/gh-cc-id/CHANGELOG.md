# github-claude-identity changelog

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
