# gh-cc-id

GitHub identity for Claude Code: `gh-cc-id` mints GitHub App
installation tokens, so Claude's work on GitHub can run as a bot
account instead of as you. A per-machine config says which App acts
for which host, owner or repository, and in which role.

## Why you would want it

Without an App identity, everything Claude Code does on GitHub carries
your name: its pushes, pull requests and issue comments are
indistinguishable from the ones you made by hand. Under an App token
that work is attributed to `<app-slug>[bot]`, with GitHub's bot badge,
so history and review threads show who did what.

The bot is also a narrower credential than you are. An App holds only
the permissions you grant it, is installed only on the repositories
you pick, and authenticates with installation tokens that GitHub
expires within the hour.

Roles keep two Apps apart. A pull request cannot be approved by the
account that opened it, so a `contributor` App does the pushing and
commenting and a separate `approver` App submits approving reviews.

## What it provides

- `gh-cc-id-app-token-mint`, which prints an installation token for a
  repository.
- `gh-cc-id-app-git-credential-helper`, a git credential helper that
  answers with that token.
- `/gh-create-identity-app`, a setup skill for the layout this plugin
  had before 0.2.0. Its first step looks for scripts the plugin no
  longer ships and aborts there, so it does not produce the config
  described below.

Nothing here makes a session use the token. The plugin ships no hook,
writes no git config and changes no remote; a caller runs the mint
command, or you configure git to use the helper.

## What you need first

- The `github-tools` plugin, enabled. Both commands validate a host,
  an owner and a repository with its `github-ref`, and so does the
  config reader for each `identities` key.
- mikefarah `yq`, v4 or higher, on `PATH`. It reads the config, and
  there is no fallback parser: with `yq` absent, or another
  implementation under that name, the mint command exits 1 naming `yq`
  before it reads anything.
- `bash`, `openssl` and `curl`.
- A GitHub App per role, registered and installed on the repositories
  it should act on, with the private key GitHub generated for it.

## The config

The config is `${XDG_CONFIG_HOME:-$HOME/.config}/gh-cc-id/config.yml`.
You write it by hand, and put each App's private key file in the same
directory.

```yaml
schema-version: 1
default-role: contributor
agent-roles:
  sdlc:pr-approver: approver
identities:
  github.com/TheVoskamps:
    contributor:
      app-id: 1111111
      private-key: thevoskamps-contributor.pem
    approver:
      app-id: 2222222
      private-key: thevoskamps-approver.pem
  github.com/TheVoskamps/gh-repo-config: user
  github.com/TheVoskamps/some-repo:
    contributor:
      app-id: 4444444
      private-key: some-repo-contributor.pem
  sttnwrks.ghe.com/Mobilize:
    contributor:
      app-id: 3333333
      private-key: mobilize-contributor.pem
```

- **`schema-version`** is required. It is an unquoted decimal integer
  from `1`, the lowest version the mint command understands, to
  `9223372036854775807`, the largest it can compare. YAML's other
  integer notations, such as `0x10`, `0o7` and `1_000`, are refused.
- **`default-role`** is required. It is `contributor` or `approver`,
  and the role every call gets unless a marker says otherwise.
- **`identities`** maps a `<host>/<owner>` or `<host>/<owner>/<repo>`
  key to an entry. For a repository, its `<host>/<owner>/<repo>` entry
  applies when there is one, and otherwise its `<host>/<owner>` entry.
  A repository entry replaces its owner's entry whole: roles are never
  merged across the two, so `some-repo` above has no approver. Keys
  match exactly, case included.
- **An entry** is a map of roles to Apps, or the word `user`, in
  lower case. `user` means calls on that owner or repository run as
  you, with no App, exactly as when no entry applies. It is how one
  repository opts out of its owner's Apps.
- **A role** is `contributor`, for pushes, pull requests, issues,
  comments and comment-only reviews, or `approver`, for approving
  reviews. Its value is a map naming an App by `app-id` and
  `private-key`. `app-id` is an unquoted decimal integer from `1` to
  `9223372036854775807`, with no leading zero, and `private-key` is a
  string holding a path relative to the config directory. Those two
  are read only when a token is minted for that role, so a wrong one,
  a larger `app-id` included, fails that mint with exit 1 and leaves
  the config valid.
- **`agent-roles`** is optional. It maps an agent type, in the
  `<plugin>:<agent>` form a hook event's `agent_type` carries, to the
  role its pull-request calls get. The mint command checks each role
  the map names, checks no agent type, and does not read the map to
  choose a role.

The config does not say whether an App is shared by an organization or
belongs to one person. It names whichever App this machine uses for
that host, owner or repository, and role.

No installation ID is stored. The mint command looks the installation
up for each repository, so installing the App on another repository
needs no config change.

The config is invalid, and the mint command exits 4, when:

- it is absent, unreadable, not one YAML document, or not a map;
- `schema-version` is absent, lower than `1`, or not an unquoted
  decimal integer, which a hex, octal or `_`-grouped one is not, or
  above `9223372036854775807`, which stderr reports as too large to
  compare;
