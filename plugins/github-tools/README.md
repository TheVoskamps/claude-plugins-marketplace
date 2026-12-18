# github-tools

How a GitHub item is named, and who a session works for. The plugin
ships `github-ref`, which parses and validates a reference to an issue,
a pull request or a repository, and resolves a checkout's `origin`
remote to the repository it names, `github-whoami`, which prints the
human's name for a repository, and `github-repo-view`, which reports a
repository's fields, read on that repository's own host. The
`/github-repo-view` skill runs the last of them; the plugin ships no
agent and no hook.

## Why it exists

A reference such as `owner/repo#12` has to be parsed and checked by
every script that accepts one. Before this plugin each of `issues`,
`github-prs`, `sdlc` and `cc-tools` carried rules of its own, and the
copies had drifted: one checked names against ASCII characters under
every locale, while the others used bracket ranges that admit letters
such as `é` under a UTF-8 locale, so the same reference was valid for
one verb and malformed for the next. The lookup of the current
repository differed as well: one resolved `origin` itself and followed
ssh aliases, and the rest took whichever remote `gh` chose.

`github-ref` is the one holder of both. It carries no policy: which
type a caller accepts, which forms, and the words of its refusal stay
with the caller.

`github-whoami` answers a question the API stops answering once GitHub
writes run as an App. The API's current user is then the App's bot, so
`gh api user` and `gh auth status` report `<slug>[bot]`, and a script
that has to name the human, to sign a posted body for instance, cannot
learn the name from `gh`. The name is therefore read from the machine:
a config that maps hosts, owners and repositories to user names, and
git's `user.name` where the config says nothing.

`github-repo-view` closes the gap `github-ref` leaves for a caller that
wants more than a repository's host, owner and name: its default
branch, say, or its visibility. The short way to read those is
`gh repo view --json <fields>` with no repository, which names no host
and lets `gh` pick the remote, so on a GitHub Enterprise checkout, or
in a fork whose `gh` default repository is another remote's, it can
answer for the wrong repository. `github-repo-view` names the
repository on every call, host included.

## Requirements

- bash 3.2 or later, the version macOS ships.
- `git`, `gh` and `ssh` on `PATH`, for every `github-ref` run.
  `github-ref` checks for all of them before it reads its arguments,
  whichever subcommand it is given, and exits 1 naming each one
  missing. It runs them only where the checkout's repository has to be
  resolved, which is also the only place `gh` has to be authenticated,
  for the checkout's host; a reference that names every part runs
  none. The check comes first all the same, so a machine missing one
  fails on its first run rather than on the first short reference.
- `gh`, authenticated for the host of the repository asked about, for
  every `github-repo-view` run.
- `git`, for `github-whoami` wherever the config gives no name for the
  repository, an argument that names every part included: the name is
  then git's.
