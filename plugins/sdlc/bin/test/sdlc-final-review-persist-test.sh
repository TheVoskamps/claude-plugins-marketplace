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
# an entry repeated across passes that list it at different positions, and
# a head with no pass; begin --rerun refusing a label print-head does not
# print and re-running the reviewer print-head prints under its label, a
# repeated entry's second occurrence and a label moved off its pass's
# position included; print-detail printing a detail byte for byte, with
# --head-sha the detail of each line print-head prints, and exiting 3 when
# it holds none; route marking a result, exiting 4 on one already marked,
# leaving a re-run's result unmarked, and exiting 3 where print-detail
# does, with --pass for a re-run that stored no result over an earlier
# result already marked; and the usage errors.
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
# PR 9 opens with a three-reviewer pass on HEAD_A and a one-reviewer pass
# on HEAD_B, then gains passes on HEAD_A each naming one reviewer of the
# first pass, then passes on HEAD_B naming one entry twice and then once.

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

# --- begin --rerun ---------------------------------------------------------
# PR 10: a pass naming one entry twice, then a --rerun of its second
# occurrence.

PR10='h.example/o/r#10'
DIR10="$XDG_STATE_HOME/sdlc/h.example/o/r/pr10/final-review"
run begin --pr "$PR10" --head-sha "$HEAD_A" --rerun 1:security-review
check "$RC:$ERR" "3:sdlc-final-review-persist: no independent pass of h.example/o/r#10 on head $HEAD_A names 1:security-review" \
  "begin --rerun: exits 3 when no pass on the head names the reviewer"
check "$([ -e "$DIR10/pass1" ] && echo claimed || echo none)" none "begin --rerun: a refused rerun claims no pass"
run begin --pr "$PR10" --head-sha "$HEAD_A" --reviewers security-review,security-review
run result --pr "$PR10" --pass 1 --reviewer 1:security-review --verdict PASS --from "$SANDBOX/pass-detail"
run result --pr "$PR10" --pass 1 --reviewer 2:security-review --verdict FAIL --from "$SANDBOX/fail-detail"
run begin --pr "$PR10" --head-sha "$HEAD_B" --rerun 2:security-review
check "$RC" 3 "begin --rerun: a pass naming the reviewer on another head does not count"
run begin --pr "$PR10" --head-sha "$HEAD_A" --rerun 2:security-review
check "$RC:$OUT" 0:2 "begin --rerun: exits 0 and prints the pass number"
check "$(cat "$DIR10/pass2/pass")" "$(printf 'head %s\nrerun\nreviewer 2:security-review' "$HEAD_A")" \
  "begin --rerun: the pass records the reviewer at the position it re-runs"
run print-head --pr "$PR10" --head-sha "$HEAD_A"
check "$OUT" "$(printf 'pass 2\t%s\tFAIL\n1:security-review\tPASS\n2:security-review\tFAIL' "$HEAD_A")" \
  "print-head: a --rerun with no result yet leaves the occurrence it re-runs standing"
printf 'rerun clean\n' >"$SANDBOX/rerun-detail"
run result --pr "$PR10" --pass 2 --reviewer 2:security-review --verdict PASS --from "$SANDBOX/rerun-detail"
check "$RC" 0 "result: stores the --rerun reviewer at its position"
run print-head --pr "$PR10" --head-sha "$HEAD_A"
check "$OUT" "$(printf 'pass 2\t%s\tPASS\n1:security-review\tPASS\n2:security-review\tPASS' "$HEAD_A")" \
  "print-head: a --rerun of a repeated entry's second occurrence replaces that occurrence, not the first"

# PR 11: passes `x`, `a,x` and `x,x` on one head, the second occurrence in
# the last one FAIL, then a --rerun of the label print-head prints it under.

