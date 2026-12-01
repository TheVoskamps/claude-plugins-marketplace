# gh-cc-id

GitHub identity for Claude Code: `gh-cc-id` mints GitHub App
installation tokens, so Claude's work on GitHub can run as a bot
account instead of as you. A per-machine config says which App acts
for which repository, org or enterprise, and in which role. Its skills
register an App, hand it over through 1Password, and write that config.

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
- Skills that get an App identity onto a machine:
  - `/gh-create-identity-app` registers an org-owned App for one role
    through GitHub's App manifest flow, and installs it on the org.
  - `/gh-push-identity-app` puts a registered App into a 1Password
    vault.
  - `/gh-pull-identity-app` writes this machine's config from the Apps
    in a 1Password vault.
- The scripts those skills run. Each does one mechanical step, takes
  every value as a flag or an argument and never prompts, so each also
  runs by hand:
  - `gh-cc-id-owner-resolve` confirms that an owner is an organization,
    and with `--enterprise` prints the slug of the enterprise that owns
    it.
  - `gh-cc-id-app-name` prints the name an App registers under, and
    refuses one longer than GitHub allows.
  - `gh-cc-id-app-register` runs the manifest flow, and saves the App's
    private key and identifiers.
  - `gh-cc-id-app-installed` waits until the App is installed on its
    org.
  - `gh-cc-id-app-owner` waits until an enterprise owns the App.
  - `gh-cc-id-1password-push` writes an App into a vault.
  - `gh-cc-id-1password-pull` writes the config from a vault's Apps.

Nothing here makes a session use the token. The plugin ships no hook,
writes no git config and changes no remote; a caller runs the mint
command, or you configure git to use the helper.

## What you need first

- The `github-tools` plugin, enabled. Every command here validates a
  host, an owner or a repository with its `github-ref`, and so does the
  config reader for each `identities` key.
- mikefarah `yq`, v4 or higher, on `PATH`. It reads the config, and
  there is no fallback parser: with `yq` absent, or another
  implementation under that name, the mint command exits 1 naming `yq`
  before it reads anything. The registration and 1Password scripts
  read YAML and JSON with it too, `gh-cc-id-app-name` excepted.
- `bash`, `openssl` and `curl`.
- To register an App: `python3`, a browser, and `gh` logged in on the
  org's host. With `--enterprise` that login's token needs the
  `read:enterprise` scope, since GitHub shows an account's enterprises
  to no other token.
- To push or pull an App: the 1Password CLI, `op`, with the account
  added to it.

## Getting an identity onto a machine

An identity reaches a machine as create, then push, then pull. Whoever
administers the org registers an App for each role and pushes each one
into a 1Password vault. Everyone who shares that vault then pulls, and
the pull writes their machine's config and key files.

The split is what lets one person register the Apps while each machine
still gets its own config: the private key travels through a vault the
people already share, and never through chat, mail or a repository.
Registering and pushing touch no config, and pulling registers nothing.

An omitted `--role`, `--account` or `--vault` is asked for: the skill
lists the valid values and you pick one. An omitted `--label` is not
asked for: a create registers an App with no label, and a pull has you
pick from the vault's items instead. A flag given with a value has that
value checked before anything is written, and a flag given bare, as in
`--label` with no `=<X>`, stops the run.

### Create

```text
/gh-create-identity-app --role=contributor|approver [--label=<X>] [--enterprise]
```

Run it from a checkout of a repository of the org that registers the
App: the host and the org are read from the checkout's `origin`. The
org has to be an organization. A personal account is refused.

The skill registers the App through GitHub's App manifest flow, which
takes a whole App definition in one form post, so no permission is
ticked by hand. The steps that stay yours are the ones GitHub offers no
API for:

- Open the local form the skill names, press **Continue to GitHub**,
  and press **Create GitHub App** on GitHub's page. A name GitHub
  refuses there can be changed there; the name and slug GitHub saved
  are the ones recorded.
- Install the App on the org, from the page the skill sends you to.
- With `--enterprise`, transfer the App's ownership to the org's
  enterprise, under the App's **Advanced** settings. The skill asks for
  this only once the App is installed on the org. Installing it on the
  enterprise's other orgs is yours too, from the App's page.

Between those steps the skill waits: for GitHub's redirect after
**Create GitHub App**, then for the App's installation list to show the
org, then for GitHub to report the enterprise as the App's owner. Each
wait gives up after an hour, which for the first is GitHub's own limit
on the manifest flow.

