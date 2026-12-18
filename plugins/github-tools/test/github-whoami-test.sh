#!/usr/bin/env bash
#
# github-whoami-test.sh -- drive plugins/github-tools/bin/github-whoami under
# the bash 3.2 macOS ships, with a stub gh first on PATH: key precedence,
# case-insensitive matching, default-user, the git fallback, every exit
# status, each config validation, and yq absent or foreign.
#
# Needs git and mikefarah yq v4 or higher on PATH. Reaches no network.
#
# Usage: github-whoami-test.sh    (exit 0 when every case passes)

set -uo pipefail

TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BIN="$(cd "$TEST_DIR/../bin" && pwd)"
WHOAMI="$BIN/github-whoami"
SANDBOX="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/github-whoami-test.XXXXXX")" && pwd -P)"
trap 'rm -rf "$SANDBOX"' EXIT
FAILURES=0

# check <actual> <expected> <label> -- passes when the two are equal, and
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

# The global git config is $HOME/.gitconfig in the sandbox, and no system
# config is read, so user.name is only ever what a case sets.
export HOME="$SANDBOX/home"
export GIT_CONFIG_NOSYSTEM=1
export GIT_CEILING_DIRECTORIES="$SANDBOX"
export XDG_CONFIG_HOME="$SANDBOX/config"
unset GIT_CONFIG_GLOBAL GIT_CONFIG_COUNT GIT_AUTHOR_NAME GIT_COMMITTER_NAME
CONFIG="$XDG_CONFIG_HOME/github-tools/config.yml"
mkdir -p "$HOME" "$XDG_CONFIG_HOME/github-tools" "$SANDBOX/bin"

# The stub gh appends its arguments, one line per call, to
# $SANDBOX/gh.calls, and answers `repo view <url>` with the contents of
# $SANDBOX/gh.url, or when that file is absent with <url> without `.git`.
cat >"$SANDBOX/bin/gh" <<EOF
#!/bin/sh
printf '%s\n' "\$*" >>"$SANDBOX/gh.calls"
if [ -f "$SANDBOX/gh.url" ]; then cat "$SANDBOX/gh.url"; else echo "\${3%.git}"; fi
EOF
chmod +x "$SANDBOX/bin/gh"

REPO="$SANDBOX/repo"
git init -q "$REPO"
git -C "$REPO" remote add origin https://github.com/acme/widgets.git
NO_ORIGIN="$SANDBOX/no-origin"
git init -q "$NO_ORIGIN"

# whoami [--dir <dir>] [--path <PATH>] <arg>... -- run github-whoami from
# <dir>, $REPO by default; leaves OUT, ERR and RC.
whoami() {
  local dir=$REPO path="$SANDBOX/bin:$BIN:$PATH"
  while :; do
    case "${1-}" in
      --dir) dir=$2 ;;
      --path) path=$2 ;;
      *) break ;;
    esac
    shift 2
  done
  OUT=$(cd "$dir" && PATH="$path" /bin/bash "$WHOAMI" "$@" 2>"$SANDBOX/stderr")
  RC=$?
  ERR=$(cat "$SANDBOX/stderr")
}

# config <text> -- write the config.
config() {
  printf '%s\n' "$1" >"$CONFIG"
}

# names <expected> <arg>... -- exit 0 with exactly that name, nothing on
# stderr.
names() {
  local want=$1
  shift
  whoami "$@"
  check "$RC|$OUT|$ERR" "0|$want|" "names $want for ${*:-the checkout}"
}

# invalid <label> <key> <config> -- exit 4, nothing on stdout, and stderr
# naming the config's path and <key>.
invalid() {
  config "$3"
  whoami github.com/acme/widgets
  case "$ERR" in
    "github-whoami: $CONFIG: "*"$2"*) check "$RC|$OUT" "4|" "invalid: $1" ;;
    *) check "$RC|$OUT|$ERR" "4||github-whoami: $CONFIG: ...$2..." "invalid: $1" ;;
  esac
}

# --- precedence -------------------------------------------------------------
config 'schema-version: 1
default-user: dflt
users:
  github.com: host-user
  tenant.ghe.com: ghe-user
  github.com/acme: owner-user
  github.com/acme/widgets: repo-user'
names repo-user github.com/acme/widgets
names owner-user github.com/acme/gadgets
names host-user github.com/other/thing
names ghe-user tenant.ghe.com/mobilize/app
names dflt example.com/acme/widgets
names repo-user

# --- case -------------------------------------------------------------------
names repo-user GitHub.COM/ACME/Widgets
config 'schema-version: 1
users:
  GitHub.com/ACME: owner-user
  GITHUB.COM/Acme/WIDGETS: repo-user'
names repo-user github.com/acme/widgets
names owner-user github.com/acme/gadgets

