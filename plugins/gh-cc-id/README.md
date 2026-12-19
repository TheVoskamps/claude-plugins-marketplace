# gh-cc-id

GitHub identity for Claude Code: `gh-cc-id` mints GitHub App
installation tokens, so Claude's work on GitHub can run as a bot
account instead of as you. A per-machine config says which App acts
for which repository, org or enterprise, and in which role. Its skills
register an App, hand it over through 1Password, and write that config.
A session launched with the plugin's environment then runs every `gh`
and `git` call as the App the config names for the repository the call
is about.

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
- `gh-cc-id-session-env`, which prints the environment that applies
  the config to a session.
- A `gh` shim and a `git` shim, in `shim/`, which that environment
  puts first on the session's `PATH`.
- Hooks that give an agent the config lists a role other than the
  default one, for the pull request its command names, and that keep
  the file tools away from that role's key and token.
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

Enabling the plugin changes no session by itself. The identity applies
only in a session launched with the variables `gh-cc-id-session-env`
prints, and lives in that session's environment alone: the plugin
writes no git config file and changes no remote, so a shell outside
the session runs `gh` and `git` as you.

No other plugin knows about any of this. A script that calls `gh` or
`git` reaches the shim because the shim is first on `PATH`, and runs
unchanged in a session without it.

## What you need first

- The `github-tools` plugin, enabled. Every command here validates a
  host, an owner or a repository with its `github-ref`, and so does the
  config reader for each `identities` key. Claude Code puts a plugin's
  commands on `PATH` only for a session's Bash tool, so the mint
  command, the shims, the hooks and `gh-cc-id-session-env` look for
  `github-ref` themselves when `PATH` lacks it: in the `github-tools`
  plugin installed beside this one, at the version Claude Code records
  as installed. When this plugin is loaded as a plugin override, which
  `cc-tools`' `cr` does from a folder of plugins, they take the
  `github-tools` of the same override set, and when the set holds none,
  the one installed from the `thevoskamps` marketplace under the config
  directory, `CLAUDE_CONFIG_DIR` or `~/.claude`. An override's folder
  names neither a marketplace nor a version, so the installed copy
  cannot be found from the override's own path.
- mikefarah `yq`, v4 or higher, on `PATH`. It reads the config, and
  there is no fallback parser: with `yq` absent, or another
  implementation under that name, the mint command exits 1 naming `yq`
  before it reads anything. The registration and 1Password scripts
  read YAML and JSON with it too, `gh-cc-id-app-name` excepted.
- `bash`, `openssl` and `curl`.
- To apply the identity to a session: `gh`, `git` and `awk`, and the
  `sandbox` block under "Applying the identity to a session" in your
  Claude Code settings when the config defines a role other than
  `default-role`.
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
  defines. It is the role every `gh` and `git` call gets, except a
  `gh` call a grant covers, as "The grant hooks" describes.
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
  no agent type, and does not read the map to choose a role: the
  grant hooks do.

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
with exit 1. Both are checked, and the key file found and readable,
before a cached token is served, so a key that has gone missing fails
the mint whatever the cache holds. A `--dry-run` that a `repo:` or
`org:` entry answers reads neither.

| Case | Message |
| --- | --- |
| `app-id` is absent, empty, or not an integer in the form above: `0`, `01`, `+1`, `-1`, `0x10`, `0o7`, `1_000`, `"1111111"` and `1.0` are all refused, and so is a value above `18446744073709551615` written without the `!!int` tag. | `identities.<key>.<role> has no decimal integer app-id` |
| `app-id` is from `9223372036854775808` to `18446744073709551615`, or under the `!!int` tag is a decimal integer with no leading zero above that range. | `identities.<key>.<role> app-id <value> is too large for this reader` |
| `private-key` is absent, empty, or not a string. | `identities.<key>.<role> has no private-key` |
| No file is at the path, or a directory is. | `the private key <path> is missing` |
| The file cannot be read. | `the private key <path> is unreadable` |

## The mint command

```text
gh-cc-id-app-token-mint [--dry-run] [--role <role>] <host> <owner> <repo>
```

On success it prints the installation token on stdout and nothing
else. It parses no remote URL: the caller supplies the host, the owner
and the repository. An empty `<repo>` asks for the owner alone, as a
call about an org and none of its repositories does: no `repo:` entry
applies, and the installation looked up is the owner's account's.