PR11='h.example/o/r#11'
DIR11="$XDG_STATE_HOME/sdlc/h.example/o/r/pr11/final-review"
run begin --pr "$PR11" --head-sha "$HEAD_A" --reviewers skill:x
run result --pr "$PR11" --pass 1 --reviewer 1:skill:x --verdict PASS --from "$SANDBOX/pass-detail"
run begin --pr "$PR11" --head-sha "$HEAD_A" --reviewers skill:a,skill:x
run result --pr "$PR11" --pass 2 --reviewer 1:skill:a --verdict PASS --from "$SANDBOX/pass-detail"
run result --pr "$PR11" --pass 2 --reviewer 2:skill:x --verdict PASS --from "$SANDBOX/pass-detail"
run begin --pr "$PR11" --head-sha "$HEAD_A" --reviewers skill:x,skill:x
run result --pr "$PR11" --pass 3 --reviewer 1:skill:x --verdict PASS --from "$SANDBOX/pass-detail"
run result --pr "$PR11" --pass 3 --reviewer 2:skill:x --verdict FAIL --from "$SANDBOX/fail-detail"
run print-head --pr "$PR11" --head-sha "$HEAD_A"
check "$OUT" "$(printf 'pass 3\t%s\tFAIL\n1:skill:x\tPASS\n1:skill:a\tPASS\n2:skill:x\tFAIL' "$HEAD_A")" \
  "print-head: an entry's second occurrence, first named by a later pass, prints under the position that pass gave it"
run begin --pr "$PR11" --head-sha "$HEAD_A" --rerun 2:skill:x
check "$RC:$OUT" 0:4 "begin --rerun: re-runs a label first named by a later pass than the entry's first occurrence"
run result --pr "$PR11" --pass 4 --reviewer 2:skill:x --verdict PASS --from "$SANDBOX/rerun-detail"
run print-head --pr "$PR11" --head-sha "$HEAD_A"
check "$OUT" "$(printf 'pass 4\t%s\tPASS\n1:skill:x\tPASS\n1:skill:a\tPASS\n2:skill:x\tPASS' "$HEAD_A")" \
  "print-head: a --rerun replaces the result of the reviewer print-head printed under its label"
run print-detail --pr "$PR11" --head-sha "$HEAD_A" --reviewer 2:skill:x
check "$RC:$OUT" "0:rerun clean" "print-detail --head-sha: follows the label --rerun re-ran"
run print-detail --pr "$PR11" --head-sha "$HEAD_A" --reviewer 1:skill:x
check "$RC:$OUT" "0:no finding" "print-detail --head-sha: the entry's first occurrence keeps its own result"
check "$([ -e "$DIR11/pass4" ] && echo claimed || echo none)" claimed "begin --rerun: the re-run claims the next pass"

# PR 12: passes `a,x` and then `x,x` on one head, which give the entry's
# two occurrences the same earliest position.

PR12='h.example/o/r#12'
run begin --pr "$PR12" --head-sha "$HEAD_A" --reviewers skill:a,skill:x
run result --pr "$PR12" --pass 1 --reviewer 1:skill:a --verdict PASS --from "$SANDBOX/pass-detail"
run result --pr "$PR12" --pass 1 --reviewer 2:skill:x --verdict PASS --from "$SANDBOX/pass-detail"
run begin --pr "$PR12" --head-sha "$HEAD_A" --reviewers skill:x,skill:x
run result --pr "$PR12" --pass 2 --reviewer 2:skill:x --verdict FAIL --from "$SANDBOX/fail-detail"
run print-head --pr "$PR12" --head-sha "$HEAD_A"
check "$OUT" "$(printf 'pass 2\t%s\tFAIL\n1:skill:a\tPASS\n2:skill:x\tPASS\n3:skill:x\tFAIL' "$HEAD_A")" \
  "print-head: a reviewer whose earliest position another of its entry holds prints under the next free position"
run print-detail --pr "$PR12" --head-sha "$HEAD_A" --reviewer 3:skill:x
check "$RC:$OUT" "0:src/a.sh:3 a bug" "print-detail --head-sha: follows a label above the position its pass stored it at"
run begin --pr "$PR12" --head-sha "$HEAD_A" --rerun 4:skill:x
check "$RC" 3 "begin --rerun: exits 3 for a label print-head does not print"
run begin --pr "$PR12" --head-sha "$HEAD_A" --rerun 3:skill:x
check "$RC:$OUT" 0:3 "begin --rerun: re-runs a reviewer under the label print-head prints it under"
run print-head --pr "$PR12" --head-sha "$HEAD_A"
check "$OUT" "$(printf 'pass 3\t%s\tFAIL\n1:skill:a\tPASS\n2:skill:x\tPASS\n3:skill:x\tFAIL' "$HEAD_A")" \
  "print-head: a --rerun of a moved label adds no reviewer"