**The name** is `<prefix> CC Contrib:<X>` for a contributor and
`<prefix> CC Approve:<X>` for an approver, with `:<X>` left out when no
`--label` is given. `<prefix>` is the enterprise's slug under
`--enterprise`, and the org otherwise. A label is ASCII letters, digits
and hyphens, with no hyphen at either end, and tells apart Apps of one
role under one prefix, such as one for each person. GitHub allows a
name 34 characters, so a longer one is refused before any file is
written or any browser step is asked for.

**The permissions** come from the role's preset under
`payload/gh-create-identity-app/`:

| Role | Repository permissions | Organization permissions |
| --- | --- | --- |
| `contributor` | contents write, pull requests write, issues write, metadata read | projects write |
| `approver` | contents write, pull requests write, metadata read | none |

The App is private, and its webhook is inactive.

**The redirect** is how GitHub hands back the one-time code that is
exchanged for the App's key. The listener that receives it binds
`127.0.0.1` alone, on a free port. The form carries a random `state`,
and a redirect whose `state` is missing or different gets an error page
and is not taken, so another page in your browser cannot feed the
listener a code. The listener stops at the first redirect it takes.

**The App directory** is where the result is saved:

```text
${XDG_STATE_HOME:-$HOME/.local/state}/gh-cc-id/apps/<host>/<prefix>/<X>-<role>/
```

With no label it ends `<prefix>/<role>/`. It holds `private-key.pem`,
of mode 600, and `app.yml`, which records the App's kind (`org` or
`enterprise`), host, org, role, name, slug, App ID and client ID, and
its enterprise and label where it has them. `app.yml` also carries its
own `schema-version`, which is `1`, and a `private-key` naming the key
file beside it.

Every run registers a new App, and nothing looks on GitHub for an
earlier one. A run whose App directory already holds an App stops
before it registers anything, so move that directory aside to register
a replacement.

The skill ends by printing the App directory, the key's path, and the
App's name, slug, App ID and client ID. No key material is printed.

### Push

```text
/gh-push-identity-app <app-dir> [--account=<a>] [--vault=<v>]
```

One run puts one App into one vault, so an App shared through several
vaults is pushed once for each. The App directory is left in place.

- `--account` names a 1Password account by its user ID, its URL or its
  email. A value that matches no account, or more than one, stops the
  run and names the rows. The `OP_ACCOUNT` environment variable is
  never read.
- `--vault` names a vault of that account by its ID or its name. A
  value that is no vault of the account, or a name more than one vault
  carries, stops the run.

The App becomes an API Credential item tagged `gh-cc-id`. Its private
key is in a concealed field, and `app.yml`'s values are text fields
beside it. Its title is in lower case:
`<kind>:<host>/<prefix>-<X>-<role>`, or `<kind>:<host>/<prefix>-<role>`
with no label, such as `org:github.com/fablegate-rui-approver` or
`enterprise:sttnwrks.ghe.com/stationworks-irene-contributor`.

Pushing an App to a vault that already holds its item updates that
item, so a push can be repeated. A vault holding more than one
`gh-cc-id` item of that title is refused. The key reaches `op` on
stdin, never in an argument list.

### Pull

```text
/gh-pull-identity-app [--account=<a>] [--vault=<v>] [--label=<X>]
```

`--account` and `--vault` are as for a push. `--label=<X>` selects
every `gh-cc-id` item in the vault carrying that label, ignoring case.
Without it the skill lists the vault's `gh-cc-id` items and you pick
one or more.

Each selected item becomes one role of one `identities` entry. The
item's title gives the key, `<kind>:<host>/<owner>`, and the role. Its
fields give the `app-id` and the private key, which is saved beside the
config as `<host>-<owner>-<slug>-<role>.pem`, in lower case and of mode
600, and named in the entry's `private-key`.

The pull merges into the config already there:

- Every key and entry it does not write is kept as written, `repo:`
  entries and `user` entries included.
- An item goes into the existing key of its kind whose host and owner
  match ignoring case, so a pull never adds a second key the mint
  command would refuse as a duplicate. An entry that was `user` becomes
  a role map.
- A config it creates starts with `schema-version: 2`.
- `default-role: contributor` is written only when the key is absent.
- `agent-roles`, mapping `sdlc:pr-approver` to `approver`, is written
  only when the key is absent and the resulting config defines an
  `approver` role in some entry. A pull of contributor Apps alone
  leaves it absent, because the mint command refuses a config whose
  `agent-roles` names a role no entry defines. A later pull that adds
  an approver writes it.