The mint command reports and its caller decides. The shims, the
credential helper and the grant hooks each act on the statuses below
in their own way.

| Exit | Meaning |
| --- | --- |
| 0 | The token is on stdout. Under `--dry-run`, an App applies and stdout is empty. |
| 1 | An App entry applies and the mint failed, an API call failed while an `enterprise:` entry was tried, a required tool is missing, or `github-ref` fails other than by refusing the host, owner or repository, as it does when a tool of its own is missing. stderr names the cause, below `github-ref`'s own error in the last case. |
| 2 | A usage error, such as a `--role` other than `contributor` or `approver` or a fourth argument, or a host, owner or repository `github-ref` refuses. No network call is made. |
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

The role is `--role`'s value, or `default-role` without the flag.
Nothing else chooses it: the command reads no file under the state
directory to decide a role, takes no pull-request number, and reads no
environment variable for one.

Whoever can run the command and read the role's key can mint in that
role, so what keeps a role other than `default-role` to the agent the
config lists for it is that the session cannot read that role's key.
"Applying the identity to a session" gives the settings that see to
it.

### Asking without minting

`--dry-run` answers whether an App applies, with the exit statuses
above, and mints nothing and prints nothing on stdout. It reads and
validates the config and finds the applying entry for the role as a
mint would. For a `repo:` or `org:` entry that is the whole of it: no
API call is made. For `enterprise:` entries it asks GitHub, as a mint
does, whether each candidate App is installed.

The shims run it before every mint, which is what lets them tell "no
App here, run as the user" from "an App applies and its mint failed".

### Where it calls, and what it keeps

The API base follows the host: `https://api.github.com` for
`github.com`, and `https://api.<slug>.ghe.com` for a `ghe.com` tenant.
The command signs a JWT with the App's private key, reads the
installation with `GET /repos/{owner}/{repo}/installation`, and mints
with `POST /app/installations/{id}/access_tokens`.

Only a `default-role` token is cached, under
`${XDG_STATE_HOME:-$HOME/.local/state}/gh-cc-id/cache/`, in one file
of mode 600 for each entry and repository, or owner for a mint about
the owner alone. A cached token with more than five minutes left is
printed with no network call. A token is never served for a repository
other than the one it was minted for. An installation can cover only
some of its account's repositories, and an enterprise App has a
separate installation on each org, so a token that is good for one
repository proves nothing about the next.

A token of any other role is never written to the cache and never
served from it: each such mint signs with the private key and asks
GitHub. The cache is a file every process of yours can read, so a
cached approver token would hand the approver role to any command in
the session.

Such a token is also narrower than the App's installation. The mint
asks for it with the `pull_requests` write permission and no other,
and for the target repository alone, so GitHub refuses it for every
other repository and every other kind of write. A mint about an owner
alone names no repository and gets the permission limit only. The
repository's name goes into the request as written, which is safe
because `github-ref` refuses a name holding anything but letters,
digits, `.`, `_` and `-`, so such a mint is a usage error, exit 2,
before any request. A `default-role` token keeps everything its
installation grants.

Every API call gives up after 30 seconds, and counts as failed.

The command puts the token on stdout and, for `default-role`, in the
cache, and nowhere else. No message on stderr carries a token or a JWT, and the
JWT reaches `curl` on stdin, never in an argument list.

## The credential helper

```text
gh-cc-id-app-git-credential-helper get|store|erase
```

On `get`, git hands the helper a host and a path. The helper runs the
mint command for that host, owner and repository, with no `--role`, so
git always pushes and fetches in the default role, in a command a
grant covers too.

- When the mint succeeds, it answers `username=x-access-token` and
  the token as the password.
- When there is no App here, it answers nothing and exits 0, so git
  goes on to its next helper and your own credential applies.
- On any other failure it answers `quit=1` and exits 1, with the mint
  command's message on stderr. `quit=1` makes git stop and ask no
  later helper, so a failed mint never falls through to your login.

It answers nothing for a protocol other than `https`, and for a
request with no owner and repository path. Git sends that path only
when `credential.useHttpPath` is true. `store` and `erase` are
ignored.

