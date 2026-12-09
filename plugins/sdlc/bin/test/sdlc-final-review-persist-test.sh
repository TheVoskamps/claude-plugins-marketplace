#!/usr/bin/env bash
#
# sdlc-final-review-persist-test.sh -- drive
# plugins/sdlc/bin/sdlc-final-review-persist against a state root of its
# own: begin numbering passes from 1 and laying out the repository's
# directory; result storing two results for the same entry at two
# positions, from --from and from stdin, and refusing a reviewer begin
# did not name, a second result for one reviewer and a pass that does
# not exist; print-pass over an all-PASS pass, one with a FAIL reviewer
# and one with a MISSING reviewer, and with --head-sha on a head with a
# pass and on one without; print-head over one pass on a head, a re-run
# pass on it before and after its result, an entry named twice in a pass,
# and a head with no pass; print-detail printing a detail byte for byte
# and exiting 3 when it holds none; and the usage errors.
#
# Needs bash, the POSIX utilities and plugins/github-tools/bin/github-ref
# in the same checkout. Reaches no network.
#
# Usage: sdlc-final-review-persist-test.sh    (exit 0 when every case passes)

set -uo pipefail

TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PERSIST="$TEST_DIR/../sdlc-final-review-persist"
# github-ref, which the github-tools plugin puts on PATH beside this one.
PATH="$(cd "$TEST_DIR/../../../github-tools/bin" && pwd):$PATH"
SANDBOX="$(mktemp -d "${TMPDIR:-/tmp}/sdlc-final-review-persist-test.XXXXXX")"
trap 'rm -rf "$SANDBOX"' EXIT
export XDG_STATE_HOME="$SANDBOX/state"
PR='h.example/o/r#7'
TAB=$(printf '\t')
HEAD_A=aaaa1111
HEAD_B=bbbb2222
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

# run <args...>: run the script, setting OUT, ERR and RC.
run() {
  OUT=$("$PERSIST" "$@" 2>"$SANDBOX/err")
  RC=$?
  ERR=$(cat "$SANDBOX/err")
}

# run_in <stdin file> <args...>: run the script with stdin from a file.
run_in() {
  local input=$1
  shift
  OUT=$("$PERSIST" "$@" <"$input" 2>"$SANDBOX/err")
  RC=$?
  ERR=$(cat "$SANDBOX/err")
}

DIR="$XDG_STATE_HOME/sdlc/h.example/o/r/pr7/final-review"

# --- begin -----------------------------------------------------------------

run begin --pr "$PR" --head-sha "$HEAD_A" --reviewers code-review:high,security-review,code-review:high
check "$RC" 0 "begin: exits 0"
check "$OUT" 1 "begin: the first pass is pass 1"
check "$(cat "$DIR/pass1/pass")" "$(printf 'head %s\nreviewer 1:code-review:high\nreviewer 2:security-review\nreviewer 3:code-review:high' "$HEAD_A")" \
  "begin: the pass records the head and the reviewers in order"
check "$(cat "$XDG_STATE_HOME/sdlc/h.example/o/r/repo.yml")" "$(printf 'schema-version: 1\nhost: h.example\nowner: o\nrepo: r')" \
  "begin: the repository's directory carries repo.yml"

# --- result ----------------------------------------------------------------

printf 'no finding\n' >"$SANDBOX/pass-detail"
run result --pr "$PR" --pass 1 --reviewer 1:code-review:high --verdict PASS --from "$SANDBOX/pass-detail"
check "$RC" 0 "result: stores the first code-review:high reviewer"
printf 'src/a.sh:3 a bug\n' >"$SANDBOX/fail-detail"
run_in "$SANDBOX/fail-detail" result --pr "$PR" --pass 1 --reviewer 3:code-review:high --verdict FAIL
check "$RC" 0 "result: stores the same entry at its second position, from stdin"

run result --pr "$PR" --pass 1 --reviewer 1:code-review:high --verdict FAIL --from "$SANDBOX/fail-detail"
check "$RC" 3 "result: a second result for one reviewer exits 3"
check "$(cat "$DIR/pass1/reviewer1/verdict")" PASS "result: the second result stores nothing"

run result --pr "$PR" --pass 1 --reviewer 2:code-review:high --verdict PASS --from "$SANDBOX/pass-detail"
check "$RC" 3 "result: a reviewer whose entry is not the one at its position exits 3"
run result --pr "$PR" --pass 1 --reviewer 4:security-review --verdict PASS --from "$SANDBOX/pass-detail"
check "$RC" 3 "result: a position begin did not name exits 3"
check "$([ -e "$DIR/pass1/reviewer2" ] || [ -e "$DIR/pass1/reviewer4" ] && echo stored || echo none)" none \
  "result: a refused reviewer stores nothing"
run result --pr "$PR" --pass 9 --reviewer 1:code-review:high --verdict PASS --from "$SANDBOX/pass-detail"
check "$RC" 3 "result: a pass that does not exist exits 3"
check "$([ -e "$DIR/pass9" ] && echo stored || echo none)" none "result: a missing pass stores nothing"