It writes nothing, and says why, when:

- two selected items give the same entry the same role;
- the resulting config defines no `contributor` role in any entry;
- the existing config is malformed, or has no `schema-version` of `2`
  or higher.

### The 1Password scripts by hand

`gh-cc-id-1password-push` and `gh-cc-id-1password-pull` list what they
can be pointed at, each row beginning with an ID:

- `--list-accounts` prints each account's user ID, URL and email.
- `--account=<account> --list-vaults` prints each vault's ID and name.
- `gh-cc-id-1password-pull --account=<account> --vault=<vault> --list`
  prints the ID and title of each `gh-cc-id` item.

The ID selects exactly its row, where a URL, an email, a vault name or
an item title can be shared by several. So `--account`, `--vault` and
the pull's repeatable `--item` each try their value as an ID first: an
account is then matched by URL or email, a vault by name, and an item
by title ignoring case. No listing writes anything.

## The config

The config is `${XDG_CONFIG_HOME:-$HOME/.config}/gh-cc-id/config.yml`,
with each App's private key file in the same directory.
`/gh-pull-identity-app` writes both. You can also write them by hand,
which is the one way to add a `repo:` or `user` entry.

```yaml
schema-version: 2
default-role: contributor
agent-roles:
  sdlc:pr-approver: approver
identities:
  org:github.com/thevoskamps:
    contributor:
      app-id: 1111111
      private-key: github.com-thevoskamps-thevoskamps-cc-contrib-contributor.pem
    approver:
      app-id: 2222222
      private-key: github.com-thevoskamps-thevoskamps-cc-approve-approver.pem
  repo:github.com/TheVoskamps/gh-repo-config: user
  repo:github.com/TheVoskamps/some-repo:
    contributor:
      app-id: 4444444
      private-key: some-repo-contributor.pem
  enterprise:sttnwrks.ghe.com/stationworks:
    contributor:
      app-id: 3333333
      private-key: sttnwrks.ghe.com-stationworks-stationworks-cc-contrib-contributor.pem
```

- **`schema-version`** is required. It is a YAML integer written in
  decimal digits alone, with no sign and no leading zero, from `2`,
  the lowest version the mint command understands, to
  `9223372036854775807`, the largest it can compare. A quoted number,
  such as `"2"`, is a string and not an integer, unless it carries
  YAML's `!!int` tag.
- **`default-role`** is required. It is the string `contributor` or
  `approver`, in lower case, and a role some `identities` entry
  defines. It is the role every call gets unless a marker says
  otherwise.
- **`identities`** maps a key to an entry. Every key carries its kind
  as a prefix: `repo:<host>/<owner>/<repo>`, `org:<host>/<owner>` or
  `enterprise:<host>/<enterprise>`, the last naming an enterprise by
  its slug. A key's host and its owner or enterprise match ignoring
  case, and its repository name exactly. Two keys of one kind that
  match each other that way make the config invalid. Some entry has to
  define `default-role`, so a config whose `identities` is absent,
  empty, or holds only `user` entries is invalid.
- **An entry** is a map of roles to Apps, or the string `user`, in
  lower case. `user` means calls on that org or repository run as
  you, with no App, exactly as when no entry applies. It is how one
  repository opts out of its org's Apps, or one org out of an
  enterprise's. A role map may leave a role out, or be empty.
- **A role** is `contributor`, for pushes, pull requests, issues,
  comments and comment-only reviews, or `approver`, for approving
  reviews. Its value is a map naming an App by `app-id` and
  `private-key`.
- **`app-id`** is an integer in the form `schema-version` takes, from
  `1` to `9223372036854775807`.
- **`private-key`** is a string holding the key file's path. The path
  is always taken relative to the config directory: a leading `/` or
  `~` is part of the path, not a way out of that directory.
- **`agent-roles`** is optional, and may be empty. It maps an agent
  type, in the `<plugin>:<agent>` form a hook event's `agent_type`
  carries, to the role its pull-request calls get. Each value has to
  be a role some `identities` entry defines. The mint command checks
  no agent type, and does not read the map to choose a role.

A key the list above does not name is ignored, at the top level and
beside `app-id`.

The config does not say whether an App is shared by an organization or
belongs to one person. It names whichever App this machine uses for
that repository, org or enterprise, and role.