The session environment is what configures git to use the helper. Git
asks no credential helper for an SSH remote, which is why the `git`
shim sends such a remote over HTTPS where an App applies.

## Applying the identity to a session

```text
gh-cc-id-session-env
```

A launcher runs this before the session exists and adds what it prints
to the environment it starts Claude Code in. No session exists yet to
put the plugin's commands on `PATH`, so the launcher runs it by its
path in the installed plugin, `bin/gh-cc-id-session-env`. It prints
one `NAME=value` per line, the value unquoted and running to the end
of the line:

| Variable | Value |
| --- | --- |
| `PATH` | The plugin's `shim/` directory, then the `PATH` the script was run with, less any `gh-cc-id` shim directory already on it. |
| `GH_CC_ID_REAL_GH` | The absolute path of the `gh` found on that `PATH` behind the shims. |
| `GH_CC_ID_REAL_GIT` | The absolute path of the `git` found there. |
| `GH_CC_ID_SESSION` | A random identifier made for this launch. The shims key their per-session caches on it. |
| `GIT_CONFIG_COUNT`, `GIT_CONFIG_KEY_<n>`, `GIT_CONFIG_VALUE_<n>` | Git config carried in the environment, which git reads above every config file. The pairs are numbered on from a `GIT_CONFIG_COUNT` already set, whose own pairs stay in force. |

A directory put first on `PATH` at launch stays first inside the
session, in a subagent's and a headless session's Bash tool too. A
plugin's own `bin/` comes after your `PATH` entries, so a `gh` placed
there would not shadow the real one; that is why the shims have a
directory of their own and a launcher has to put it there.

For each host with an `identities` entry that names Apps, the git
config sets `credential.https://<host>.useHttpPath=true`, so git hands
that host's helpers the repository's path, which is what the plugin's
helper picks the App by. Every other host's credentials are looked up
as before. It also sets that host's credential helpers, in this order:

1. An empty value, which clears every helper configured before it.
   Git then neither asks your own helper first nor hands it an App
   token to store.
2. `gh-cc-id-app-git-credential-helper`, by absolute path.
3. The real `gh`, as `gh auth git-credential` with `GH_TOKEN` and
   `GH_ENTERPRISE_TOKEN` cleared, so an HTTPS repository no App covers
   gets your `gh` login.

It sets no `url.<base>.insteadOf` key. That is the `git` shim's work,
one exact URL at a time.

The script prints nothing on stdout unless it exits 0, so a launcher
never starts a session on part of the environment, or on a config
every `gh` call would fail against:

| Exit | Meaning |
| --- | --- |
| 0 | The variables are on stdout. |
| 1 | Any other failure, such as a missing `gh`, `git`, `yq`, `openssl` or `github-ref`, or a `GIT_CONFIG_COUNT` that is not a count. stderr names the cause. |
| 2 | A usage error: the script takes no argument. |
| 4 | The config is absent, malformed or invalid, as the mint command defines it, a `schema-version: 1` config included. |

A session launched without these variables has no shim on `PATH` and
behaves as if the plugin were not enabled: the hooks run, write no
grant and mint nothing. That is how to launch a session for work that
needs your own rights, such as repository administration.

### The settings that protect a role's key

A **protected key** is the `private-key` file of a role other than
`default-role` that an `identities` entry defines: with the config
above, the approver's. Any command that can read it can mint in that
role, so the session must not be able to. A plugin cannot supply the
setting that sees to it. It goes in your Claude Code user settings, or
in a file passed with `--settings`:

```json
"sandbox": {
  "enabled": true,
  "allowUnsandboxedCommands": false,
  "filesystem": {"disabled": true},
  "network": {"allowedDomains": ["*"]},
  "credentials": {
    "files": [
      {"path": "~/.config/gh-cc-id/<protected key file>", "mode": "mask"}
    ]
  }
}
```

`credentials.files` needs one `mask` entry for each protected key. An
entry names a file: one naming the config directory protects nothing
in it. The rest of the block turns the sandbox on for the masks alone,
leaving every other file readable and the network reachable, `git`
over SSH included.

The `gh` shim enforces this. On every call it tries to read each
protected key, and while it can read one it runs no `gh` and exits 1,
naming the key and the `mask` entry your settings lack for it. A
session with a missing entry therefore fails at its first `gh` call
instead of running with the key exposed. A config whose entries define
`default-role` alone has no protected key and needs no `sandbox`
block.