# --- the git fallback -------------------------------------------------------
git config --file "$HOME/.gitconfig" user.name "Global Name"
config 'schema-version: 1
users:
  github.com/acme: owner-user'
names "Global Name" example.com/acme/widgets
config 'schema-version: 1'
names "Global Name" github.com/acme/widgets
config 'schema-version: 1
users:'
names "Global Name" github.com/acme/widgets
rm -f "$CONFIG"
names "Global Name" github.com/acme/widgets
git -C "$REPO" config user.name "Local Name"
names "Local Name" github.com/acme/widgets
names "Local Name"
git -C "$REPO" config --unset user.name
rm -f "$HOME/.gitconfig"
whoami --dir "$NO_ORIGIN" github.com/acme/widgets
check "$RC|$OUT|$ERR" \
  "3|no name resolved for github.com/acme/widgets: no config key matches, and git config user.name is unset|" \
  "no config and no user.name: exit 3 with one stdout line"
config 'schema-version: 1
users:
  github.com/other: other-user'
whoami --dir "$NO_ORIGIN" github.com/acme/widgets
check "$RC|$OUT|$ERR" \
  "3|no name resolved for github.com/acme/widgets: no config key matches, and git config user.name is unset|" \
  "no match and no user.name: exit 3 with one stdout line"
for broken in 'First
Second' 'Trailing
'; do
  git config --file "$HOME/.gitconfig" user.name "$broken"
  whoami --dir "$NO_ORIGIN" github.com/acme/widgets
  check "$RC|$OUT|$ERR" \
    "1||github-whoami: git config user.name holds a line break, so it is not one line" \
    "a user.name with a line break: exit 1 with nothing on stdout"
done
git config --file "$HOME/.gitconfig" user.name "Global Name"

# --- the target -------------------------------------------------------------
rm -f "$CONFIG"
whoami --dir "$NO_ORIGIN"
check "$RC|$OUT|$ERR" "3|no repository was given, and the checkout's repository did not resolve|error: No such remote 'origin'" \
  "no target and github-ref origin exits 3: exit 3 with one stdout line, below git's error"
echo https://github.com/-acme/widgets >"$SANDBOX/gh.url"
whoami
check "$RC|$OUT|$ERR" "1||github-whoami: github-ref origin failed (exit 2)" \
  "no target and github-ref origin exits 2: exit 1 naming github-ref origin"
rm -f "$SANDBOX/gh.url"
for target in widgets acme/widgets github.com/acme/widgets/x https://github.com/acme/widgets \
  github.com/-acme/widgets bad_host/acme/widgets github.com/acme/.. github.com//widgets ''; do
  rm -f "$SANDBOX/gh.calls"
  whoami "$target"
  check "$RC|$OUT|$(cat "$SANDBOX/gh.calls" 2>/dev/null)" "2||" "target '$target' exits 2 with no gh call"
done
whoami github.com/acme/widgets github.com/acme/gadgets
check "$RC|$OUT" "2|" "two targets are a usage error"
mkdir -p "$SANDBOX/noref"
whoami --path "$SANDBOX/noref" -x
check "$RC|$OUT" "2|" "a misshapen target with no github-ref on PATH exits 2"
whoami --path "$SANDBOX/noref" github.com/acme/widgets
check "$RC|$OUT|$ERR" "1||github-whoami: github-ref is not on PATH; enable the github-tools plugin" \
  "no github-ref on PATH: exit 1 naming github-ref"
for xdg in unset empty; do
  OUT=$(
    unset HOME
    [ "$xdg" = unset ] && unset XDG_CONFIG_HOME
    [ "$xdg" = empty ] && XDG_CONFIG_HOME=
    cd "$REPO" && PATH="$SANDBOX/bin:$BIN:$PATH" /bin/bash "$WHOAMI" github.com/acme/widgets 2>"$SANDBOX/stderr"
  )
  RC=$?
  ERR=$(cat "$SANDBOX/stderr")
  check "$RC|$OUT|$ERR" \
    "1||github-whoami: XDG_CONFIG_HOME is empty or unset and HOME is unset, so the config has no path" \
    "XDG_CONFIG_HOME $xdg and HOME unset: exit 1 naming both"
done

# --- validation -------------------------------------------------------------
invalid "no schema-version" schema-version 'users:
  github.com: a'
invalid "schema-version 0" schema-version 'schema-version: 0'
invalid "schema-version not an integer" schema-version 'schema-version: one'
invalid "schema-version a fraction" schema-version 'schema-version: 1.5'
invalid "schema-version far below 0" schema-version 'schema-version: -99999999999999999999999'
for schema in 2 9223372036854775807 9223372036854775808 99999999999999999999999; do
  config "schema-version: $schema
users:
  github.com: host-user"
  whoami github.com/acme/widgets
  check "$RC|$OUT|$ERR" "0|host-user|" "schema-version $schema is read"