# --- print-pass ------------------------------------------------------------

run print-pass --pr "$PR"
check "$RC" 0 "print-pass: exits 0"
check "$OUT" "$(printf 'pass 1\t%s\tFAIL\n1:code-review:high\tPASS\n2:security-review\tMISSING\n3:code-review:high\tFAIL' "$HEAD_A")" \
  "print-pass: a FAIL and a MISSING reviewer make the pass FAIL"

run begin --pr "$PR" --head-sha "$HEAD_B" --reviewers code-review:high,skill:lint
check "$OUT" 2 "begin: the next pass is pass 2"
run result --pr "$PR" --pass 2 --reviewer 1:code-review:high --verdict PASS --from "$SANDBOX/pass-detail"
run print-pass --pr "$PR"
check "$OUT" "$(printf 'pass 2\t%s\tFAIL\n1:code-review:high\tPASS\n2:skill:lint\tMISSING' "$HEAD_B")" \
  "print-pass: a MISSING reviewer alone makes the pass FAIL"
run result --pr "$PR" --pass 2 --reviewer 2:skill:lint --verdict PASS --from "$SANDBOX/pass-detail"
run print-pass --pr "$PR"
check "$OUT" "$(printf 'pass 2\t%s\tPASS\n1:code-review:high\tPASS\n2:skill:lint\tPASS' "$HEAD_B")" \
  "print-pass: a pass whose every reviewer has a PASS result is PASS"

run print-pass --pr "$PR" --head-sha "$HEAD_A"
check "$RC" 0 "print-pass --head-sha: exits 0 on a head with a pass"
check "${OUT%%"$TAB"*}" "pass 1" "print-pass --head-sha: prints the latest pass on that head"
run print-pass --pr "$PR" --head-sha cccc3333
check "$RC" 3 "print-pass --head-sha: exits 3 on a head with no pass"
check "$ERR" "sdlc-final-review-persist: no independent pass of h.example/o/r#7 is on head cccc3333" \
  "print-pass --head-sha: the line names the PR"
run print-pass --pr 'h.example/o/r#8'
check "$RC" 3 "print-pass: exits 3 on a PR with no pass"

# --- print-head ------------------------------------------------------------
# PR 9's passes: a full pass on HEAD_A, one on HEAD_B, then a pass on HEAD_A
# re-running its failed reviewer alone.

PR9='h.example/o/r#9'
run begin --pr "$PR9" --head-sha "$HEAD_A" --reviewers code-review:high,security-review,skill:lint
run result --pr "$PR9" --pass 1 --reviewer 1:code-review:high --verdict PASS --from "$SANDBOX/pass-detail"
run result --pr "$PR9" --pass 1 --reviewer 2:security-review --verdict FAIL --from "$SANDBOX/fail-detail"
run begin --pr "$PR9" --head-sha "$HEAD_B" --reviewers security-review
run result --pr "$PR9" --pass 2 --reviewer 1:security-review --verdict PASS --from "$SANDBOX/pass-detail"
run print-head --pr "$PR9" --head-sha "$HEAD_A"
check "$RC:$OUT" "0:$(printf 'pass 1\t%s\tFAIL\n1:code-review:high\tPASS\n2:security-review\tFAIL\n3:skill:lint\tMISSING' "$HEAD_A")" \
  "print-head: one pass on the head prints as print-pass does, a pass on another head left out"
run begin --pr "$PR9" --head-sha "$HEAD_A" --reviewers security-review
run print-head --pr "$PR9" --head-sha "$HEAD_A"
check "$OUT" "$(printf 'pass 3\t%s\tFAIL\n1:code-review:high\tPASS\n2:security-review\tFAIL\n3:skill:lint\tMISSING' "$HEAD_A")" \
  "print-head: a re-run with no result yet leaves the reviewer's earlier result standing"
run result --pr "$PR9" --pass 3 --reviewer 1:security-review --verdict PASS --from "$SANDBOX/pass-detail"
run print-head --pr "$PR9" --head-sha "$HEAD_A"
check "$OUT" "$(printf 'pass 3\t%s\tFAIL\n1:code-review:high\tPASS\n2:security-review\tPASS\n3:skill:lint\tMISSING' "$HEAD_A")" \
  "print-head: a reviewer re-run in a later pass on the head replaces its earlier result, keeping its position"
run begin --pr "$PR9" --head-sha "$HEAD_A" --reviewers skill:lint
run result --pr "$PR9" --pass 4 --reviewer 1:skill:lint --verdict PASS --from "$SANDBOX/pass-detail"
run print-head --pr "$PR9" --head-sha "$HEAD_A"
check "$OUT" "$(printf 'pass 4\t%s\tPASS\n1:code-review:high\tPASS\n2:security-review\tPASS\n3:skill:lint\tPASS' "$HEAD_A")" \
  "print-head: the head is PASS only when every reviewer's latest result is PASS"
