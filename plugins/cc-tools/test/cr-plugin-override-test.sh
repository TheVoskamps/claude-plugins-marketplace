#!/usr/bin/env bash
#
# cr-plugin-override-test.sh -- drive plugins/cc-tools/bin/cr-plugin-override
# under the bash 3.2 macOS ships, with HOME and XDG_STATE_HOME pointed at
# scratch directories, a stub gh answering from files, a stub ssh and a
# stub security and a stub sleep first on PATH, this checkout's
# github-tools bin/ after them, and a git config that turns
# https://github.com/ into bare repositories in the sandbox: the
# prerequisites, the account and its override set, every source form, issue
# resolution, the plugins a source touches, the conflicts and their exit
# statuses, the marker, the cache and the untouched checkout, clear, list
# and every prune verdict, and the retries of gh calls and fetches.
#
# Needs git and jq on PATH, and plugins/github-tools/bin/github-ref in the
# same checkout. Reaches no network.
#
# Usage: cr-plugin-override-test.sh    (exit 0 when every case passes)

set -uo pipefail

TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CPO="$TEST_DIR/../bin/cr-plugin-override"
GITHUB_TOOLS_BIN="$(cd "$TEST_DIR/../../github-tools/bin" && pwd)"
SANDBOX="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/cr-plugin-override-test.XXXXXX")" && pwd -P)"
trap 'rm -rf "$SANDBOX"' EXIT
FAILURES=0

# check <actual> <expected> <label>: passes when the two are equal, and
# otherwise prints both and counts a failure in FAILURES.
check() {
  if [ "$1" = "$2" ]; then
    echo "PASS  $3"
  else
    echo "FAIL  $3"
    echo "      expected: $2"
    echo "      actual:   $1"
    FAILURES=$((FAILURES + 1))
  fi
}

# check_contains <actual> <substring> <label>: passes when the actual
# text contains the substring, and otherwise prints both and counts a
# failure in FAILURES.
check_contains() {
  case "$1" in
    *"$2"*) echo "PASS  $3" ;;
    *)
      echo "FAIL  $3"
      echo "      expected to contain: $2"
      echo "      actual:              $1"
      FAILURES=$((FAILURES + 1))
      ;;
  esac
}

export HOME="$SANDBOX/home"
export XDG_STATE_HOME="$SANDBOX/state"
mkdir -p "$HOME"
unset CLAUDE_CONFIG_DIR GH_TOKEN XDG_CONFIG_HOME
export GIT_CEILING_DIRECTORIES="$SANDBOX"
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
# https://github.com/<owner>/<repo>.git is the bare repository
# $SANDBOX/remotes/<owner>/<repo>.git.
export GIT_CONFIG_GLOBAL="$SANDBOX/gitconfig"
export GIT_CONFIG_NOSYSTEM=1
cat >"$GIT_CONFIG_GLOBAL" <<EOF
[init]
  defaultBranch = main
[url "file://$SANDBOX/remotes/"]
  insteadOf = https://github.com/
[protocol "file"]
  allow = always
EOF

STATE="$XDG_STATE_HOME/cc-tools"
SET="$STATE/plugin-overrides/default"
CACHE="$STATE/plugin-overrides-cache/default/github.com/owner/repo.git"

# The stub gh appends its arguments, one line per call, to $SANDBOX/gh.calls
# and GH_TOKEN, `unset` when it is, to $SANDBOX/gh.token. With
# $SANDBOX/gh.down present it fails as an unreachable gh does, and with
# $SANDBOX/gh.flaky holding a count above 0 it does the same and lowers the
# count by one. It answers
# `repo view <url> ...` with <url> less its .git, `api --hostname <host>
# graphql ...` with $SANDBOX/api/graphql/<owner>/<name>/<number>.json, and
# `api --hostname <host> <path>` with $SANDBOX/api/<path>.json, failing as a
# 404 when the file is absent.
mkdir -p "$SANDBOX/bin" "$SANDBOX/api"
cat >"$SANDBOX/bin/gh" <<EOF
#!/bin/sh
printf '%s\n' "\$*" >>"$SANDBOX/gh.calls"
echo "\${GH_TOKEN-unset}" >>"$SANDBOX/gh.token"
if [ -f "$SANDBOX/gh.down" ]; then
  echo "error connecting to api.github.com" >&2
  exit 1
fi
n=\$(cat "$SANDBOX/gh.flaky" 2>/dev/null || echo 0)
if [ "\$n" -gt 0 ]; then
  echo \$((n - 1)) >"$SANDBOX/gh.flaky"
  echo "error connecting to api.github.com" >&2
  exit 1
fi
if [ "\$1 \$2" = "repo view" ]; then
  echo "\${3%.git}"
  exit 0