- `default-role` is absent or not a string;
- `identities` or `agent-roles` is given a value that is not a map;
- an `identities` key is not `<host>/<owner>` or
  `<host>/<owner>/<repo>` as `github-ref` accepts them;
- an entry is neither a role map nor `user`, names a role other than
  `contributor` and `approver`, or gives a role a value that is not a
  map;
- `default-role`, or a role `agent-roles` names, is defined by no
  identity, as it is when `identities` is absent.

## The mint command

```text
gh-cc-id-app-token-mint <host> <owner> <repo> [<pr-number>]
```

On success it prints the installation token on stdout and nothing
else. It parses no remote URL: the caller supplies the host, the owner
and the repository.

| Exit | Meaning |
| --- | --- |
| 0 | The token is on stdout. |
| 1 | An App entry applies and the mint failed, or a required tool is missing. stderr names the cause. |
| 2 | A usage error, or a host, owner or repository `github-ref` refuses. No network call is made. |
| 3 | No App here: no entry applies to the repository, or the entry that applies is `user`. |
| 4 | The config is invalid. stderr names its path, and the key where one is at fault. |

Exit 3 and exit 1 are kept apart on purpose. Exit 3 means "run as the
user"; exit 1 means "stop". A caller that treated a failed mint as
"no App" would quietly do the bot's work under your name.

A mint fails, with exit 1, when:

- the entry that applies defines no App for the chosen role, or that
  App's `app-id` or `private-key` is absent or not as the config
  section describes;
- the key file is missing or unreadable, or `openssl` cannot sign with
  it;
- the App is not installed on the repository;
- an API call fails or answers with an error;
- the host is neither `github.com` nor a `<slug>.ghe.com` tenant.

### How the role is chosen

The command picks the role itself. No argument and no environment
variable names one, so running it by hand never yields a non-default
role's token.

The role is `default-role`, unless a pull-request number is given and
a live marker exists for that host, owner, repository and number. Then
it is the role the marker names.

A marker is the file
`${XDG_STATE_HOME:-$HOME/.local/state}/gh-cc-id/markers/<host>/<owner>/<repo>/pr<n>`,
a YAML map:

```yaml
role: approver
expires-at: 1767225600   # unix time, in seconds
```

It says that until that time, calls for this pull request are made in
this role. The mint command only reads markers; nothing in this plugin
writes or removes one.

A marker is ignored, and the default role used, when it is malformed,
has expired, or names a role the entry that applies does not define.
It is malformed unless `role` is `contributor` or `approver` and
`expires-at` is written in decimal digits alone, and is no larger
than `9223372036854775807`:
a sign, a decimal point, or a hex, octal or `_`-grouped notation makes
it malformed, and so does a `role` or `expires-at` value that ends in
a newline. It has expired once the time is `expires-at` or later.

### Where it calls, and what it keeps

The API base follows the host: `https://api.github.com` for
`github.com`, and `https://api.<slug>.ghe.com` for a `ghe.com` tenant.
The command signs a JWT with the App's private key, reads the
installation with `GET /repos/{owner}/{repo}/installation`, and mints
with `POST /app/installations/{id}/access_tokens`.

Tokens are cached under
`${XDG_STATE_HOME:-$HOME/.local/state}/gh-cc-id/cache/`, in one file
of mode 600 for each entry and role. A cached token with more than
five minutes left is printed with no network call. An owner entry has
one cache file for each role, so every repository that entry applies
to is served the same token.

The token appears on stdout and in the cache, and nowhere else. No
message on stderr carries a token or a JWT, and the JWT reaches `curl`
on stdin, never in an argument list.

## The credential helper

```text
gh-cc-id-app-git-credential-helper get|store|erase
```

On `get`, git hands the helper a host and a path. The helper runs the
mint command for that host, owner and repository, with no pull-request
number, so git always pushes and fetches in the default role.

- When the mint succeeds, it answers `username=x-access-token` and
  the token as the password.
- When there is no App here, it answers nothing and exits 0, so git
  goes on to its next helper and your own credential applies.
- On any other failure it answers nothing and exits 1, with the mint
  command's message on stderr.

It answers nothing for a protocol other than `https`, and for a
request with no owner and repository path. Git sends that path only
when `credential.useHttpPath` is true. `store` and `erase` are
ignored.

Nothing in the plugin configures git to use the helper. Git ignores a
credential helper on an SSH remote, so it applies only to a
repository whose remote is HTTPS.

## What it deliberately does not do

- **It does not register an App for you.** Registering and installing
  the App, and writing the config, are done by hand.
- **It does not apply the identity to a session.** `gh` and `git` run
  as you until something hands them the token.
- **It does not put a secret in a repository.** The private keys live
  in the config directory and the tokens in the state directory. The
  plugin itself ships no secret.
- **It does not store the private key in the macOS Keychain.** The key
  is a file readable only by you; disk encryption is the protection it
  assumes.
- **It does not fall back to you when a mint fails.** A configured App
  that cannot mint is an error, not a reason to act under your name.
