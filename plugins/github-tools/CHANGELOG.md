# github-tools changelog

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