The mask covers Bash commands. The file tools are covered by
`file-guard.sh`, and hooks run outside the sandbox, which is what lets
a grant hook mint with a key the session cannot read.

## The `gh` shim

`shim/gh` runs the real `gh`, the path in `GH_CC_ID_REAL_GH`, as the
App the config names for the repository the call is about. With
`GH_CC_ID_REAL_GH` or `GH_CC_ID_SESSION` unset it runs no `gh` and
exits 1. For each call it:

1. Refuses while it can read a protected key, as above.
2. Refuses when `GH_CC_ID_GRANT` is set and names no grant, whatever
   the call is.
3. Works out the host, owner and repository the call is about.
4. Runs the real `gh` with the grant's token, and no mint command,
   when the call names the grant's pull request.
5. Otherwise runs `gh-cc-id-app-token-mint --dry-run` for the target,
   with no `--role`:
   - Exit 3, no App: it runs the real `gh` with `GH_TOKEN` and
     `GH_ENTERPRISE_TOKEN` unset, so the call runs as you.
   - Exit 0: it mints, and runs the real `gh` with the token in
     `GH_TOKEN`, and in `GH_ENTERPRISE_TOKEN` as well when the host is
     a GitHub Enterprise Server host, and the target's host in
     `GH_HOST`. A mint that then fails stops the call with the mint
     command's status and stderr.
   - Any other exit: it runs no `gh`, and exits with that status and
     the mint command's stderr.

The shim never chooses a role. It passes the mint command no `--role`
and reads no flag such as `--approve` to decide one, so
`gh pr review --approve` run by an agent the config does not list is
made as the default role's App, and GitHub refuses it where that App
opened the pull request.

### Which repository a call is about

The target is the one `gh` itself would act on, so the token is minted
for the repository the request reaches:

- **`gh pr` and `gh issue`** act on the repository of a pull-request
  or issue URL the verb names, whatever `--repo` says; otherwise on
  `--repo` or `-R`, then `GH_REPO`, then the checkout's repository.
- **`gh repo view`, `clone`, `edit`, `delete`, `archive`, `unarchive`,
  `sync` and `set-default`** act on the repository their first
  argument names, as a URL or `[<host>/]<owner>/<repo>`. With none,
  or with a name that has no owner, they are read as the commands
  below.
- **`gh api`** takes its host from an endpoint that is a URL, else
  from `--hostname`, else `gh`'s default host, and never from
  `GH_REPO` or the checkout. Its owner and repository are the ones an
  endpoint beginning `repos/<owner>/<repo>` or `orgs/<org>` names.
  For `gh api graphql` they are the fields `owner=` and `repo=`, or
  `name=` where there is no `repo=`. Failing those, they are
  `GH_REPO`'s, then the checkout's.
- **`gh auth token`** takes its host as `gh api` does, and `GH_REPO`'s
  owner and repository, else the checkout's. `gh` itself ignores
  `GH_REPO` there, so a script that sets it on `gh auth token` gets
  the token for the repository it names instead of the checkout's.
- **Every other `gh auth` verb** runs as you and mints nothing. Such a
  verb logs you in or out, or reports or changes your own login, which
  a token in `GH_TOKEN` would refuse or stand in for.
- **Any other command** takes `--repo` or `-R`, then `GH_REPO`, then
  the checkout's repository.

A call that names an owner other than the checkout's and no repository
is about the owner alone. A call that names no owner, run where no
checkout gives one, runs as you and mints nothing, as `gh api user`
does outside a repository.

`gh api` fills the placeholders `{owner}`, `{repo}` and `{branch}`,
and `:owner`, `:repo` and `:branch`, in its endpoint and `--field`
values. It fills them from `GH_REPO`, else from the checkout, whose
remote it picks by `GH_HOST`, whatever host `--hostname` sends the
request to. The shim runs the real `gh` with `GH_HOST` set to the
target's host, under which `gh` could fill from another remote. So
where the caller set no `GH_REPO`, the shim pins the fill by handing
`gh` the checkout's repository in `GH_REPO`.

