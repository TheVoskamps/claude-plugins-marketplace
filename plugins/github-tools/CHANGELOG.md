# github-tools changelog

## 0.4.0 — 2026-12-19

`github-ref` now retries when it resolves a checkout's `origin` on
GitHub, and shows `gh`'s error when that still fails. Before, one
failed `gh repo view` ended the lookup with exit 3 and nothing
printed, so a caller could not tell an outage from an `origin` that is
not on GitHub.

- For an `origin` whose host is `github.com` or `*.ghe.com`, in any
  letter case and after an ssh alias is resolved, a failed
  `gh repo view` is retried twice, ten seconds apart. `github-ref
  origin` does this, and so do `github-ref item` and `github-ref repo`
  for a short reference that takes a part from the checkout. A lookup
  that fails every time therefore takes twenty seconds longer.
- When the last attempt fails too, `github-ref` exits 3 as before, now
  with that attempt's `gh` error on stderr. This is the one thing
  `github-ref` writes to stderr; a caller that needs it silent
  redirects it.
- For an `origin` on any other host, or naming none, `gh repo view`
  still runs once and stderr stays empty. On exit 3 there,
  `github-ref origin` now prints one line on stdout, the URL it handed
  to `gh`, where it printed nothing. `item` and `repo` still print
  nothing.

## 0.3.0 — 2026-11-30

`github-repo-view [<repo>] --json <fields> [--jq <expr>]` is new, with
a `/github-tools:github-repo-view` skill that runs it. It reports a
repository's fields, such as its owner, name, default branch or
visibility, and always names the repository to `gh`, host included. A
`gh repo view --json …` with no repository lets `gh` pick the remote
and the host, so it can answer for the wrong repository on a GitHub
Enterprise checkout, or in a fork whose `gh` default repository is
another remote's.

- `<repo>` is a repository in any form `github-ref repo` accepts. With
  none, the repository is the checkout's `origin`, on `origin`'s host,
  an ssh-alias `origin` included.
- `--json` and `--jq` mean what they mean to `gh repo view`, and stdout
  is `gh`'s own.
- Exit 1 means `gh` or `github-ref` failed, exit 2 a usage error or a
  repository `github-ref` refuses, and exit 3 that the checkout's
  repository was needed and did not resolve. Each says why on stderr.

The plugin now ships a skill, where it shipped executables only.

## 0.2.0 — 2026-11-30

`github-whoami [<host>/<owner>/<repo>]` is new. It prints the name of
the human a session works for in a repository, which `gh` cannot give
once GitHub writes run as an App: the API's current user is then the
App's bot.

- With no argument it names the human for the checkout's repository.
- The name comes from
  `${XDG_CONFIG_HOME:-$HOME/.config}/github-tools/config.yml`, which
  maps a host, a host and owner, or a whole repository to a GitHub user
  name under `users`, and can set a `default-user`. The most specific
  matching key wins, then `default-user`, and keys match without regard
  to ASCII letter case.
- With no config file, or nothing in it for the repository, the name is
  `git config user.name` as git resolves it in the current directory.
- Exit 3 means nothing resolved, with one line on stdout saying whether
  the name or the checkout's repository is missing. Exit 4 means the
  config is malformed or breaks a rule, and exit 5 that the config
  exists and `yq` cannot read it; both say why on stderr.

Reading the config needs mikefarah `yq` v4 or later on `PATH`. A
machine with no config file needs no `yq`.

## 0.1.0 — 2026-11-29

The plugin is new. It holds the one grammar for naming a GitHub issue,
pull request or repository, and the one lookup of a checkout's
repository, for other plugins' scripts to call.

- `github-ref item --type issue|pr <text>` parses an issue or
  pull-request reference: `N`, `#N`, `<repository>#N` for any
  repository form, and the issue or pull-request URL. It prints
  `host|owner|repo|number|type`.
- `github-ref repo <text>` parses a repository reference: `repo`,
  `owner/repo`, `host/owner/repo` or `https://host/owner/repo`. It
  prints `host|owner|repo`.
- `github-ref name <text>` checks one repository name.
- `github-ref origin` resolves the checkout's `origin` remote to its
  repository and prints `host|owner|repo`. It hands `origin`'s own URL
  to `gh`, so `gh` picks no other remote, and resolves an ssh origin's
  host through `ssh -G`, so an ssh config alias names the host it
  reaches.
- `--in <host>/<owner>/<repo>` names the repository a short form takes
  its missing parts from, in place of the checkout's. `--prefix <P>`
  makes `<P>N` a form, for a repository whose `issue-link-prefix` is
  `<P>`.
- An owner, a repository name and a host are each checked against one
  rule, with every character named, so a UTF-8 locale admits no
  non-ASCII letter. A repository name of `.` or `..` is refused.
- Exit 2 means a refusal. A malformed reference or argument is refused
  before any `gh` call, and `item` and `repo` then print one line on
  stdout saying whether the shape or a named part was refused; `name`
  prints nothing. Exit 2 also means that the repository `gh` returned
  for the checkout has a part the rules refuse: `origin` prints that
  URL and the refused part, and a short form its reason line. Exit 3
  means the checkout's repository was needed and could not be resolved.
  Nothing is written to stderr.

It needs `git` and `gh` on `PATH` only where the checkout's repository
is resolved, and runs under bash 3.2.