run print-detail --pr "$PR12" --head-sha "$HEAD_A" --reviewer 3:skill:x
check "$RC:$OUT" "0:src/a.sh:3 a bug" "print-detail --head-sha: a re-run with no result yet leaves the earlier detail standing"
run result --pr "$PR12" --pass 3 --reviewer 3:skill:x --verdict PASS --from "$SANDBOX/rerun-detail"
run print-head --pr "$PR12" --head-sha "$HEAD_A"
check "$OUT" "$(printf 'pass 3\t%s\tPASS\n1:skill:a\tPASS\n2:skill:x\tPASS\n3:skill:x\tPASS' "$HEAD_A")" \
  "print-head: the re-run's result replaces that of the reviewer under the moved label"
run print-detail --pr "$PR12" --head-sha "$HEAD_A" --reviewer 3:skill:x
check "$RC:$OUT" "0:rerun clean" "print-detail --head-sha: follows the re-run of a moved label"
run print-detail --pr "$PR12" --head-sha "$HEAD_A" --reviewer 2:skill:x
check "$RC:$OUT" "0:no finding" "print-detail --head-sha: the other reviewer of the entry keeps its own detail"
run print-head --pr "$PR12" --head-sha "$HEAD_A"
check "$(printf '%s\n' "$OUT" | cut -f1 | sort | uniq -d)" "" "print-head: no label prints on two lines"
run begin --pr 'h.example/o/r#13' --head-sha "$HEAD_A" --reviewers skill:a
run print-detail --pr 'h.example/o/r#13' --head-sha "$HEAD_A" --reviewer 1:skill:a
check "$RC" 3 "print-detail --head-sha: exits 3 for a reviewer print-head prints as MISSING"

# --- print-detail --head-sha -----------------------------------------------

run print-detail --pr "$PR10" --pass 2 --reviewer 2:security-review
check "$RC:$OUT" "0:rerun clean" "print-detail: the --rerun pass holds its reviewer's detail at the position print-head prints"
run print-detail --pr "$PR10" --head-sha "$HEAD_A" --reviewer 2:security-review
check "$RC:$OUT" "0:rerun clean" "print-detail --head-sha: prints the latest result's detail"
run print-detail --pr "$PR10" --head-sha "$HEAD_A" --reviewer 1:security-review
check "$RC:$OUT" "0:no finding" "print-detail --head-sha: prints a result an earlier pass on the head stored"
run print-detail --pr "$PR9" --head-sha "$HEAD_B" --reviewer 1:code-review:high
check "$RC:$OUT" "0:no finding" "print-detail --head-sha: follows a reviewer a later pass re-ran"
run print-detail --pr "$PR9" --head-sha "$HEAD_A" --reviewer 3:skill:lint
check "$RC:$OUT" "0:no finding" "print-detail --head-sha: follows a reviewer a later pass stored at another position"
run print-detail --pr "$PR10" --head-sha "$HEAD_A" --reviewer 3:security-review
check "$RC" 3 "print-detail --head-sha: exits 3 for a reviewer print-head does not print"
run print-detail --pr "$PR10" --head-sha cccc3333 --reviewer 1:security-review
check "$RC" 3 "print-detail --head-sha: exits 3 on a head with no pass"

# --- route -----------------------------------------------------------------
# PR 14: a FAIL result routed, routed again, then re-run and routed anew.

PR14='h.example/o/r#14'
DIR14="$XDG_STATE_HOME/sdlc/h.example/o/r/pr14/final-review"
run begin --pr "$PR14" --head-sha "$HEAD_A" --reviewers skill:x,skill:y
run result --pr "$PR14" --pass 1 --reviewer 1:skill:x --verdict FAIL --from "$SANDBOX/fail-detail"
run route --pr "$PR14" --head-sha "$HEAD_A" --reviewer 1:skill:x
check "$RC:$OUT" "0:" "route: marks the latest result and exits 0"
check "$([ -e "$DIR14/pass1/reviewer1/routed" ] && echo marked || echo none)" marked \
  "route: the mark sits beside the result it marks"