`gh` fails a branch placeholder under `GH_REPO`, so for a call holding
one the shim fills every placeholder itself, the branch from the
checkout's `HEAD`. It refuses such a call, running no `gh`, when a
filled `--field` value would read as something other than text, such
as `@<file>`, a number or `true`, or when the filled text holds a
placeholder `gh` would fill again: in both cases `gh` would send
something other than what it sends for the call as written.

The shim also refuses, with exit 1 and the cause on stderr, a call
whose target it cannot settle as `gh` would: a target host that is not
ASCII, or a checkout with more than 12 remotes of which two that `gh`
may order either way name different repositories. A call that runs as
you without a mint, as a `gh auth` verb other than `token` and a call
with no owner outside a checkout do, has no App or grant to match its
host against, so its host reaches `gh` as written, ASCII or not.

### The origin cache

The checkout's repository comes from `github-ref origin`, which asks
GitHub. The shim keeps each origin URL's answer for the life of the
session, in a file of mode 600 under
`${XDG_STATE_HOME:-$HOME/.local/state}/gh-cc-id/origin/<GH_CC_ID_SESSION>/`
named by the SHA-256 of the URL. Calls run one after another make one
lookup per origin URL. Nothing serializes the lookup, so calls started
together on an empty cache may each make one; each writes the file
whole and renames it into place, so no call reads a partial one. A
failed lookup caches nothing.

The cache is keyed on the launch because a repository can be renamed
or transferred: a later session that read an older answer would mint
for the wrong owner.

### Retries

When the real `gh` exits non-zero and its stderr names a transient
cause — a connection error, a timeout, an HTTP 5xx or 429 status, or a
rate limit — the shim retries, at most 3 times, after waits of 2, 4
and 8 seconds. Each retry first reads the target under the same token,
`gh api --hostname <host> repos/<owner>/<repo>`, or the owner where
the target is an owner alone, and a failed read uses that retry up.
Once the read succeeds, the shim runs the call again only where that
cannot duplicate a write:

- the call only reads: a `gh api` `GET`, a `gh api graphql` call whose
  query is not a mutation, or a verb such as `view`, `list`, `diff`,
  `checks` and `status`;
- the call is a `gh api` `PATCH`, `PUT` or `DELETE`, which sent twice
  leaves what sent once does;
- the call creates a comment, a review, an issue or a pull request,
  and a read of the target's items of that kind, created since a
  minute before the call, finds none carrying the body the call sent.
  A review sent with no body is matched on its state instead.

Any other call is not run again, and the shim exits with the failed
call's status: a GraphQL mutation, a create with no body to look for,
and every `gh auth` verb, whose stderr can carry a credential and so
is never held. The stderr of every failed run reaches the caller.

## The `git` shim

`shim/git` runs the real `git`, the path in `GH_CC_ID_REAL_GIT`. With
that or `GH_CC_ID_SESSION` unset it runs no `git` and exits 1.

An App has no SSH key: GitHub takes its installation token over HTTPS
alone. Git's `url.<base>.insteadOf` could send an SSH remote over
HTTPS, but it matches a URL by prefix, so a rule written for
`<owner>/<repo>` also catches `<owner>/<repo>-tools`. The shim
therefore rewrites one exact URL at a time, and only where an App
applies. For each call it:

1. Collects the SSH URLs the call can reach: every `remote.<name>.url`
   and `remote.<name>.pushurl` of the repository the call runs in, and
   every argument that is one, as `[<user>@]<host>:<owner>/<repo>` or
   `ssh://[<user>@]<host>/<owner>/<repo>`, with or without a trailing
   `.git`. An argument in the first form counts only with its
   `<user>@`, since a revision such as `HEAD:docs/file` has the same
   shape. The host is the one `ssh -G` reports for it, so an alias
   from your SSH config counts as the host it reaches, and
   `ssh.github.com` is `github.com`.
2. Runs `gh-cc-id-app-token-mint --dry-run` for each URL's host, owner
   and repository:
   - Exit 0: the call gets
     `-c url.https://<host>/<owner>/<repo>.git.insteadOf=<the URL>`,
     and the credential helpers supply the App's token.
   - Exit 3: the call gets `-c url.<the URL>.insteadOf=<the URL>`,
     which leaves it as it is. Git applies the longest matching base,
     so this URL stays on SSH, under your key, even where another
     URL's rule is a prefix of it.
   - Any other exit: no `git` runs, and the shim exits with that
     status and the mint command's stderr.