fi
shift 3
if [ "\$1" = graphql ]; then
  for a in "\$@"; do
    case "\$a" in
      owner=*) o=\${a#owner=} ;;
      name=*) n=\${a#name=} ;;
      number=*) k=\${a#number=} ;;
    esac
  done
  f="$SANDBOX/api/graphql/\$o/\$n/\$k.json"
else
  f="$SANDBOX/api/\$1.json"
fi
if [ -f "\$f" ]; then
  /bin/cat "\$f"
  exit 0
fi
echo '{"message": "Not Found"}'
echo "gh: Not Found (HTTP 404)" >&2
exit 1
EOF
chmod +x "$SANDBOX/bin/gh"

# The stub ssh answers `-G -- <host>` naming <host> as its hostname, so
# github-ref resolves the checkout's scp-like origin, which the git config
# above leaves alone, with no ssh configuration of the machine's.
cat >"$SANDBOX/bin/ssh" <<'EOF'
#!/bin/sh
printf 'host %s\nhostname %s\n' "$3" "$3"
EOF
chmod +x "$SANDBOX/bin/ssh"

# The stub security appends its arguments to $SANDBOX/security.calls,
# prints $SANDBOX/security.token, and $SANDBOX/security.err on stderr, and
# exits with the status in $SANDBOX/security.rc, 0 when absent.
cat >"$SANDBOX/bin/security" <<EOF
#!/bin/sh
printf '%s\n' "\$*" >>"$SANDBOX/security.calls"
/bin/cat "$SANDBOX/security.token" 2>/dev/null
[ ! -f "$SANDBOX/security.err" ] || /bin/cat "$SANDBOX/security.err" >&2
exit "\$(/bin/cat "$SANDBOX/security.rc" 2>/dev/null || echo 0)"
EOF
chmod +x "$SANDBOX/bin/security"

# The stub sleep appends its argument to $SANDBOX/sleeps, so the retry
# schedule costs nothing.
cat >"$SANDBOX/bin/sleep" <<EOF
#!/bin/sh
printf '%s\n' "\$1" >>"$SANDBOX/sleeps"
EOF
chmod +x "$SANDBOX/bin/sleep"

# run <dir> <arg>… -- run the script from <dir>; leaves OUT, ERR, RC, GH
# (gh's calls), GHT (GH_TOKEN at each gh call) and SLEEPS (each sleep's
# seconds, space-separated).
run() {
  local dir=$1
  shift
  rm -f "$SANDBOX/gh.calls" "$SANDBOX/gh.token" "$SANDBOX/security.calls" "$SANDBOX/sleeps"
  OUT=$(cd "$dir" && PATH="$SANDBOX/bin:$GITHUB_TOOLS_BIN:$PATH" /bin/bash "$CPO" "$@" 2>"$SANDBOX/stderr")
  RC=$?
  ERR=$(cat "$SANDBOX/stderr")
  GH=$(cat "$SANDBOX/gh.calls" 2>/dev/null)
  GHT=$(cat "$SANDBOX/gh.token" 2>/dev/null)
  SLEEPS=$(cat "$SANDBOX/sleeps" 2>/dev/null | tr '\n' ' ')
}

# api <path> <json> -- what the stub gh answers for `api <path>`.
api() {
  mkdir -p "$(dirname "$SANDBOX/api/$1")"
  printf '%s\n' "$2" >"$SANDBOX/api/$1.json"
}

# pull <number> <state> <merged_at> <head> <base> -- the issue and pull
# request answers for pull request <number> in owner/repo.
pull() {
  api "repos/owner/repo/issues/$1" "{\"number\": $1, \"pull_request\": {}}"
  api "repos/owner/repo/pulls/$1" \
    "{\"number\": $1, \"state\": \"$2\", \"merged_at\": $3, \"head\": {\"sha\": \"$4\"}, \"base\": {\"ref\": \"$5\"}}"
}

# closing <issue> <number>:<state>… -- issue <issue> in owner/repo, closed by
# the pull requests given.
closing() {
  local issue=$1 nodes='' p
  shift
  api "repos/owner/repo/issues/$issue" "{\"number\": $issue}"
  for p in "$@"; do
    nodes="$nodes${nodes:+, }{\"number\": ${p%%:*}, \"state\": \"${p#*:}\", \"url\": \"https://github.com/owner/repo/pull/${p%%:*}\", \"repository\": {\"nameWithOwner\": \"owner/repo\"}}"
  done
  mkdir -p "$SANDBOX/api/graphql/owner/repo"
  printf '{"data": {"repository": {"issue": {"closedByPullRequestsReferences": {"nodes": [%s]}}}}}\n' "$nodes" \
    >"$SANDBOX/api/graphql/owner/repo/$issue.json"
}

# overrides -- the name of every entry in the default set, one per line, a
# leftover staging or trash folder included; nothing when there is no set.
overrides() {
  (cd "$SET" 2>/dev/null && ls -A)
}

# marker <plugin> -- the plugin's marker.
marker() {
  cat "$SET/$1/.cr-plugin-override.yml"
}

# --- the repository ---------------------------------------------------------
REMOTE="$SANDBOX/remotes/owner/repo.git"
W="$SANDBOX/work"
git init -q --bare "$REMOTE"
git init -q "$W"
mkdir -p "$W/plugins/alpha/.claude-plugin" "$W/plugins/alpha/bin" "$W/plugins/alpha/nested/.claude-plugin" \
  "$W/plugins/beta/.claude-plugin"
echo '{"name": "alpha"}' >"$W/plugins/alpha/.claude-plugin/plugin.json"
printf '#!/bin/sh\necho alpha\n' >"$W/plugins/alpha/bin/a"
chmod +x "$W/plugins/alpha/bin/a"
echo '{"name": "alpha-nested"}' >"$W/plugins/alpha/nested/.claude-plugin/plugin.json"
echo '{"name": "beta"}' >"$W/plugins/beta/.claude-plugin/plugin.json"
echo readme >"$W/README.md"
git -C "$W" add -A
git -C "$W" commit -qm base
git -C "$W" push -q "$REMOTE" main
api repos/owner/repo '{"default_branch": "main"}'

# pr <number> -- commit the work tree's changes on top of main and push them
# as refs/pull/<number>/head, as GitHub keeps every pull request's head,
# a fork's included; set HEAD_SHA to the commit.
pr() {
  git -C "$W" add -A
  git -C "$W" commit -qm "pr $1"
  HEAD_SHA=$(git -C "$W" rev-parse HEAD)
  git -C "$W" push -q "$REMOTE" "HEAD:refs/pull/$1/head"
  git -C "$W" checkout -q --detach main
}

git -C "$W" checkout -q --detach main
echo five >>"$W/plugins/alpha/bin/a"
pr 5
PR5=$HEAD_SHA
pull 5 open null "$PR5" main

echo six >"$W/plugins/beta/six"
echo six >>"$W/README.md"
pr 6
PR6=$HEAD_SHA
pull 6 open null "$PR6" main

echo seven >"$W/plugins/alpha/seven"
pr 7
PR7=$HEAD_SHA
pull 7 open null "$PR7" main

echo eight >>"$W/README.md"
pr 8
pull 8 open null "$HEAD_SHA" main

git -C "$W" rm -rq plugins/beta
echo nine >"$W/plugins/alpha/nested/nine"
pr 9
pull 9 open null "$HEAD_SHA" main

# A pull request whose head was never pushed: its fetch fails.
pull 99 open null 0000000000000000000000000000000000000000 main

# The checkout, with a branch, an annotated tag, a branch named with
# digits and a branch named like an item; its origin resolves to
# owner/repo.
CO="$SANDBOX/checkout"
git clone -q "$REMOTE" "$CO"
git -C "$CO" remote set-url origin git@github.com:owner/repo.git
git -C "$CO" checkout -q -b feature
echo feature >"$CO/plugins/alpha/feature"
git -C "$CO" add -A
git -C "$CO" commit -qm feature
FEATURE=$(git -C "$CO" rev-parse HEAD)
git -C "$CO" tag -a -m tag v-alpha
git -C "$CO" checkout -q -b 123 main
echo digits >"$CO/plugins/beta/digits"
git -C "$CO" add -A
git -C "$CO" commit -qm digits
DIGITS=$(git -C "$CO" rev-parse HEAD)
git -C "$CO" checkout -q -b 'fix#12' main
echo item >"$CO/plugins/alpha/item"
git -C "$CO" add -A
git -C "$CO" commit -qm item
ITEM=$(git -C "$CO" rev-parse HEAD)
git -C "$CO" checkout -q main

# checkout_state -- every ref and every object file in the checkout.
checkout_state() {
  git -C "$CO" for-each-ref
  (cd "$CO/.git/objects" && find . -type f | sort)
}
CO_BEFORE=$(checkout_state)

# A directory in no repository, and a repository with no origin.
PLAIN="$SANDBOX/plain"
mkdir -p "$PLAIN"
NOORIGIN="$SANDBOX/noorigin"
git clone -q "$REMOTE" "$NOORIGIN"
git -C "$NOORIGIN" remote remove origin

check "$([ -x "$CPO" ] && echo yes)" "yes" "bin/cr-plugin-override is executable"

# --- arguments --------------------------------------------------------------
USAGE="cr-plugin-override: usage: cr-plugin-override [--as <name>] add [--replace] <source>… | clear [<plugin>…] | list | prune"
for args in "" "bogus" "add" "add --replace" "list x" "prune x" "add --bogus 5" "add 5 --replace" "--as"; do
  read -ra words <<<"$args"
  run "$CO" ${words[@]+"${words[@]}"}
  check "$RC:$OUT:$ERR" "2::$USAGE" "arguments '$args': exit 2 with the usage"
done
for bad in default backup a.b ""; do
  run "$CO" --as "$bad" list
  check "$RC:$ERR" "2:cr-plugin-override: --as: '$bad' is not a valid account name" "--as '$bad': exit 2"
done
run "$CO" --as=work list
check "$RC:$ERR" "2:cr-plugin-override: spell the account as '--as <name>', not '--as=work'" "--as=<name>: exit 2"
check "$(ls -A "$XDG_STATE_HOME" 2>/dev/null)" "" "usage errors: nothing written"

# --- prerequisites ----------------------------------------------------------
# PATHs holding every tool the script checks for but one. Each is checked
# before the arguments, for every subcommand, whether or not it uses it.
for tool in git gh jq security github-ref; do
  d="$SANDBOX/no-$tool"
  mkdir -p "$d"
  for t in gh security; do ln -s "$SANDBOX/bin/$t" "$d/$t"; done
  for t in git jq; do ln -s "$(command -v "$t")" "$d/$t"; done
  ln -s "$GITHUB_TOOLS_BIN/github-ref" "$d/github-ref"
  mv "$d/$tool" "$SANDBOX/aside-$tool"
  for args in list "clear" prune "add 5" bogus; do
    read -ra words <<<"$args"
    ERR=$(cd "$CO" && PATH="$d" /bin/bash "$CPO" "${words[@]}" 2>&1 >/dev/null)
    check "$?:$ERR" "1:cr-plugin-override: $tool is not on PATH" "$tool not on PATH, '$args': exit 1 naming it"
  done
  mv "$SANDBOX/aside-$tool" "$d/$tool"
done
ERR=$(cd "$CO" && PATH="$SANDBOX/no-jq" /bin/bash "$CPO" list 2>&1 >/dev/null)
check "$?:$ERR" "0:" "every tool on a restricted PATH: list runs"
rm "$SANDBOX/no-jq/git"
for args in list bogus; do
  read -ra words <<<"$args"
  ERR=$(cd "$CO" && env -u HOME PATH="$SANDBOX/no-jq" /bin/bash "$CPO" "${words[@]}" 2>&1 >/dev/null)
  check "$?:$ERR" "1:$(printf 'cr-plugin-override: HOME is not set\ncr-plugin-override: git is not on PATH')" \
    "HOME unset and git missing, '$args': exit 1 naming both"
done
check "$(ls -A "$XDG_STATE_HOME" 2>/dev/null)" "" "missing prerequisites: nothing written"

# --- the account ------------------------------------------------------------
mkdir -p "$STATE/plugin-overrides/work/p/.claude-plugin" "$STATE/plugin-overrides/other/q/.claude-plugin" "$SET/d"
printf 'source: "s"\nkind: "branch"\nrepository: "github.com/o/r"\ncommit: "c"\nref: "refs/heads/s"\n' \
  >"$STATE/plugin-overrides/work/p/.cr-plugin-override.yml"
printf 'source: "q"\nkind: "tag"\nrepository: "github.com/o/r"\ncommit: "c"\nref: "refs/tags/q"\n' \
  >"$STATE/plugin-overrides/other/q/.cr-plugin-override.yml"
printf 'source: "d"\nkind: "commit"\nrepository: "github.com/o/r"\ncommit: "c"\nref: "c"\n' \
  >"$SET/d/.cr-plugin-override.yml"
run "$CO" list
check "$RC:$OUT" "0:$(printf 'd\td\tcommit\tgithub.com/o/r\tc')" "CLAUDE_CONFIG_DIR unset: the default set"
CLAUDE_CONFIG_DIR='' run "$CO" list
check "$RC:$OUT" "0:$(printf 'd\td\tcommit\tgithub.com/o/r\tc')" "CLAUDE_CONFIG_DIR empty: the default set"
CLAUDE_CONFIG_DIR="$HOME/.claude.work" run "$CO" list
check "$RC:$OUT" "0:$(printf 'p\ts\tbranch\tgithub.com/o/r\tc')" "CLAUDE_CONFIG_DIR \$HOME/.claude.work: work's set"
CLAUDE_CONFIG_DIR="$HOME/.claude.work" run "$CO" --as other list
check "$RC:$OUT:$ERR" "1::cr-plugin-override: --as: no gh keychain for other at $HOME/.claude.other/gh/other.keychain-db; log in with: cr-account-links gh-login other" \
  "--as an account with no gh keychain: refused naming the keychain, even for list"
mkdir -p "$HOME/.claude.other/gh"
: >"$HOME/.claude.other/gh/other.keychain-db"
CLAUDE_CONFIG_DIR="$HOME/.claude.work" run "$CO" --as other list
check "$RC:$OUT" "0:$(printf 'q\tq\ttag\tgithub.com/o/r\tc')" "--as other: other's set, whatever CLAUDE_CONFIG_DIR holds"
for bad in "$HOME/.claude" "$HOME/.claude.default" "$HOME/.claude.a.b" "$SANDBOX/elsewhere"; do
  CLAUDE_CONFIG_DIR="$bad" run "$CO" list
  check "$RC:$ERR" "1:cr-plugin-override: CLAUDE_CONFIG_DIR is '$bad', which is not an account directory \$HOME/.claude.<name>; give --as <name>" \
    "CLAUDE_CONFIG_DIR $bad: refused naming the value"
done
rm -rf "$STATE"

# --- add: the source forms --------------------------------------------------
# added <plugin> <source> <kind> <commit> <ref> -- the marker add writes.
added() {
  printf 'source: "%s"\nkind: "%s"\nrepository: "github.com/owner/repo"\ncommit: "%s"\nref: "%s"' "$2" "$3" "$4" "$5"
}

for form in 5 '#5' 'repo#5' 'owner/repo#5' 'github.com/owner/repo#5' https://github.com/owner/repo/pull/5 \
  https://github.com/owner/repo/pull/5/; do
  run "$CO" add "$form"
  check "$RC:$OUT" "0:overriding alpha from $form (pr in github.com/owner/repo) at $PR5" "add '$form': pull request 5"
  check "$(marker alpha)" "$(added alpha "$form" pr "$PR5" refs/pull/5/head)" "add '$form': the marker"
done
check "$(overrides)" "alpha" "the same pull request in every form: replaced each time, without --replace"
check "$(cat "$SET/alpha/bin/a")" "$(printf '#!/bin/sh\necho alpha\nfive')" "add: the plugin's files at the pull request's head"
check "$([ -x "$SET/alpha/bin/a" ] && echo yes)" "yes" "add: an executable file stays executable"
check "$(cat "$SET/alpha/.claude-plugin/plugin.json")" '{"name": "alpha"}' "add: the plugin root holds its manifest"
check "$([ -d "$CACHE" ] && git -C "$CACHE" rev-parse --is-bare-repository)" "true" \
  "add: the cache is a bare repository at plugin-overrides-cache/<account>/<host>/<owner>/<repo>.git"
check "$(checkout_state)" "$CO_BEFORE" "add of a pull request in the checkout's own repository: the checkout gains no ref or object"

# An issue resolves to the one open pull request closing it.
closing 20 3:CLOSED 5:OPEN
closing 21 5:OPEN
run "$CO" add https://github.com/owner/repo/issues/20
check "$RC:$OUT" "0:overriding alpha from https://github.com/owner/repo/issues/20 (pr in github.com/owner/repo) at $PR5" \
  "add, an issue URL: the open pull request closing it"
check "$(marker alpha)" "$(added alpha https://github.com/owner/repo/issues/20 pr "$PR5" refs/pull/5/head)" \
  "add, an issue URL: the marker keeps the source as given and the pull request's ref"
run "$CO" add '#20' 21
check "$RC:$OUT" "0:overriding alpha from #20 (pr in github.com/owner/repo) at $PR5" \
  "add, two issues one pull request closes: it counts once, no conflict"

closing 22 3:CLOSED
run "$CO" add 22
check "$RC:$ERR" "1:cr-plugin-override: issue \`22\` has no open pull request closing it; closing pull requests found: https://github.com/owner/repo/pull/3 (CLOSED)" \
  "add, an issue with no open closing pull request: refused, listing those found"
closing 23 5:OPEN 7:OPEN
run "$CO" add 23
check "$RC:$ERR" "1:cr-plugin-override: issue \`23\` has 2 open pull requests closing it; closing pull requests found: https://github.com/owner/repo/pull/5 (OPEN), https://github.com/owner/repo/pull/7 (OPEN)" \
  "add, an issue with two open closing pull requests: refused, listing them"
closing 24
run "$CO" add 24
check "$RC:$ERR" "1:cr-plugin-override: issue \`24\` has no open pull request closing it; closing pull requests found: none" \
  "add, an issue no pull request closes: refused"

# Branches, tags and commits in the checkout.
run "$CO" add --replace feature
check "$RC:$OUT" "0:overriding alpha from feature (branch in github.com/owner/repo) at $FEATURE" "add, a branch"
check "$(marker alpha)" "$(added alpha feature branch "$FEATURE" refs/heads/feature)" "add, a branch: the marker"
check "$(cat "$SET/alpha/feature")" "feature" "add, a branch: the branch's files"
run "$CO" add feature
check "$RC" "0" "add, the same branch again: replaced without --replace"
run "$CO" add --replace v-alpha
check "$RC:$(marker alpha)" "0:$(added alpha v-alpha tag "$FEATURE" refs/tags/v-alpha)" "add, an annotated tag: its commit"
run "$CO" add --replace "${FEATURE:0:10}"
check "$RC:$(marker alpha)" "0:$(added alpha "${FEATURE:0:10}" commit "$FEATURE" "$FEATURE")" "add, a short commit: the full commit"
run "$CO/plugins" add refs/heads/123
check "$RC:$(marker beta)" "0:$(added beta refs/heads/123 branch "$DIGITS" refs/heads/123)" \
  "add, refs/heads/<digits>: the branch, from a subdirectory of the checkout"
run "$CO" add 123
check "$RC:$ERR" "1:cr-plugin-override: cannot look up #123 in github.com/owner/repo for \`123\`: gh: Not Found (HTTP 404)" \
  "add, a branch named with digits given bare: read as an item"
check "$(printf '%s\n' "$GH" | grep -c 'repos/owner/repo/issues/123')|$SLEEPS" "3|10 10 " \
  "add, a failing gh call: tried three times, ten seconds apart, the last error reported"
run "$CO" add --replace 'refs/heads/fix#12'
check "$RC:$(marker alpha)" "0:$(added alpha 'refs/heads/fix#12' branch "$ITEM" 'refs/heads/fix#12')" \
  "add, refs/heads/<a name that reads as an item>: the branch"
check "$(checkout_state)" "$CO_BEFORE" "add of branches, tags and commits: the checkout gains no ref or object"
check "$(git -C "$CACHE" cat-file -t "$FEATURE")" "commit" "add of a branch: its commit is in the cache"

# Refusals of the source. Outside a checkout, and where github-ref cannot
# read the origin, git's own error shows above the refusal.
NO_REPO_ERR="fatal: not a git repository (or any of the parent directories): .git"
for dir in "$CO" "$PLAIN"; do
  above=
  [ "$dir" != "$PLAIN" ] || above="$NO_REPO_ERR
"
  run "$dir" add no-such-thing
  check "$RC:$ERR" "1:${above}cr-plugin-override: \`no-such-thing\` is not a PR reference, branch, tag or commit in this checkout" \
    "add, neither an item nor a branch, tag or commit (${dir##*/}): refused"
done
run "$CO" add 'bad--owner/repo#5'
check "$RC:$ERR" "2:cr-plugin-override: \`bad--owner/repo#5\` is not a valid reference: its owner 'bad--owner' is not a valid owner name" \
  "add, a part github-ref refuses: refused naming the source"
run "$CO" add 'https://github.com/bad--owner/repo/issues/5'
check "$RC:$ERR" "2:cr-plugin-override: \`https://github.com/bad--owner/repo/issues/5\` is not a valid reference: its owner 'bad--owner' is not a valid owner name" \
  "add, an issue URL with a part github-ref refuses: refused naming the source"
run "$PLAIN" add '#5'
check "$RC:$ERR" "1:$NO_REPO_ERR
cr-plugin-override: \`#5\` leaves its repository out, and this checkout's origin does not resolve to one" \
  "add, a short reference outside a checkout: refused naming the source"
run "$NOORIGIN" add main
check "$RC:$ERR" "1:error: No such remote 'origin'
cr-plugin-override: \`main\` is a branch in this checkout, but its origin does not resolve to a GitHub repository" \
  "add, a branch in a checkout whose origin does not resolve: refused"
run "$CO" add 99
check "$RC" "1" "add, a pull request whose head cannot be fetched: exit 1"
check_contains "$ERR" "cr-plugin-override: cannot fetch pull request \`99\`: fatal: " \
  "add, a pull request whose head cannot be fetched: git's error quoted"
check "$SLEEPS" "10 10 " "add, a failing fetch: tried three times, ten seconds apart"
for remote in origin/main refs/remotes/origin/main; do
  run "$CO" add --replace "$remote"
  check "$RC:$ERR" "1:cr-plugin-override: \`$remote\` names a remote-tracking branch; give a branch, a tag or a commit in this checkout" \
    "add, a remote-tracking branch '$remote': refused"
done
rm -rf "$SET"
echo 2 >"$SANDBOX/gh.flaky"
run "$CO" add github.com/owner/repo#5
check "$RC:$OUT:$SLEEPS" "0:overriding alpha from github.com/owner/repo#5 (pr in github.com/owner/repo) at $PR5:10 10 " \
  "add, gh api failing twice then answering: retried, and added"
rm -f "$SANDBOX/gh.flaky"
run "$CO" add 8
check "$RC:$ERR" "1:cr-plugin-override: \`8\` touches no plugin" "add, a source touching no plugin: refused"

# The plugins a source touches.
rm -rf "$SET"
run "$CO" add 9
check "$RC:$(overrides)" "0:alpha-nested" \
  "add, a deleted plugin and a file under a nested manifest: the nearest manifest names the plugin, the deleted one is skipped"
run "$CO" add 6
check "$RC:$(overrides)" "0:alpha-nested
beta" "add, a plugin file and a file under no manifest: the plugin only"

# --- add: conflicts ---------------------------------------------------------
rm -rf "$SET"
run "$CO" add 5 7
check "$RC:$ERR" "3:cr-plugin-override: alpha is touched by both \`5\` and \`7\`
cr-plugin-override: nothing was written" "add, two sources touching one plugin: exit 3 naming the plugin and both"
check "$(overrides)" "" "add, exit 3: nothing written"
run "$CO" add 5 6
check "$RC:$(overrides)" "0:alpha
beta" "add, two sources touching different plugins: both written"
before=$(marker alpha)
run "$CO" add 7 '#6'
check "$RC:$ERR" "4:cr-plugin-override: alpha is overridden from \`5\`, and \`7\` also touches it
cr-plugin-override: give --replace to replace them; nothing was written" \
  "add, a plugin overridden from another source: exit 4 naming the plugin and both sources"
check "$(marker alpha):$(marker beta)" "$before:$(added beta 6 pr "$PR6" refs/pull/6/head)" "add, exit 4: nothing written"
run "$CO" add --replace 7
check "$RC:$(marker alpha)" "0:$(added alpha 7 pr "$PR7" refs/pull/7/head)" "add --replace: the other source replaces it"
check "$([ -e "$SET/alpha/seven" ] && echo yes):$(cat "$SET/alpha/bin/a")" "yes:$(printf '#!/bin/sh\necho alpha')" \
  "add --replace: the plugin's files are the new source's alone"
check "$(cd "$SET" && find . -maxdepth 1 -name '.?*')" "" "add: no staging or trash folder is left in the set"

# A session reading the set while add writes finds no partial plugin: the
# set's listing taken from inside tar, while it extracts, holds the staging
# folder and the plugins already there, never the plugin being written.
mkdir -p "$SANDBOX/spy"
cat >"$SANDBOX/spy/tar" <<EOF
#!/bin/sh
(cd "$SET" && ls -A) >>"$SANDBOX/during"
exec /usr/bin/tar "\$@"
EOF
chmod +x "$SANDBOX/spy/tar"
rm -rf "$SET"
rm -f "$SANDBOX/during"
OUT=$(cd "$CO" && PATH="$SANDBOX/spy:$SANDBOX/bin:$GITHUB_TOOLS_BIN:$PATH" /bin/bash "$CPO" add 5 2>&1)
check "$?:$(grep -c '^\.cr-staging\.' "$SANDBOX/during"):$(grep -vc '^\.cr-staging\.' "$SANDBOX/during")" "0:1:0" \
  "add: while a plugin is written, the set shows only the staging folder"

# --- add: a symlinked set and the account's token ---------------------------
rm -rf "$STATE"
mkdir -p "$STATE/plugin-overrides/work"
ln -s work "$STATE/plugin-overrides/linked"
CLAUDE_CONFIG_DIR="$HOME/.claude.linked" run "$CO" add 5
check "$RC:$([ -L "$STATE/plugin-overrides/linked" ] && echo link):$(cd "$STATE/plugin-overrides/work" && ls -A)" \
  "0:link:alpha" "add through a symlinked set: written into its target, the link kept"
check "$([ -d "$STATE/plugin-overrides-cache/linked/github.com/owner/repo.git" ] && echo yes)" "yes" \
  "add under another account: that account's cache"

mkdir -p "$HOME/.claude.work/gh"
: >"$HOME/.claude.work/gh/work.keychain-db"
echo work-token >"$SANDBOX/security.token"
GH_TOKEN=inherited run "$CO" --as work add 6
check "$RC:$(sort -u <<<"$GHT")" "0:work-token" "add --as an account with a keychain: gh runs with the account's token"
check "$(cat "$SANDBOX/security.calls")" \
  "find-generic-password -s cr-gh:github.com -a work -w $HOME/.claude.work/gh/work.keychain-db" \
  "add --as: the token is read from the account's keychain"
GH_TOKEN=inherited CLAUDE_CONFIG_DIR="$HOME/.claude.work" run "$CO" add 6
check "$RC:$(sort -u <<<"$GHT"):$([ -e "$SANDBOX/security.calls" ] && echo read)" "0:inherited:" \
  "add without --as: the inherited GH_TOKEN, no keychain read"
echo 44 >"$SANDBOX/security.rc"
echo "security: SecKeychainSearchCopyNext: The specified item could not be found in the keychain." >"$SANDBOX/security.err"
run "$CO" --as work add 6
check "$RC:$ERR:$GH" "1:$(cat "$SANDBOX/security.err")
cr-plugin-override: --as: no gh token for work in $HOME/.claude.work/gh/work.keychain-db; log in with: cr-account-links gh-login work:" \
  "add --as, the keychain read fails: exit 1 with security's error above the refusal, no gh call"
rm "$SANDBOX/security.rc" "$SANDBOX/security.err"

# --- clear and list ---------------------------------------------------------
rm -rf "$STATE"
mkdir -p "$HOME/.claude/plugins/data/alpha-inline"
echo kept >"$HOME/.claude/plugins/data/alpha-inline/state"
run "$CO" add 5 6
run "$CO" list
check "$RC:$OUT" "0:$(printf 'alpha\t5\tpr\tgithub.com/owner/repo\t%s\nbeta\t6\tpr\tgithub.com/owner/repo\t%s' "$PR5" "$PR6")" \
  "list: one line per override: plugin, source, kind, repository and commit"
run "$CO" clear nothere
check "$RC:$ERR:$(overrides)" "1:cr-plugin-override: no override named 'nothere' in $SET:alpha
beta" "clear, an unknown name: refused, nothing removed"
run "$CO" clear beta
check "$RC:$OUT:$(overrides)" "0:cleared beta:alpha" "clear <name>: only that override"
run "$CO" add 6
run "$CO" clear
check "$RC:$OUT:$(overrides)" "0:cleared alpha
cleared beta:" "clear: every override"
run "$CO" list
check "$RC:$OUT" "0:" "list, an empty set: nothing"
check "$(cat "$HOME/.claude/plugins/data/alpha-inline/state")" "kept" "clear: the plugin's data folder is left alone"
rm -rf "$STATE"
run "$CO" list
check "$RC:$OUT:$GH:$([ -e "$STATE" ] && echo made)" "0:::" "list, no set: nothing, no gh call, nothing created"
run "$CO" prune
check "$RC:$OUT:$ERR:$GH:$([ -e "$STATE" ] && echo made)" "0::::" "prune, no set: nothing, no gh call, nothing created"

# --- prune ------------------------------------------------------------------
# prune_setup -- alpha from pull request 5, beta from the branch 123 and
# alpha-nested from pull request 9, all open and current.
prune_setup() {
  rm -rf "$SET"
  pull 5 open null "$PR5" main
  run "$CO" add 5 refs/heads/123 9
}
prune_setup
run "$CO" prune
check "$RC:$OUT:$ERR:$(overrides)" "0:::alpha
alpha-nested
beta" "prune, everything open and current: everything kept, nothing said"

pull 5 closed '"2026-01-01T00:00:00Z"' "$PR5" main
run "$CO" prune
check "$RC:$OUT:$(overrides)" "0:cleared alpha: pull request 5 is merged:alpha-nested
beta" "prune, a merged pull request: cleared, and said so"

prune_setup
pull 5 closed null "$PR5" main
run "$CO" prune
check "$RC:$OUT:$(overrides)" "0:cleared alpha: pull request 5 is closed without merging:alpha-nested
beta" "prune, a pull request closed without merging: cleared, and said so"

prune_setup
pull 5 open null 1111111111111111111111111111111111111111 main
run "$CO" prune
check "$RC:$OUT:$ERR:$(overrides)" "0::cr-plugin-override: warning: alpha is stale: the head of pull request 5 moved past $PR5; run add 5 again to pick it up:alpha
alpha-nested
beta" "prune, a pull request whose head moved: kept, with a warning"

prune_setup
pull 5 closed '"2026-01-01T00:00:00Z"' "$PR5" release
run "$CO" prune
check "$RC:$OUT:$ERR:$(overrides)" "0::cr-plugin-override: warning: alpha: pull request 5 is merged into release, not the default branch main; keeping it:alpha
alpha-nested
beta" "prune, a pull request merged into another branch: kept, with a warning"

# gh or the remote unreachable: nothing changed, exit 1, naming what it
# could not reach.
prune_setup
pull 5 closed null "$PR5" main
: >"$SANDBOX/gh.down"
run "$CO" prune
check "$RC:$OUT:$(overrides)" "1::alpha
alpha-nested
beta" "prune, gh unreachable: exit 1, nothing changed"
check_contains "$ERR" "cr-plugin-override: cannot look up pull request 5 in github.com/owner/repo for alpha: error connecting to api.github.com" \
  "prune, gh unreachable: stderr names what it could not reach"
check_contains "$ERR" "cr-plugin-override: prune changed nothing" "prune, gh unreachable: stderr says nothing changed"
check "$(printf '%s\n' "$ERR" | grep -c warning)" "0" "prune, gh unreachable: no warning"
check "$(printf '%s\n' "$GH" | grep -c 'repos/owner/repo/pulls/5$')|$SLEEPS" "3|10 10 10 10 " \
  "prune, gh unreachable: each pull request looked up three times, ten seconds apart"
rm "$SANDBOX/gh.down"
prune_setup
pull 5 closed null "$PR5" main
mv "$REMOTE" "$REMOTE.aside"
run "$CO" prune
check "$RC:$OUT:$(overrides)" "1::alpha
alpha-nested
beta" "prune, the remote unreachable: exit 1, nothing changed, the closed pull request included"
check_contains "$ERR" "cr-plugin-override: cannot fetch the default branch of github.com/owner/repo for beta: " \
  "prune, the remote unreachable: stderr names it"
check_contains "$ERR" "cr-plugin-override: prune changed nothing" "prune, the remote unreachable: stderr says nothing changed"
check "$SLEEPS" "10 10 " "prune, the remote unreachable: the fetch tried three times, ten seconds apart"
mv "$REMOTE.aside" "$REMOTE"

# gh answering with no pull request state: nothing changed, exit 1.
prune_setup
api repos/owner/repo/pulls/5 '{}'
run "$CO" prune
check "$RC:$OUT:$(overrides)" "1::alpha
alpha-nested
beta" "prune, gh's answer unreadable: exit 1, nothing changed"
check_contains "$ERR" "cr-plugin-override: cannot read the state, head and base of pull request 5 in github.com/owner/repo for alpha from gh's answer" \
  "prune, gh's answer unreadable: stderr names it"

# A set shared by symlink with an account whose cache lacks the branch's
# commit: prune fetches the commit, and refuses when the remote lacks it.
prune_setup
ln -s default "$STATE/plugin-overrides/shared"
SHARED_CACHE="$STATE/plugin-overrides-cache/shared/github.com/owner/repo.git"
CLAUDE_CONFIG_DIR="$HOME/.claude.shared" run "$CO" prune
check "$RC:$OUT:$(overrides)" "1::alpha
alpha-nested
beta" "prune, a shared set, the commit neither in this account's cache nor on the remote: exit 1, nothing changed"
check_contains "$ERR" "cr-plugin-override: cannot fetch $DIGITS, beta's commit, from github.com/owner/repo: " \
  "prune, a shared set, the commit nowhere to fetch: stderr names it"
check "$SLEEPS" "10 10 " "prune, a shared set, the commit nowhere to fetch: the fetch tried three times, ten seconds apart"
git -C "$CO" push -q "$REMOTE" 123:digits
CLAUDE_CONFIG_DIR="$HOME/.claude.shared" run "$CO" prune
check "$RC:$OUT:$ERR:$(overrides)" "0:::alpha
alpha-nested
beta" "prune, a shared set, an unmerged commit this account's cache lacks: fetched, everything kept"
check "$(git -C "$SHARED_CACHE" cat-file -t "$DIGITS")" "commit" "prune, a shared set: the commit is in this account's cache"
rm "$STATE/plugin-overrides/shared"
rm -rf "$CACHE"
run "$CO" prune
check "$RC:$OUT:$ERR:$(overrides)" "0:::alpha
alpha-nested
beta" "prune, the cache deleted: the unmerged commit is fetched, everything kept"

# The branch reaches the default branch. Last, since it moves main.
prune_setup
git -C "$CO" push -q "$REMOTE" 123:main
run "$CO" prune
check "$RC:$OUT:$(overrides)" "0:cleared beta: branch refs/heads/123 is on the default branch of github.com/owner/repo:alpha
alpha-nested" "prune, a branch on the default branch: cleared, and said so"
check "$(checkout_state)" "$CO_BEFORE" "prune: the checkout gains no ref or object"

echo
if [ "$FAILURES" -eq 0 ]; then
  echo "all passed"
else
  echo "$FAILURES failed"
  exit 1
fi