No installation ID is stored. The mint command looks the installation
up for each repository, so installing the App on another repository
needs no config change.

### Which entry applies

For a repository, the most specific entry applies:

1. its `repo:` entry;
2. otherwise its owner's `org:` entry;
3. otherwise the first `enterprise:` entry on its host, in file order,
   that defines the role and whose App is installed on the repository.

A `repo:` or `org:` entry applies whole. Roles are never merged across
entries, so `some-repo` above has no approver, and a mint in a role the
applying entry leaves out fails with exit 1 instead of reaching for a
less specific entry. `enterprise:` entries are tried only for a
repository that has neither a `repo:` nor an `org:` entry.

An `enterprise:` key names no org, and the config cannot say which orgs
an enterprise holds, so the mint command asks GitHub: it signs as each
candidate entry's App and reads the repository's installation. An App
that is installed there applies, and one that is not passes the turn to
the next entry. An `enterprise:` entry of `user` is valid and never
applies.

### What makes the config invalid

The config is invalid, and the mint command exits 4, in each case
below. stderr gives the config's path and then the message shown.

| Case | Message |
| --- | --- |
| The file is absent. | `no config file` |
| The file cannot be read. | `cannot read the config file` |
| It is not YAML, or holds more than one document. | `malformed YAML, or not one document` |
| Its top level is not a map, as in an empty file. | `malformed: the top level is not a map` |
| `schema-version` is absent or empty, or is written without the `!!int` tag and is not an integer: `"2"`, `2.0` and `-0` are not, nor is a number above `18446744073709551615` or below `-9223372036854775808`. | `schema-version is absent or not an integer` |
| `schema-version` is an integer in another notation: a leading zero as in `02`, a plus sign as in `+2`, or a hex, octal, binary or `_`-grouped one such as `0x10`, `0o7`, `0b1` and `1_000`. So is any other value under the `!!int` tag that is not decimal digits with an optional minus sign, such as `!!int "2.0"` or `!!int ""`. | `schema-version <value> is not a decimal integer` |
| `schema-version` is `0` or `1`, or a negative decimal integer with no leading zero, down to `-9223372036854775808`, or is `-0` under the `!!int` tag. | `schema-version <value> is lower than 2, the lowest this reader understands` |
| `schema-version` is from `9223372036854775808` to `18446744073709551615`, or under the `!!int` tag is a decimal integer with no leading zero above that range or below `-9223372036854775808`. | `schema-version <value> is too large for this reader to compare` |
| `default-role` is absent, empty, or not a string. | `default-role is absent or not a string` |
| `identities` has a value that is neither a map nor empty. | `identities is not a map` |
| `agent-roles` has a value that is neither a map nor empty. | `agent-roles is not a map` |
| An `identities` key has no kind prefix, or what follows the prefix is not a host and an owner or enterprise, or for `repo:` a host, owner and repository, as `github-ref` accepts them. | `identities key <key> is not repo:<host>/<owner>/<repo>, org:<host>/<owner> or enterprise:<host>/<enterprise>` |
| Two `identities` keys of one kind name the same thing, their hosts and owners compared ignoring case. | `identities keys <key> and <key> name the same <kind> ignoring case` |
| An entry is neither a map nor `user`: `User`, another string, an empty value or a list. | `identities.<key> is neither a role map nor user` |
| An entry names a role other than `contributor` and `approver`. | `identities.<key> is neither a role map nor user: a role is contributor or approver` |
| An entry gives a role a value that is not a map, an empty value included. | `identities.<key> is neither a role map nor user: a role's value is not a map` |
| `default-role` is a string no entry defines as a role, `Contributor` included. | `default-role <value> is defined by no identity` |
| An `agent-roles` value is anything but a role some entry defines. | `agent-roles.<agent type> names <value>, which no identity defines` |

A config written for `schema-version: 1` fails with the "lower than 2"
message. To carry it over, give every `identities` key its kind prefix,
`org:` for a `<host>/<owner>` key and `repo:` for a
`<host>/<owner>/<repo>` key, and set `schema-version: 2`. Version 1
matched a key's host and owner exactly, case included, so it accepted
`github.com/acme` beside `github.com/ACME`. Merge such keys into one
entry first, or the carried-over config fails with the "name the same
`<kind>` ignoring case" message.

### What is checked only at a mint