run route --pr "$PR14" --head-sha "$HEAD_A" --reviewer 1:skill:x
check "$RC:$ERR" "4:sdlc-final-review-persist: the result of 1:skill:x on head $HEAD_A of h.example/o/r#14 was already routed to a fix loop" \
  "route: exits 4 on a result already marked"
run print-detail --pr "$PR14" --head-sha "$HEAD_A" --reviewer 1:skill:x
check "$RC:$OUT" "0:src/a.sh:3 a bug" "route: the mark leaves the detail as it was"
run begin --pr "$PR14" --head-sha "$HEAD_A" --rerun 1:skill:x
run result --pr "$PR14" --pass 2 --reviewer 1:skill:x --verdict FAIL --from "$SANDBOX/fail-detail"
run route --pr "$PR14" --head-sha "$HEAD_A" --reviewer 1:skill:x
check "$RC" 0 "route: a re-run's result is unmarked until route marks it"
run route --pr "$PR14" --pass 2 --reviewer 1:skill:x
check "$RC:$ERR" "4:sdlc-final-review-persist: the result of 1:skill:x in pass 2 of h.example/o/r#14 was already routed to a fix loop" \
  "route --pass: exits 4 on a result of that pass already marked"
run begin --pr "$PR14" --head-sha "$HEAD_A" --rerun 1:skill:x
run route --pr "$PR14" --pass 3 --reviewer 1:skill:x
check "$RC" 3 "route --pass: exits 3 for a re-run that stored no result, over an earlier result already marked"
check "$([ -e "$DIR14/pass3/reviewer1" ] && echo stored || echo none)" none \
  "route --pass: a refused route stores nothing"
run result --pr "$PR14" --pass 3 --reviewer 1:skill:x --verdict FAIL --from "$SANDBOX/fail-detail"
run route --pr "$PR14" --pass 3 --reviewer 1:skill:x
check "$RC:$OUT" "0:" "route --pass: marks the result the pass stored and exits 0"
check "$([ -e "$DIR14/pass3/reviewer1/routed" ] && echo marked || echo none)" marked \
  "route --pass: the mark sits beside the pass's result"
run route --pr "$PR14" --head-sha "$HEAD_A" --reviewer 1:skill:x
check "$RC" 4 "route --head-sha: reads the mark route --pass left on the latest result"
run route --pr "$PR14" --head-sha "$HEAD_A" --reviewer 2:skill:y
check "$RC" 3 "route: exits 3 for a reviewer with no result"
check "$([ -e "$DIR14/pass1/reviewer2" ] && echo stored || echo none)" none "route: a refused route stores nothing"
run route --pr "$PR14" --head-sha "$HEAD_B" --reviewer 1:skill:x
check "$RC" 3 "route: exits 3 on a head with no pass"
run route --pr "$PR14" --head-sha "$HEAD_A"
check "$RC" 2 "usage: route without --reviewer exits 2"
run route --pr "$PR14" --pass 1 --head-sha "$HEAD_A" --reviewer 1:skill:x
check "$RC" 2 "usage: route with both --pass and --head-sha exits 2"
run route --pr "$PR14" --reviewer 1:skill:x
check "$RC" 2 "usage: route with neither --pass nor --head-sha exits 2"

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
run begin --pr "$PR" --head-sha "$HEAD_A" --reviewers security-review --rerun 2:security-review
check "$RC" 2 "usage: begin with both --reviewers and --rerun exits 2"
run begin --pr "$PR" --head-sha "$HEAD_A"
check "$RC" 2 "usage: begin with neither --reviewers nor --rerun exits 2"
run begin --pr "$PR" --head-sha "$HEAD_A" --rerun security-review
check "$RC" 2 "usage: a --rerun with no position exits 2"
run print-detail --pr "$PR" --pass 1 --head-sha "$HEAD_A" --reviewer 1:security-review
check "$RC" 2 "usage: print-detail with both --pass and --head-sha exits 2"
run print-detail --pr "$PR" --reviewer 1:security-review
check "$RC" 2 "usage: print-detail with neither --pass nor --head-sha exits 2"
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