done
invalid "malformed YAML" malformed 'schema-version: 1
users: [a'
invalid "two documents" malformed 'schema-version: 1
---
schema-version: 1'
invalid "a list at the top level" "not a map" '- schema-version: 1'
invalid "users a list" users 'schema-version: 1
users: [a]'
for key in github.com/acme/widgets/x bad_host github.com/-acme github.com/acme/.. github.com/ /acme \
  github.com//widgets; do
  invalid "users key $key" "users key $key" "schema-version: 1
users:
  $key: someone"
done
invalid "users key not a string" "users key 123" 'schema-version: 1
users:
  123: someone'
for value in '""' '~' '' 5 '[a]' -someone a/b '"someone\n"' some_one_x; do
  invalid "users value $value" users.github.com/acme "schema-version: 1
users:
  github.com/acme: $value"
done
for value in '""' '~' '' 5 '[a]' -someone a/b '"someone\n"'; do
  invalid "default-user $value" default-user "schema-version: 1
default-user: $value"
done

# --- yq ---------------------------------------------------------------------
mkdir -p "$SANDBOX/noyq"
for tool in bash git ssh tr; do
  ln -s "$(command -v "$tool")" "$SANDBOX/noyq/$tool"
done
ln -s "$SANDBOX/bin/gh" "$SANDBOX/noyq/gh"
ln -s "$BIN/github-ref" "$SANDBOX/noyq/github-ref"
config 'schema-version: 1
users:
  github.com: host-user'
whoami --path "$SANDBOX/noyq" github.com/acme/widgets
check "$RC|$OUT|$ERR" \
  "5||github-whoami: yq is not on PATH; mikefarah yq v4 or higher is needed to read $CONFIG" \
  "a config and no yq: exit 5 naming yq"
mkdir -p "$SANDBOX/oldyq"
printf '#!/bin/sh\necho "yq 3.4.3"\n' >"$SANDBOX/oldyq/yq"
chmod +x "$SANDBOX/oldyq/yq"
whoami --path "$SANDBOX/oldyq:$SANDBOX/noyq" github.com/acme/widgets
check "$RC|$OUT|$ERR" "5||github-whoami: the yq on PATH is not mikefarah yq v4 or higher: yq 3.4.3" \
  "a config and another yq: exit 5 naming yq"
rm -f "$CONFIG"
names "Global Name" --path "$SANDBOX/noyq" github.com/acme/widgets

# github-ref failing other than by a refusal: exit 1 below its stderr.
mkdir -p "$SANDBOX/nossh"
for tool in bash git tr; do
  ln -s "$(command -v "$tool")" "$SANDBOX/nossh/$tool"
done
ln -s "$SANDBOX/bin/gh" "$SANDBOX/nossh/gh"
ln -s "$BIN/github-ref" "$SANDBOX/nossh/github-ref"
whoami --path "$SANDBOX/nossh" github.com/acme/widgets
check "$RC|$OUT|$ERR" "1||github-ref: ssh is not on PATH
github-whoami: github-ref repo failed (exit 1)" "github-ref repo failing with exit 1: exit 1 below its stderr"

# github-ref failing other than by a refusal on a config key or a user name
# is no invalid config: exit 1 below its stderr. The stub github-ref fails
# when its last argument is the contents of $SANDBOX/failref.on, the
# repository it is handed for the key or the name, and runs the real one
# otherwise.
mkdir -p "$SANDBOX/failref"
cat >"$SANDBOX/failref/github-ref" <<EOF
#!/bin/bash
if [ "\${!#}" = "\$(cat "$SANDBOX/failref.on")" ]; then
  echo 'stub github-ref: broken' >&2
  exit 1
fi
exec "$BIN/github-ref" "\$@"
EOF
chmod +x "$SANDBOX/failref/github-ref"
for pair in 'github.com/x/x|users:
  github.com: host-user' 'x/host-user/x|users:
  github.com: host-user' 'x/dflt/x|default-user: dflt'; do
  fail_on=${pair%%|*}
  printf '%s\n' "$fail_on" >"$SANDBOX/failref.on"
  config "schema-version: 1
${pair#*|}"
  whoami --path "$SANDBOX/failref:$SANDBOX/bin:$PATH" github.com/acme/widgets
  check "$RC|$OUT|$ERR" "1||stub github-ref: broken
github-whoami: github-ref repo failed (exit 1)" "github-ref failing on $fail_on in the config: exit 1 below its stderr"
done
rm -f "$CONFIG"

# --- gh ---------------------------------------------------------------------
rm -f "$SANDBOX/gh.calls"
names "Global Name"
check "$(cat "$SANDBOX/gh.calls")" "repo view https://github.com/acme/widgets.git --json url --jq .url" \
  "gh is asked only to resolve the checkout's repository"

if [ "$FAILURES" -ne 0 ]; then
  echo "$FAILURES failure(s)"
  exit 1
fi
echo "all passed"
