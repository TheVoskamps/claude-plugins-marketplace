#!/usr/bin/env bash
#
# git-default-branch-test.sh -- drive plugins/git-tools/bin/git-default-branch,
# under the bash 3.2 macOS ships, with a stub github-repo-view first on PATH
# and a clone of a local bare origin: the GitHub setting winning over the
# symref, the symref fallback when github-repo-view fails, names nothing or
# is not on PATH, the failure when neither names a branch, the usage
# error, and a failing command the script does not handle.
#
# Needs git on PATH. Reaches no network.
#
# Usage: git-default-branch-test.sh    (exit 0 when every case passes)

set -uo pipefail

TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT="$TEST_DIR/../bin/git-default-branch"
SANDBOX="$(mktemp -d "${TMPDIR:-/tmp}/git-default-branch-test.XXXXXX")"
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

export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
ORIGIN="$SANDBOX/origin.git"
SEED="$SANDBOX/seed"
CLONE="$SANDBOX/clone"

git init -q --bare "$ORIGIN"
git init -q -b main "$SEED"
git -C "$SEED" commit -q --allow-empty -m base
git -C "$SEED" push -q "$ORIGIN" main
git -C "$ORIGIN" symbolic-ref HEAD refs/heads/main
git clone -q "$ORIGIN" "$CLONE"

# The stub github-repo-view prints $SANDBOX/view.out when it exists, logs
# its arguments to $SANDBOX/view.args, writes an error line to stderr on
# every call, so an empty stderr from the script shows that
# github-repo-view's own error was dropped, and exits with the status in
# $SANDBOX/view.rc, 0 when that file is absent.
mkdir -p "$SANDBOX/bin"
cat >"$SANDBOX/bin/github-repo-view" <<EOF
#!/bin/sh
echo "\$*" >"$SANDBOX/view.args"
[ ! -f "$SANDBOX/view.out" ] || cat "$SANDBOX/view.out"
echo "github-repo-view: stub error" >&2
exit "\$(cat "$SANDBOX/view.rc" 2>/dev/null || echo 0)"
EOF
chmod +x "$SANDBOX/bin/github-repo-view"

# A PATH holding git and no github-repo-view.
mkdir -p "$SANDBOX/noview"
ln -s "$(command -v git)" "$SANDBOX/noview/git"

# view_serves <output> <status> -- what the stub github-repo-view prints
# and exits with.
view_serves() {
  printf '%s' "$1" >"$SANDBOX/view.out"
  echo "$2" >"$SANDBOX/view.rc"
}

# run [<dir> [<arg>]] -- run the script from <dir>, $CLONE by default,
# passing <arg> when given, with $RUN_PATH as PATH, the stub
# github-repo-view first by default; leaves OUT, ERR, RC.
RUN_PATH="$SANDBOX/bin:$PATH"
run() {
  OUT=$(cd "${1:-$CLONE}" && PATH="$RUN_PATH" /bin/bash "$SCRIPT" ${2+"$2"} 2>"$SANDBOX/stderr")
  RC=$?
  ERR=$(cat "$SANDBOX/stderr")
}

check "$([ -x "$SCRIPT" ] && echo yes)" "yes" "git-default-branch is executable"

# --- github-repo-view names the branch --------------------------------------
view_serves "trunk
" 0
run
check "$RC:$OUT" "0:trunk" "github-repo-view: the GitHub setting wins over origin/HEAD"
check "$(cat "$SANDBOX/view.args")" "--json defaultBranchRef --jq .defaultBranchRef.name // empty" \
  "github-repo-view: asks for defaultBranchRef of the checkout's repository"
check "$ERR" "" "github-repo-view: nothing on stderr"

# --- the symref fallback ----------------------------------------------------
for status in 1 2 3; do
  view_serves "trunk
" "$status"
  run
  check "$RC:$OUT" "0:main" "github-repo-view exits $status: origin/HEAD names the branch"
  check "$ERR" "" "github-repo-view exits $status: its own error is dropped"
done

view_serves "" 0
run
check "$RC:$OUT" "0:main" "github-repo-view names nothing: origin/HEAD names the branch"

RUN_PATH="$SANDBOX/noview"
run
check "$RC:$OUT:$ERR" "0:main:" "no github-repo-view on PATH: origin/HEAD names the branch"
RUN_PATH="$SANDBOX/bin:$PATH"

# --- neither names a branch -------------------------------------------------
git -C "$CLONE" remote set-head origin -d
view_serves "" 1
run
check "$RC:$OUT" "1:" "neither: exit 1, nothing on stdout"
check_contains "$ERR" "neither \`github-repo-view\` nor refs/remotes/origin/HEAD names a default branch" \
  "neither: stderr names both sources"

run "$SANDBOX"
check "$RC:$OUT" "1:" "outside a repository, github-repo-view failing: exit 1"

view_serves "trunk
" 0
run "$SANDBOX"
check "$RC:$OUT" "0:trunk" "outside a repository: github-repo-view alone names the branch"

# --- usage ------------------------------------------------------------------
rm -f "$SANDBOX/view.args"
run "$CLONE" extra
check "$RC:$OUT" "2:" "usage: an argument exits 2 with nothing on stdout"
check_contains "$ERR" "\`extra\` is not an argument" "usage: stderr names the argument"
check "$([ -f "$SANDBOX/view.args" ] && echo ran)" "" "usage: github-repo-view did not run"

# --- a failing command the script does not handle ---------------------------
OUT=$(cd "$CLONE" && PATH="$RUN_PATH" /bin/bash "$SCRIPT" >&- 2>"$SANDBOX/stderr")
RC=$?
check "$RC" "1" "unhandled failure: a failing printf exits 1"
check_contains "$(cat "$SANDBOX/stderr")" "\`printf '%s\n' \"\$name\"\` failed" \
  "unhandled failure: stderr names the command"

echo
if [ "$FAILURES" -eq 0 ]; then
  echo "all passed"
else
  echo "$FAILURES failed"
  exit 1
fi