`app-id` and `private-key` are read only when a token is minted for
their role, so a wrong one leaves the config valid and fails that mint
with exit 1. A cached token that is still good is printed before
either is read, so a wrong one can go unnoticed until that token runs
low.

| Case | Message |
| --- | --- |
| `app-id` is absent, empty, or not an integer in the form above: `0`, `01`, `+1`, `-1`, `0x10`, `0o7`, `1_000`, `"1111111"` and `1.0` are all refused, and so is a value above `18446744073709551615` written without the `!!int` tag. | `identities.<key>.<role> has no decimal integer app-id` |
| `app-id` is from `9223372036854775808` to `18446744073709551615`, or under the `!!int` tag is a decimal integer with no leading zero above that range. | `identities.<key>.<role> app-id <value> is too large for this reader` |
| `private-key` is absent, empty, or not a string. | `identities.<key>.<role> has no private-key` |
| No file is at the path, or a directory is. | `the private key <path> is missing` |
| The file cannot be read. | `the private key <path> is unreadable` |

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
| 1 | An App entry applies and the mint failed, an API call failed while an `enterprise:` entry was tried, or a required tool is missing. stderr names the cause. |
| 2 | A usage error, or a host, owner or repository `github-ref` refuses. No network call is made. |
| 3 | No App here: no entry applies to the repository, or the entry that applies is `user`. |
| 4 | The config is invalid. stderr names its path, and the key where one is at fault. |

Exit 3 and exit 1 are kept apart on purpose. Exit 3 means "run as the
user"; exit 1 means "stop". A caller that treated a failed mint as
"no App" would quietly do the bot's work under your name.

A mint fails, with exit 1, when:

- the `repo:` or `org:` entry that applies defines no App for the
  chosen role;
- the App's `app-id` or `private-key` is absent or not as the config
  section describes;
- the key file is missing or unreadable, or `openssl` cannot sign with
  it;
- the App of the `repo:` or `org:` entry that applies is not installed
  on the repository;
- an API call fails or answers with an error;
- the host is neither `github.com` nor a `<slug>.ghe.com` tenant.

An `enterprise:` entry whose App is not installed on the repository is
no failure. It does not apply, and when none does the result is exit 3.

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
Where `enterprise:` entries are the ones tried, they are tried in the
marker's role first, and in the default role when none applies in it.
It is malformed unless it is one YAML map in which `role` is
`contributor` or `approver`, in lower case, and `expires-at` is
written in decimal digits alone, quoted or not, and is no larger than
`9223372036854775807`. Leading zeros are allowed there. A sign, a
decimal point, an exponent, or a hex, octal or `_`-grouped notation
makes it malformed, and so does a `role` or `expires-at` value that
ends in a newline. Any other key in the map is ignored. It has expired
once the time is `expires-at` or later.

### Where it calls, and what it keeps

The API base follows the host: `https://api.github.com` for
`github.com`, and `https://api.<slug>.ghe.com` for a `ghe.com` tenant.
The command signs a JWT with the App's private key, reads the
installation with `GET /repos/{owner}/{repo}/installation`, and mints
with `POST /app/installations/{id}/access_tokens`.

Tokens are cached under
`${XDG_STATE_HOME:-$HOME/.local/state}/gh-cc-id/cache/`, in one file
of mode 600 for each entry, role and repository. A cached token with
more than five minutes left is printed with no network call. A token
is never served for a repository other than the one it was minted for.
An installation can cover only some of its account's repositories, and
an enterprise App has a separate installation on each org, so a token
that is good for one repository proves nothing about the next.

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

- **It does not register an App under a personal account.** An App is
  owned by an organization, or by the enterprise the organization
  belongs to.
- **It does not click through GitHub.** Creating the App from the
  manifest, installing it and transferring it to an enterprise are
  done in your browser; the skill checks each one afterwards.
- **It does not apply the identity to a session.** `gh` and `git` run
  as you until something hands them the token.
- **It does not put a secret in a repository.** The private keys live
  in the config directory, in the App directory of an App registered
  on this machine, and in the 1Password vaults you push to. The tokens
  live in the state directory. The plugin itself ships no secret.
- **It does not store the private key in the macOS Keychain.** The key
  is a file readable only by you; disk encryption is the protection it
  assumes.
- **It does not remove what it saved.** An App directory stays after a
  push, private key included, until you delete it.
- **It does not fall back to you when a mint fails.** A configured App
  that cannot mint is an error, not a reason to act under your name.
