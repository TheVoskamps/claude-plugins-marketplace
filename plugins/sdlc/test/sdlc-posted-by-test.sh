#!/usr/bin/env bash
#
# sdlc-posted-by-test.sh -- drive plugins/sdlc/bin/sdlc-posted-by
# against a stubbed github-whoami: a first signing, a re-signing that
# replaces the line, an empty file, a last line with no newline, a
# `Posted by ` line above the last left alone, a name holding a
# backslash, github-whoami failing on stdout and on stderr with the file
# left unchanged and no temporary file left beside it, github-whoami
# missing, a missing file, and the usage errors.
#
# Needs bash and the POSIX utilities. Reaches no network.
#
# Usage: sdlc-posted-by-test.sh    (exit 0 when every case passes)

set -uo pipefail

TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SIGN="$TEST_DIR/../bin/sdlc-posted-by"
SANDBOX="$(mktemp -d "${TMPDIR:-/tmp}/sdlc-posted-by-test.XXXXXX")"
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

# check_file <path> <expected-bytes> <label>: passes when the file holds
# exactly the expected bytes, and otherwise prints both, escaped, and
# counts a failure in FAILURES.
check_file() {
  printf '%s' "$2" >"$SANDBOX/expected"
  if cmp -s "$1" "$SANDBOX/expected"; then
    echo "PASS  $3"
  else
    echo "FAIL  $3"
    echo "      expected: $(od -c "$SANDBOX/expected" | sed -n '1,6p')"
    echo "      actual:   $(od -c "$1" | sed -n '1,6p')"
    FAILURES=$((FAILURES + 1))
  fi
}

# check_contains <haystack> <needle> <label>: passes when the needle
# occurs in the haystack.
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

# The stub github-whoami prints the name in $STUB/name and exits 0, or,
# when $STUB/rc exists, prints $STUB/out on stdout and $STUB/err on
# stderr and exits with the status $STUB/rc holds.
STUB="$SANDBOX/stub"
BIN="$SANDBOX/bin"
EMPTY_BIN="$SANDBOX/empty-bin"
mkdir -p "$STUB" "$BIN" "$EMPTY_BIN"
cat >"$BIN/github-whoami" <<STUB_SCRIPT
#!/usr/bin/env bash
if [ -e "$STUB/rc" ]; then
  cat "$STUB/out" 2>/dev/null
  cat "$STUB/err" >&2 2>/dev/null
  exit "\$(cat "$STUB/rc")"
fi
cat "$STUB/name"
STUB_SCRIPT
chmod +x "$BIN/github-whoami"
printf 'Ada Lovelace\n' >"$STUB/name"

# sign <arg>...: run the script with the stub first on PATH, leaving its
# status in RC and its stderr in ERR.
sign() {
  RC=0
  PATH="$BIN:$PATH" "$SIGN" "$@" 2>"$SANDBOX/err" || RC=$?
  ERR=$(cat "$SANDBOX/err")
}

F="$SANDBOX/body.md"

printf '## Summary\n\nA change.\n' >"$F"
sign issue-developer "$F"
check "$RC" 0 "first signing: exits 0"
check_file "$F" $'## Summary\n\nA change.\n\nPosted by issue-developer for Ada Lovelace\n' \
  "first signing: a blank line, then the line"

sign pr-finalizer "$F"
check "$RC" 0 "re-signing: exits 0"
check_file "$F" $'## Summary\n\nA change.\n\nPosted by pr-finalizer for Ada Lovelace\n' \
  "re-signing: the line is replaced, not stacked"

sign pr-finalizer "$F"
check_file "$F" $'## Summary\n\nA change.\n\nPosted by pr-finalizer for Ada Lovelace\n' \
  "re-signing as the same poster changes nothing"

printf 'Text.\nPosted by orchestrate for someone' >"$F"
sign orchestrate "$F"
check_file "$F" $'Text.\n\nPosted by orchestrate for Ada Lovelace\n' \
  "re-signing: a last signature line with no newline is replaced"

: >"$F"
sign orchestrate "$F"
check_file "$F" $'Posted by orchestrate for Ada Lovelace\n' "an empty file: the line alone"

printf 'Text with no newline' >"$F"
sign orchestrate "$F"
check_file "$F" $'Text with no newline\n\nPosted by orchestrate for Ada Lovelace\n' \
  "a last line with no newline is ended before the blank line"

printf 'Posted by a reviewer, earlier.\n\nText.\n' >"$F"
sign orchestrate "$F"
check_file "$F" $'Posted by a reviewer, earlier.\n\nText.\n\nPosted by orchestrate for Ada Lovelace\n' \
  "a Posted by line that is not the last line is left alone"

printf 'A\\tB\n' >"$STUB/name"
printf 'Text.\n' >"$F"
sign orchestrate "$F"
check_file "$F" $'Text.\n\nPosted by orchestrate for A\\tB\n' "a backslash in the name is kept literally"
printf 'Ada Lovelace\n' >"$STUB/name"

# A failing github-whoami leaves the file byte for byte as it was.
printf 'Text.\n\nPosted by issue-developer for Ada Lovelace\n' >"$F"
cp "$F" "$SANDBOX/before"
printf '3\n' >"$STUB/rc"
printf 'no name resolved for h/o/r\n' >"$STUB/out"
sign pr-finalizer "$F"
check "$RC" 1 "github-whoami exit 3: exits 1"
check_contains "$ERR" "no name resolved for h/o/r" "github-whoami exit 3: its stdout line is relayed"
check "$(cmp "$SANDBOX/before" "$F" && echo same)" "same" "github-whoami exit 3: the file is unchanged"

printf '4\n' >"$STUB/rc"
: >"$STUB/out"
printf 'github-whoami: config.yml: malformed\n' >"$STUB/err"
sign pr-finalizer "$F"
check "$RC" 1 "github-whoami exit 4: exits 1"
check_contains "$ERR" "config.yml: malformed" "github-whoami exit 4: its stderr is relayed"
check "$(cmp "$SANDBOX/before" "$F" && echo same)" "same" "github-whoami exit 4: the file is unchanged"
rm -f "$STUB/rc" "$STUB/out" "$STUB/err"

check "$(find "$SANDBOX" -name 'body.md.*' | wc -l | tr -d ' ')" 0 "no temporary file is left beside the body"

RC=0
PATH="$EMPTY_BIN:/usr/bin:/bin" "$SIGN" orchestrate "$F" 2>"$SANDBOX/err" || RC=$?
check "$RC" 1 "github-whoami missing: exits 1"
check_contains "$(cat "$SANDBOX/err")" "github-whoami is not on PATH" "github-whoami missing: stderr says so"
check "$(cmp "$SANDBOX/before" "$F" && echo same)" "same" "github-whoami missing: the file is unchanged"

sign orchestrate "$SANDBOX/absent.md"
check "$RC" 1 "missing file: exits 1"
check "$([ -e "$SANDBOX/absent.md" ] || echo absent)" "absent" "missing file: nothing is created"

# usage_case <arg>...: run the script on the arguments and check it
# exits 2.
usage_case() {
  sign "$@"
  check "$RC" 2 "usage error: exits 2 on \`${*//$SANDBOX\//}\`"
}
usage_case
usage_case orchestrate
usage_case orchestrate "$F" extra
usage_case '' "$F"
usage_case $'two\nlines' "$F"
check "$(cmp "$SANDBOX/before" "$F" && echo same)" "same" "usage errors: the file is unchanged"

echo
if [ "$FAILURES" -eq 0 ]; then
  echo "all cases passed"
  exit 0
fi
echo "$FAILURES case(s) failed"
exit 1