- [mikefarah `yq`](https://github.com/mikefarah/yq) v4 or later, for
  `github-whoami` on a machine that has its config file. Without that
  file `yq` is never run.

## Running it

With the plugin enabled, `github-ref`, `github-whoami` and
`github-repo-view` are on the `PATH` of the Bash tool in every session,
and are run by bare name. `github-ref` takes:

```text
github-ref item --type issue|pr [--in <host>/<owner>/<repo>] [--prefix <P>] [--] <text>
github-ref repo [--in <host>/<owner>/<repo>] [--] <text>
github-ref name [--] <text>
github-ref origin
```

A process started outside the Bash tool, such as a hook or a launcher
run from a shell, has no plugin directory on its `PATH`. It finds the
scripts in `<installPath>/bin`, where `<installPath>` is the one
`claude plugin list --json` reports for the enabled
`github-tools@thevoskamps`. `github-whoami` and `github-repo-view` run
`github-ref` by bare name, so such a process puts that directory on its
`PATH` before running either.

| Subcommand | What it does |
| --- | --- |
| `item` | Parses an issue or pull-request reference into host, owner, repository, number and type. |
| `repo` | Parses a repository reference into host, owner and repository. |
| `name` | Checks one repository name against the repository-name rule, and nothing else. |
| `origin` | Resolves the checkout's `origin` remote to its repository. It takes no text, and no option but `--`. |

| Option | Subcommands | Meaning |
| --- | --- | --- |
| `--type issue\|pr` | `item`, required | The type the caller expects. Every form takes that type, except that a URL whose path names the other type is malformed. |
| `--in <host>/<owner>/<repo>` | `item`, `repo` | The context repository, for a caller acting in a repository other than the checkout's. With it, no `gh` call is made. |
| `--prefix <P>` | `item` | The context repository's `issue-link-prefix`. `github-ref` reads no repo-config, so without it `<P>N` is not a form. |
| `--` | every subcommand | Ends the options, so a text beginning with `-` is read as text. `origin` accepts it with nothing after it. |

## The grammar

A reference names an item on a GitHub host: a host, an owner, a
repository, a number and a type. A short form leaves out parts, which
come from the **context repository**: `--in`'s when given, and the
checkout's otherwise, resolved as `origin` resolves it.

A repository reference:

| Form | Repository |
| --- | --- |
| `repo` | `repo` under the context repository's owner, on its host |
| `owner/repo` | that repository, on the context repository's host |
| `host/owner/repo` | that repository, on that host |
| `https://host/owner/repo` | the same as `host/owner/repo`; one trailing `/` is ignored |

An item reference:

| Form | Item |
| --- | --- |
| `N`, `#N` | item N in the context repository |
| `<P>N` | the same, under `--prefix <P>` only |
| `<repository>#N` | item N in that repository, `<repository>` being any repository reference above, the URL form included |
| `https://host/owner/repo/issues/N` | issue N in that repository; a trailing `/` is ignored |
| `https://host/owner/repo/pull/N` | pull request N in that repository; a trailing `/` is ignored |

In `<repository>#N`, at most one `/` may stand between the repository
and the `#`, so `host/owner/repo/#N` is accepted. The URL form's own
trailing `/` is that one: `https://host/owner/repo/#N` is accepted, and
a second `/` is refused.

The parts:

- An **owner** is ASCII letters, digits and single hyphens, with no
  leading, trailing or doubled hyphen, optionally followed by one `_`
  and a suffix of ASCII letters and digits, at most 39 characters in
  all. The suffix is the enterprise shortcode GitHub appends to a
  managed user's name, as in `mona-cat_octo`. These are the names
  GitHub issues today: an account name from before its hyphen rules is
  refused.
- A **repository name** is ASCII letters, digits, `.`, `_` and `-`, at
  most 100 characters, and neither `.` nor `..`. GitHub reserves both,
  and a name that passes can be used as one level of a file path.
- A **host** is at most 253 characters of `.`-separated labels, each 1
  to 63 ASCII letters, digits and hyphens, none beginning or ending
  with a hyphen.

Every character check names its characters one by one. What a bracket
range matches follows the locale's collation, so the rules read the
same under `LC_ALL=C` and under a UTF-8 locale.

## Syntax first, lookup second

`github-ref` checks the text's syntax before anything else, so a
malformed reference never costs a `gh` call. It resolves the checkout's
repository only when the text leaves a part out and no `--in` was
given. A text that names every part makes no `gh` call, and neither
does any run under `--in`.

A caller that only wants to know whether a text is well formed, or
which parts it names, can therefore pass any `--in` and compare what
comes back.

## Resolving `origin`

`github-ref origin` is the one place a checkout's repository is looked
up:

1. It reads `git remote get-url origin`.
2. It rewrites that URL to `https://<host>/<path>`, dropping any
   scheme, user and port, for a `<scheme>://` URL and for an scp-like
   `[<user>@]<host>:<path>` one. Any other URL is left as it is.
3. For an ssh URL, an scp-like one or one whose scheme is `ssh`,
   `git+ssh` or `ssh+git`, the host becomes the hostname
   `ssh -G <host>` reports. An alias that a `Host` block in the ssh
   config renames becomes the host it reaches, and `ssh.github.com`
   becomes `github.com`. Where `ssh -G` fails or reports no hostname,
   `github-ref` exits 1. It does not use the host as written: an alias
   taken for a host would name a repository on a host that does not
   exist, or on the wrong one.
4. It hands that URL to `gh repo view <url> --json url --jq .url`. A
   failed call is tried again twice, ten seconds apart, so a passing
   network or API fault does not read as "no repository".
5. It splits the URL `gh` returned, one trailing `/` ignored, into
   host, owner and repository at its first two `/` after `https://`,
   and checks each against the part rules, in that order. Whatever
   follows the second `/` is the repository, so a URL with a further
   path segment is refused for its repository name.

Naming `origin`'s URL is what keeps `gh` from resolving another remote
by its own priority rules. A bare `gh repo view` follows `gh`'s choice,
so in a fork with an `upstream` remote, or a checkout where
`gh repo set-default` named another repository, it answers with that
repository and not `origin`'s. `gh`'s argument parser also takes an
scp-like URL only when it begins `git@`, which is why every one is
rewritten.

## `github-ref`'s output and exit statuses

| Exit | Meaning | Stdout |
| --- | --- | --- |
| 0 | The reference is well formed, or `origin` resolved. | One line, described below; nothing for `name`. |
| 1 | `git`, `gh` or `ssh` is not on `PATH`; or the checkout's repository is needed, its `origin` is an ssh URL, and `ssh -G` fails for its host or reports no hostname. | Nothing. |
| 2 | The text or an argument is malformed, the subcommand is missing or unknown, `item` has no `--type`, a URL names the other type, or the checkout's repository has a part the rules refuse. | A reason line for `item` and `repo`, the refused URL and part for `origin` when the checkout's repository is refused, nothing otherwise. |
| 3 | The checkout's repository is needed and cannot be resolved: the directory is not in a git work tree, it has no `origin` remote, or `gh` cannot resolve its URL after the retries. | Nothing. |

Exit 2 is a refusal and writes nothing to stderr, so each caller words
its own. Exits 1 and 3 are failures, and say why on stderr:

- On exit 1, a line naming each missing tool, or `ssh`'s own error,
  when it failed, and a line naming the host and saying whether
  `ssh -G` failed or reported no hostname.
- On exit 3, git's own error when git failed, `gh`'s error from its
  last try when `gh` failed, the earlier tries' being discarded, or a
  line saying that `gh` answered with no URL.

A caller therefore tells a refusal from a failure by the status, and
shows a failure's stderr rather than replacing it.

On exit 0 the line's fields are separated by `|`:

```text
host|owner|repo|number|type    item; type is issue or pr
host|owner|repo                repo and origin
```

No field is ever omitted and no part can contain `|`, so a caller reads
the line with `IFS='|' read -r`.

On exit 2, `item` and `repo` print one line saying why the text was
refused, so that no caller tests a reference's shape itself to find
out:

- `part|<kind>|<value>` when the text has a form's shape and one of its
  parts fails the part rules. `<kind>` is `host`, `owner` or `repo`,
  and `<value>` the refused part.
- `shape` on every other refusal: a text that matches no form, an empty
  part, a missing or unknown `--type`, a URL naming the other type, and
  a malformed argument, a malformed `--in` included.

A short form resolved through the checkout can also exit 2, when the
repository `gh` returned has a host, owner or name the part rules
refuse. It then prints `part|<kind>|<value>` naming that part of the
checkout's repository, or `shape` in two cases: the refused part holds
a newline, which would break the reason line in two, or the URL `gh`
returned cannot be split. A URL cannot be split when it does not begin
`https://`, or when, one trailing `/` set aside, it holds fewer than two
`/` after that, so `https://github.com/owner/` cannot.

`github-ref origin` on that same refusal prints another shape, the URL
`gh` returned and the refused part, with a `|` between them:

```text
https://github.com/owner/..|..
```

That is one line unless the URL `gh` returned itself holds a newline:
`origin` prints the URL as `gh` gave it, so its output then breaks
wherever the URL and the part do.

When the URL cannot be split, the refused part is the URL itself. A URL
with a further path segment can be split, so its refused part is the
repository: for `https://github.com/owner/repo/extra`, `origin` prints
`https://github.com/owner/repo/extra|repo/extra` and a short form
`part|repo|repo/extra`.

`origin` given any argument other than a lone `--` exits 2 and prints
nothing, as does a run with no subcommand or an unknown one. A caller
of `origin` therefore reads stdout as a repository only on exit 0.

## Reading a repository's fields: `github-repo-view`

```text
github-repo-view [<repo>] --json <fields> [--jq <expr>]
```

It prints fields of one repository, as `gh repo view --json` does, and
always says which repository it means. `<repo>` is a repository
reference in any form the grammar above lists. With none, the
repository is the checkout's, as `github-ref origin` resolves it, so an
ssh alias is followed to its real host and a second remote that `gh`
prefers is ignored.

Once the repository is resolved it runs
`gh repo view <host>/<owner>/<repo> --json <fields>`, with `--jq <expr>`
when one was given. `--json` and `--jq` reach `gh` unchanged, so every
field `gh repo view --json` offers is available, and stdout is `gh`'s
own, byte for byte. `--json` is required. The options may stand on
either side of the repository, and a `--` ends them, so a repository
beginning with `-` can follow it.

A `<repo>` that names host, owner and repository needs no checkout, and
costs the one `gh` call. A short form, or no `<repo>`, costs
`github-ref`'s resolving call as well.

| Exit | Meaning |
| --- | --- |
| 0 | Stdout is `gh`'s output. |
| 1 | `github-ref` is not on `PATH`, `github-ref` failed in a way statuses 2 and 3 do not cover, or `gh repo view` failed. `github-ref`'s or `gh`'s own stderr stands above the script's line. |
| 2 | A usage error, or a repository `github-ref` refuses: the one given, or the checkout's, when none was given or a short form resolves through it. The script's own `gh repo view` was not run, though `github-ref`'s resolving `gh` call may have been. |
| 3 | The checkout's repository is needed, because no repository or a short form was given, and it does not resolve. `github-ref`'s stderr, saying why, stands above the script's line. |

On every exit but 0 the script's own line is the last on stderr and
begins `github-repo-view:`. On exit 2 for a refused repository it says whether
the refused one is the argument or the checkout's, and ends with the
reason `github-ref` printed.

The `/github-tools:github-repo-view` skill takes the same arguments,
runs the script with them, and relays its stdout, or its stderr when it
fails.

## Naming the human: `github-whoami`

```text
github-whoami [<host>/<owner>/<repo>]
```

It prints the name of the human a session works for in a repository,
as one line on stdout and nothing else. With no argument the repository
is the checkout's, as `github-ref origin` resolves it. An argument
names every part, since no short form and no URL is accepted, and is
checked against the part rules; a run given one makes no `gh` call.

The name is the config's when the config has one for the repository,
and git's otherwise. `github-whoami` never asks `gh` who the user is.

### The config

The config is per machine and optional, at
`${XDG_CONFIG_HOME:-$HOME/.config}/github-tools/config.yml`:

```yaml
schema-version: 1
default-user: mona
users:
  github.com/octo-org: mona-work
  octo.ghe.com: mona-cat_octo
  octo.ghe.com/hubbers/attic: mona-alt
```

- `schema-version` is required: a decimal integer of 1 or more. Hex,
  octal and `_`-grouped notation, a fraction and an exponent are each
  refused. A higher value is accepted, up to the largest a 64-bit float
  holds, about 1.8 × 10^308: `yq` reads a decimal beyond that as a
  string, which is refused.
- `users` is optional, a map. Each key is `<host>`, `<host>/<owner>` or
  `<host>/<owner>/<repo>`, every part passing the part rule for its
  kind.
- `default-user` is optional.
- Each `users` value, and `default-user`, is a GitHub user name: a
  string that passes the owner rule. An empty or null value, a number
  and a list are each refused.

The file holds one YAML document, a map. All of it is checked on every
run, so an entry that breaks a rule fails the run for every repository,
not only for the ones its key matches.

An empty `XDG_CONFIG_HOME` counts as unset, so the path is then under
`$HOME/.config`. With `HOME` unset as well the config has no path, and
the run exits 1 without falling back to git.

### Which name wins

A key matches a repository when each of its parts equals the
repository's part of the same kind. Parts are compared without regard
to ASCII letter case, as GitHub compares names, so
`GitHub.com/Octo-Org` matches `github.com/octo-org/attic`.

The most specific match wins, in this order:

1. a `<host>/<owner>/<repo>` key
2. a `<host>/<owner>` key
3. a `<host>` key
4. `default-user`
5. git's `user.name`

Where keys of the same kind differ only in letter case, the first in
the file wins.

### The git fallback

With no config file, or with one in which no key matches and
`default-user` is absent, the name is `git config user.name` as git
resolves it in the current directory. A repository's own `user.name`
therefore wins over the global one. `github-whoami` passes git no `-c`
and sets no `GIT_CONFIG_COUNT` of its own, so nothing but the caller's
git configuration decides the answer.

The two sources hold different kinds of name. A config value is a
GitHub user name, and `user.name` is whatever the human gave git,
usually a full name with spaces. A `user.name` that holds a line break
is refused, since the output is one line, and an empty one counts as
unset.

### Exit statuses

| Exit | Meaning | Output |
| --- | --- | --- |
| 0 | A name resolved. | Stdout is the name. |
| 1 | A command failed in a way no status below covers: `github-ref` is not on `PATH`, `github-ref origin` exited with a status other than 0 or 3, `github-ref repo` exited with a status other than 0 or 2 on the argument or on a config key or value it checks, `XDG_CONFIG_HOME` is empty or unset while `HOME` is unset, `git config user.name` failed for a reason other than being unset, or `user.name` holds a line break. | Stderr names the command or the condition, below `github-ref`'s own stderr where `github-ref` failed. |
| 2 | A usage error: more than one argument, or an argument that is not `<host>/<owner>/<repo>` or has a part the part rules refuse. | Stderr says why. |
| 3 | Nothing resolved: no config key matches and `user.name` is unset, or no argument was given and `github-ref origin` exited 3. | One line on stdout says which. In the second case `github-ref`'s stderr says why. |
| 4 | The config cannot be read, is malformed YAML, or breaks a rule under "The config". | Stderr names the config's path, and the key where one is at fault. |
| 5 | The config file exists and `yq` is not on `PATH`, or is not mikefarah `yq` v4 or later. The config is not read. | Stderr names `yq`. |

A refusal goes to stdout and an abort to stderr. Exit 3 is a refusal: a
caller can show its line as the reason no name was found. Exits 1, 2, 4
and 5 leave stdout empty, and the script's own line on stderr begins
`github-whoami:`. Only exit 2 means `github-ref` refused the
repository: a `github-ref` that fails for another reason, such as a
missing prerequisite, is exit 1, so a broken machine is not reported
as a bad argument. A message
quotes the text at fault as it was given, such as the argument or a
config key, so stderr is one line only where that text holds no line
break, and a line after the first carries no prefix.