run print-pass --pr "$PR9" --head-sha "$HEAD_A"
check "$OUT" "$(printf 'pass 4\t%s\tPASS\n1:skill:lint\tPASS' "$HEAD_A")" \
  "print-pass: still prints the latest pass alone"
run begin --pr "$PR9" --head-sha "$HEAD_B" --reviewers code-review:high,code-review:high
run result --pr "$PR9" --pass 5 --reviewer 2:code-review:high --verdict FAIL --from "$SANDBOX/fail-detail"
run begin --pr "$PR9" --head-sha "$HEAD_B" --reviewers code-review:high
run result --pr "$PR9" --pass 6 --reviewer 1:code-review:high --verdict PASS --from "$SANDBOX/pass-detail"
run print-head --pr "$PR9" --head-sha "$HEAD_B"
check "$OUT" "$(printf 'pass 6\t%s\tFAIL\n1:security-review\tPASS\n1:code-review:high\tPASS\n2:code-review:high\tFAIL' "$HEAD_B")" \
  "print-head: an entry's occurrence within its pass names the reviewer, and an entry new to the head keeps its own position"
run print-head --pr "$PR9" --head-sha cccc3333
check "$RC:$ERR" "3:sdlc-final-review-persist: no independent pass of h.example/o/r#9 is on head cccc3333" \
  "print-head: exits 3 on a head with no pass, naming the PR"
run print-head --pr "$PR9"
check "$RC" 2 "print-head: --head-sha is required"

# --- print-detail ----------------------------------------------------------

printf "line one\n\n  \`ticks\` and \$HOME\r\nno newline at the end" >"$SANDBOX/odd-detail"
run begin --pr "$PR" --head-sha "$HEAD_B" --reviewers security-review
run result --pr "$PR" --pass 3 --reviewer 1:security-review --verdict FAIL --from "$SANDBOX/odd-detail"
"$PERSIST" print-detail --pr "$PR" --pass 3 --reviewer 1:security-review >"$SANDBOX/printed"
check "$?" 0 "print-detail: exits 0"
check "$(cmp -s "$SANDBOX/odd-detail" "$SANDBOX/printed" && echo same || echo differs)" same \
  "print-detail: prints the detail byte for byte"
run print-detail --pr "$PR" --pass 1 --reviewer 2:security-review
check "$RC" 3 "print-detail: exits 3 for a reviewer with no result"
run print-detail --pr "$PR" --pass 1 --reviewer 5:security-review
check "$RC" 3 "print-detail: exits 3 for a reviewer the pass does not expect"
run print-detail --pr "$PR" --pass 9 --reviewer 1:security-review
check "$RC" 3 "print-detail: exits 3 for a pass that does not exist"

# --- usage errors ----------------------------------------------------------

run
check "$RC" 2 "usage: no mode exits 2"
run seal --pr "$PR"
check "$RC" 2 "usage: an unknown mode exits 2"
run begin --pr "$PR" --reviewers code-review:high
check "$RC" 2 "usage: begin without --head-sha exits 2"
run begin --pr "$PR" --head-sha "$HEAD_A" --reviewers 'code-review:high,,security-review'
check "$RC" 2 "usage: an empty entry exits 2"
run begin --pr "$PR" --head-sha "$HEAD_A" --reviewers 'skill:a b'
check "$RC" 2 "usage: an entry carrying whitespace exits 2"
run begin --pr "$PR" --head-sha not-a-sha --reviewers security-review
check "$RC" 2 "usage: a --head-sha that is not hexadecimal exits 2"
run result --pr "$PR" --pass 1 --reviewer 2:security-review --verdict OK
check "$RC" 2 "usage: a verdict other than PASS or FAIL exits 2"
run result --pr "$PR" --pass 0 --reviewer 2:security-review --verdict PASS
check "$RC" 2 "usage: a --pass of 0 exits 2"
run result --pr "$PR" --pass 1 --reviewer security-review --verdict PASS
check "$RC" 2 "usage: a --reviewer with no position exits 2"
run result --pr "$PR" --pass 1 --reviewer 2:security-review --verdict PASS --from "$SANDBOX/absent"
check "$RC" 2 "usage: a --from naming no file exits 2"
run print-pass --pr "$PR" --pass 1
check "$RC" 2 "usage: a flag the mode does not read exits 2"
run print-pass --pr 'not a ref'
check "$RC" 2 "usage: a PR reference github-ref refuses exits 2"
run begin --pr "$PR" --head-sha "$HEAD_A" --reviewers 'code-review:high,,x'
check "$(ls "$DIR")" "$(printf 'pass1\npass2\npass3')" "usage: a refused begin claims no pass"

echo
if [ "$FAILURES" -eq 0 ]; then
  echo "every case passed"
  exit 0
fi
echo "$FAILURES case(s) failed"
exit 1