3. Runs the real `git` with those options ahead of the call's own
   arguments.

No git command is singled out: a call that reaches no remote has no
URL to rewrite, and needs neither `github-ref` nor the mint command.
The shim writes no git config file and changes no remote's URL, so a
shell outside the session reads the remote as it was. Inside the
session, `git remote get-url` reports a rewritten remote's HTTPS URL,
and `git config --get remote.<name>.url` the URL as written. Each
URL's result is kept for the life of the session, in a file
of mode 600 under
`${XDG_STATE_HOME:-$HOME/.local/state}/gh-cc-id/git-url/<GH_CC_ID_SESSION>/`
named by the SHA-256 of the URL.

A URL the call reaches that the shim does not collect, such as a
submodule's, can still match a collected URL's rule by prefix.

When the real `git` exits non-zero on a call that reaches a remote,
and its stderr names a transient cause, as the `gh` shim reads one,
the shim runs the same call again, at most 3 times, after waits of 2,
4 and 8 seconds. The stderr of every failed run reaches the caller.

The calls that reach a remote are `clone`, `fetch`, `pull`, `push`,
`ls-remote` and `archive`, `remote` with `add`, `update`, `prune`,
`show` or `set-head`, and `submodule` with `add` or `update`. Any
other call is never run again, because a transient cause on its stderr
is not a remote's, as when a `commit`'s hook prints a timeout.

## The grant hooks

`default-role` is every call's role. The hooks in `hooks/hooks.json`
are the one way a call gets another: they give a listed agent's
command its role, for the one pull request the command names, for the
length of that command.

A **listed agent** is one whose agent type is a key of the config's
`agent-roles` with a role other than `default-role`: with the config
above, `sdlc:pr-approver`. The main session has no agent type, so it
is never listed.

A **grant** is a file of mode 600 under
`${XDG_STATE_HOME:-$HOME/.local/state}/gh-cc-id/grants/`, with a
random name. It is a YAML map holding the pull request's host, owner,
repository and number, the role, the token, and whose it is: the
process ID of the session's `claude` process, and the agent ID and
tool-use ID of the hook event it was written for. It also records, as
`background`, whether that call runs its command in the background.

The token is good for the grant's repository alone, with the
`pull_requests` write permission and no other, as the mint command
limits every token of a role other than `default-role`.

### Writing a grant

`grant-write.sh` runs before every Bash command. It writes a grant
when all of these hold:

- the session was launched with the session environment;
- the command is a listed agent's;
- a word of the command is a pull-request reference naming its host,
  owner, repository and number: `<host>/<owner>/<repo>#<n>` or a
  pull-request URL. A bare number or `#<n>` gets no grant.

It then runs `gh-cc-id-app-token-mint --role <role>` for the first
such reference's repository:

- Exit 0: it writes the grant and rewrites the command to begin by
  exporting `GH_CC_ID_GRANT`, set to the grant's name. It returns no
  permission decision, so the command is still judged as any other.
  The token appears in the grant alone, never in the command.
- Exit 3, no App: it writes no grant and changes nothing.
- Any other exit: it blocks the command, and the agent is shown the
  mint command's stderr.

It also blocks the command, and the agent is shown `github-ref`'s
error, when `github-ref` fails other than by refusing: on a word of
the command it is asked to read as a pull-request reference, or on a
key of the config. A failure says nothing about whether the command
names a pull request, so the hook does not let the command run in the
default role on a guess.

For the same reason it blocks a listed agent's command when it cannot
find `github-ref` at all and a word of the command could be such a
reference: a URL, or a word shaped `<host>/<owner>/<repo>#<n>`. The
agent is shown that `github-ref` was not found, the role it could not
be given, and that `github-tools` has to be installed or enabled.
Without `github-ref` the hook cannot check the config either, so it
reads the agent's role from it as written. An unlisted agent's
command, and a listed agent's command with no such word, run as they
stand.

In every other case, an absent or invalid config included, it writes
no grant, prints nothing and blocks nothing.

Once the mint has returned a token, the hook either hands back the
rewritten command or leaves no grant and revokes the token. A minted
token with no grant would stay valid until it expires, with nothing to
revoke it, and a grant whose command runs without `GH_CC_ID_GRANT`
would outlive its use:

- When it cannot make the rewritten command or write the grant, it
  revokes the token and blocks the command. The reason the agent is
  shown says whether the revoke went through.
- When it cannot print the rewritten command, or a signal stops it
  first, it deletes the grant and revokes the token.
- When the mint command prints something other than a token, it
  revokes each word of the output shaped like one and blocks the
  command.

The hook builds the rewritten command before it writes the grant, and
writes the grant to a temporary file it then renames into place, so a
grant exists only once printing is all that is left. The temporary
file's name carries the hook's process ID. Should the hook be killed
before the rename, the file stays, and a later hook run revokes the
token in it once that process is gone.

Under `GH_CC_ID_GRANT`, the `gh` shim runs a call with the grant's
token when the call names the grant's pull request, by host, owner,
repository and number:

- `gh pr <verb>` given the number or the URL;
- a `gh api` endpoint under `repos/<owner>/<repo>/pulls/<n>`;
- a `gh api graphql` call whose fields name the repository and carry
  the number as `pr=`, or else `number=`.

So one command makes every one of its calls about that pull request in
the listed role — the read before a write, the write, and the reads
after it — and its calls about anything else in the default role. A
`GH_CC_ID_GRANT` that names no grant, or a file that is not one,
refuses every call of the command.

### Revoking a grant

`grant-revoke.sh` revokes a grant's token on GitHub and deletes the
grant when:

- the command it was written for ends, whether it succeeded or failed,
  unless the call runs its command in the background;
- its agent stops, which covers a command that was blocked after the
  grant was written and so never ran;
- its session ends;
- its `claude` process no longer exists, whichever session notices.

A call run in the background reports as finished when its command
starts, so ending the grant there would take the token away from a
command still using it. Such a grant lasts until its agent stops, its
session ends or its `claude` process is gone.

`grant-write.sh` applies the last of these too, on every Bash command,
so a grant orphaned by a crashed session is revoked by the next Bash
command of any session. It does so in a detached process the command
does not wait for, which says nothing when a revoke fails, so a revoke
that cannot reach GitHub holds up no Bash call. Both hooks also revoke
the token in a temporary grant file whose `grant-write.sh` process no
longer exists, and delete the file.

A grant is deleted once GitHub has revoked the token or answers that
it is no longer valid. When the revoke fails otherwise, the grant
stays, marked as ended, and every later run of either hook tries again
until it is gone. No grant is revoked on its age, so a command that
runs long keeps its grant.

### Guarding the file tools

A `mask` entry stops a Bash command from reading a protected key, and
does not stop the Read tool. `file-guard.sh` denies a Read, Edit,
Write, Grep or NotebookEdit call when the path it names, with symlinks
resolved, is a protected key, or is the grants directory or a path
inside it. It also denies a Grep on a directory that contains either,
`/` included, a Grep naming no path being one on the working
directory.

A path is a protected one when it names the same file, however it is
spelled. On a case-insensitive file system, as macOS's default is, a
key's name in another case reaches the key, so comparing the text of
the two paths would let it through. A relative path is taken against
the call's working directory.

It covers those tools alone. A file tool that another plugin or an MCP
server adds is not guarded.

## What it deliberately does not do

- **It does not register an App under a personal account.** An App is
  owned by an organization, or by the enterprise the organization
  belongs to.
- **It does not click through GitHub.** Creating the App from the
  manifest, installing it and transferring it to an enterprise are
  done in your browser; the skill checks each one afterwards.
- **It does not launch the session.** `gh-cc-id-session-env` prints
  the environment; starting Claude Code in it is a launcher's work.
- **It does not change who authors a commit.** A commit keeps the
  author git config gives it, and one the App pushes is unsigned. Only
  the push and the writes on GitHub are the App's.
- **It does not reach across orgs.** An installation token covers one
  org, so a call about a repository in one org cannot see a private
  repository in another.
- **It does not hide a grant from your other processes.** While a
  listed agent's command runs, its grant is a file your own processes
  can read. The file tools are kept from it; a second agent's Bash
  command is not.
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
