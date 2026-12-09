#!/usr/bin/env bash
#
# sdlc-test.sh -- drive plugins/sdlc/bin/sdlc-agent-result-persist's
# records and round-log modes against a state root of its own: the
# round-0 seed write, the carry form that builds a later round's records
# file from the carried round, an edits file and the new records, each
# refusal the carry form makes, the empty payload the plain form stores
# and review and leave refuse, the plain form's refusal of a --from it
# cannot read, print-records with and without a --round
# bound, the path leave prints and its refusal of one carrying
# whitespace, stopped's --agent-id and
# print-in-flight's matching of a stopped to its child, the agent
# record and the agent ids print-agents reads back, a generator's
# leave refused for ids that do not continue the carried records, the
# round type an anchor writes and print's round-type line, the same-type
# carry and cross-type id sequence that type drives, print-records'
# --round-type selection, print-root's state root and its signpost,
# unfixed's count of the consecutive rounds of a type each theorem stayed
# disproved, the seed-review record and its refusals, and
# the repository's state directory: its repo.yml, the move of state from
# the layout that predates the host segment, and --mode repos. It also
# drives the --pr reference and its refusals, --mode list's repository
# operand against a stub gh, and sdlc-orchestrate-analysis's resolution
# of its PR against a stub pr-view, its reading of a fixer brief, its
# round-type column, its generator tiers, its wording of a seed the
# seed-review record marks and its per-class agreement report over the
# decision records of the PR, of the issue it closes and of a member its
# branch names that it does not close. It drives
# sdlc-decision's ask, answer, question, print and pending: a record a
# ruling resolves, an unclassified one no ruling resolves, the answer to
# a multi-problem record, a later answer on a record a reply left a
# problem open on, where a PR's and an issue's records are stored, the
# question ask stores, question's printing of it, and question's rendering
# of what an ask that stored none printed, from the record and the log,
# the repo.yml ask writes and its move of old-layout state, a design gap
# pending until answered, the existing pattern ask prints for a design
# gap only, and ask's refusal of an empty problem, an option with no
# evidence or cost, a malformed recommendation, a class outside the
# class list, a design gap with no existing pattern, a design-gap,
# outside-criteria-finding or loop-cap-reached option with no purpose, a
# purpose outside its values, a recommendation naming an unmet option
# beside one that holds, and a file: evidence that does not check out,
# beside its acceptance of an unmet recommendation when no option holds,
# of an option of another class with no purpose, and of an unmet
# recommendation of another class, and the purpose value it and question
# print beside each option's id; ask's plain and detailed views and
# its text and Markdown layouts, their reprint by question --detail
# --format, the Markdown layout's code delimiting and escaping of free
# text, plain's refusal of a code term, heading marker or placeholder in
# any printed slot whatever quote marks it holds, and the ids, log lines,
# answer, print and pending the view and the layout leave unchanged. It
# checks
# that a command a script does not handle exits through that script's
# own failure exit, and drives sdlc-pr-round,
# sdlc-pr-adjustments, sdlc-fixer-brief and sdlc-records-chain against a
# stub gh serving a PR's reviews and comments -- stamped, legacy,
# code-scanning, human and independent-pass reviews among them, beside
# round logs that start above 1 or skip a number -- and
# sdlc-pr-post-theorem-records against a stub sdlc-records-chain and a
# stub pr-comment.
#
# Needs bash, git, jq, yq (mikefarah v4+), the POSIX utilities,
# plugins/git-tools/bin/git-issue-branch and
# plugins/github-tools/bin/github-ref in the same checkout. Reaches no
# network.
#
# Usage: sdlc-test.sh    (exit 0 when every case passes)

set -uo pipefail

TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PERSIST="$TEST_DIR/../bin/sdlc-agent-result-persist"
# github-ref, which the github-tools plugin puts on PATH beside this one.
GITHUB_TOOLS_BIN="$(cd "$TEST_DIR/../../github-tools/bin" && pwd)"
PATH="$GITHUB_TOOLS_BIN:$PATH"
SANDBOX="$(mktemp -d "${TMPDIR:-/tmp}/sdlc-test.XXXXXX")"
trap 'rm -rf "$SANDBOX"' EXIT
FAILURES=0
TAB=$(printf '\t')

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

# Each case gets a state root and a scratch directory of its own, so no
# case reads a round another one wrote.
new_case() {
  CASE="$SANDBOX/$1"
  mkdir -p "$CASE/state"
  export XDG_STATE_HOME="$CASE/state"
}

# origin_checkout: makes $CASE/repo a checkout whose origin is
# https://h.example/o/r, and $CASE/origin-bin a stub gh that resolves any
# URL to it, so a reference run from the checkout with the stub first on
# PATH takes the parts it leaves out from h.example/o/r.
origin_checkout() {
  mkdir -p "$CASE/origin-bin"
  printf '#!/bin/sh\necho https://h.example/o/r\n' >"$CASE/origin-bin/gh"
  chmod +x "$CASE/origin-bin/gh"
  git init -q "$CASE/repo"
  git -C "$CASE/repo" remote add origin https://h.example/o/r
}

# persist <args...>: runs the script against PR 7 of h.example/o/r,
# leaving the exit status in RC and stderr in ERR.
persist() {
  "$PERSIST" --pr 'h.example/o/r#7' "$@" >/dev/null 2>"$CASE/err" </dev/null
  RC=$?
  ERR=$(cat "$CASE/err")
}

round_records() {
  cat "$XDG_STATE_HOME/sdlc/h.example/o/r/pr7/round$1/records" 2>/dev/null
}

# link_persist <dir>: puts into <dir> an sdlc-agent-result-persist that
# runs the real one, for a script that calls it off PATH. A symlink would
# not do: the script sources its lib from beside the path it was run by.
link_persist() {
  printf '#!/bin/sh\nexec "%s" "$@"\n' "$PERSIST" >"$1/sdlc-agent-result-persist"
  chmod +x "$1/sdlc-agent-result-persist"
}

SEED='T1
claim: the seed claim
issues: #1
settle-mode: semantic
pointers: a.md

T2
claim: the rejected seed claim
issues: #1
settle-mode: mechanical
pointers: b.md
state: retired
state-detail: human-refuted'

ROUND1='T1
claim: the seed claim
issues: #1
settle-mode: semantic
pointers: a.md
state: disproved
state-detail: finding 1, High
settled-at: aaa

T2
claim: the rejected seed claim
issues: #1
settle-mode: mechanical
pointers: b.md
state: retired
state-detail: human-refuted'

# seed_round <n> <records>: stores <records> as round <n>'s records file
# through the plain form.
seed_round() {
  printf '%s\n' "$2" >"$CASE/seed"
  persist --mode records --round "$1" --from "$CASE/seed"
  check "$RC" "0" "seed: round $1's records are stored by the plain form"
}

# --- the plain form ----------------------------------------------------

new_case plain
seed_round 0 "$SEED"
check "$(round_records 0)" "$SEED" "plain: the payload is stored byte for byte"

# --- a round-0 seed carried into round 1 -------------------------------

new_case seed-into-round1
seed_round 0 "$SEED"
printf 'T1\tstate\tdisproved\nT1\tstate-detail\tfinding 1, High\nT1\tsettled-at\taaa\n' >"$CASE/edits"
persist --mode records --round 1 --carry --edits "$CASE/edits"
check "$RC" "0" "seed carry: round 1 is written"
check "$(round_records 1)" "$ROUND1" "seed carry: the stamped seed record gains its fields after the others, in order"
check "$(round_records 0)" "$SEED" "seed carry: round 0's records are left as they were"

new_case seed-unstamped
seed_round 0 "$SEED"
persist --mode records --round 1 --carry
check "$RC" "3" "seed carry: a seed record left without state is refused"
check_contains "$ERR" "without a state: T1" "seed carry: the refusal names the unstamped id"
check "$(round_records 1)" "" "seed carry: a refused carry writes nothing"
check "$([ -d "$XDG_STATE_HOME/sdlc/h.example/o/r/pr7/round1" ] && echo made || echo absent)" "absent" \
  "seed carry: a refused carry creates no round directory"

# --- a carried round with a retirement edit ----------------------------

new_case retirement
seed_round 0 "$SEED"
seed_round 1 "$ROUND1"
printf 'T1\tstate\tretired\nT1\tstate-detail\thuman-refuted\n' >"$CASE/edits"
persist --mode records --round 2 --carry --edits "$CASE/edits"
check "$RC" "0" "retirement: round 2 is written"
check "$(round_records 2)" 'T1
claim: the seed claim
issues: #1
settle-mode: semantic
pointers: a.md
state: retired
state-detail: human-refuted
settled-at: aaa

T2
claim: the rejected seed claim
issues: #1
settle-mode: mechanical
pointers: b.md
state: retired
state-detail: human-refuted' "retirement: edited fields change in place and nothing else does"

# All four fields are added to a record holding none, from edits in the
# reverse of the canonical order, so a swap of any adjacent pair fails.
new_case added-field-order
seed_round 0 "$SEED"
printf 'T1\tseverity-override\tLow\nT1\tsettled-at\tbbb\nT1\tstate-detail\tfinding 1, High\nT1\tstate\tdisproved\n' >"$CASE/edits"
persist --mode records --round 1 --carry --edits "$CASE/edits"
check "$RC" "0" "added fields: round 1 is written"
check "$(round_records 1 | sed -n '5,9p')" 'pointers: a.md
state: disproved
state-detail: finding 1, High
settled-at: bbb
severity-override: Low' "added fields: lines a record lacks are appended in the canonical order"

new_case empty-value
seed_round 0 "$SEED"
seed_round 1 "$ROUND1"
printf 'T1\tstate-detail\t\n' >"$CASE/edits"
persist --mode records --round 2 --carry --edits "$CASE/edits"
check "$RC" "0" "empty value: an edit may carry an empty value"
check "$(round_records 2 | sed -n '7p')" "state-detail:" "empty value: the field is kept with no value"

# --- an empty-delta carry ----------------------------------------------

new_case empty-delta
seed_round 0 "$SEED"
seed_round 1 "$ROUND1"
persist --mode records --round 2 --carry
check "$RC" "0" "empty delta: a carry with no edits and no new records is written"
check "$(round_records 2)" "$ROUND1" "empty delta: the records carry forward unchanged"

new_case empty-from
seed_round 0 "$SEED"
seed_round 1 "$ROUND1"
: >"$CASE/new"
persist --mode records --round 2 --carry --from "$CASE/new"
check "$RC" "0" "empty delta: an empty --from file is accepted with --carry"
check "$(round_records 2)" "$ROUND1" "empty delta: an empty --from file appends nothing"

# --- appended minted records -------------------------------------------

new_case minted
seed_round 0 "$SEED"
seed_round 1 "$ROUND1"
printf 'T3\nclaim: minted\nissues: #1\nsettle-mode: semantic\npointers: c.md\nstate: disproved\n\nT4\nclaim: generated\nissues: #1\nsettle-mode: mechanical\npointers: d.md\nstate: retired\n' >"$CASE/new"
persist --mode records --round 2 --carry --from "$CASE/new"
check "$RC" "0" "minted: new records are appended"
check "$(round_records 2)" "$ROUND1

T3
claim: minted
issues: #1
settle-mode: semantic
pointers: c.md
state: disproved

T4
claim: generated
issues: #1
settle-mode: mechanical
pointers: d.md
state: retired" "minted: the result holds the carried records, then the new ones, in id order"

# --- refusals ----------------------------------------------------------

# refused <status> <label> <expected message fragment> <args...>: runs a
# carry into round 2 over a stored round 1 and checks it exited <status>,
# said why, and wrote nothing.
refused() {
  status=$1
  label=$2
  fragment=$3
  shift 3
  persist --mode records --round 2 "$@"
  check "$RC" "$status" "refusal: $label exits $status"
  check_contains "$ERR" "$fragment" "refusal: $label names the offending line"
  check "$(round_records 2)" "" "refusal: $label writes nothing"
}

new_case refusals
seed_round 0 "$SEED"
seed_round 1 "$ROUND1"

printf 'T9\tstate\tretired\n' >"$CASE/edits"
refused 3 "an edit to an id no record has" "names T9, which no carried record has" \
  --carry --edits "$CASE/edits"

printf 'T1\tclaim\tsomething else\n' >"$CASE/edits"
refused 3 "an edit to a field outside the four" "names field claim" \
  --carry --edits "$CASE/edits"

printf 'T1\tstate\tsurvived\n' >"$CASE/edits"
refused 3 "a state outside the three" "sets state survived" \
  --carry --edits "$CASE/edits"

printf 'T1\tstate\tretired\nT1\tstate\tunsettled\n' >"$CASE/edits"
refused 3 "a second edit to the same field" "edits state of T1 a second time: T1${TAB}state${TAB}unsettled" \
  --carry --edits "$CASE/edits"

printf 'T1 state retired\n' >"$CASE/edits"
refused 3 "an edit line without tabs" "line 1 is not <id><tab><field><tab><value>" \
  --carry --edits "$CASE/edits"

printf 'T2\nclaim: reused\nissues: #1\nsettle-mode: semantic\npointers: x\nstate: disproved\n' >"$CASE/new"
refused 3 "a new record with a carried id" "the new record T2 has an id a carried record already holds" \
  --carry --from "$CASE/new"

printf 'T4\nclaim: skipped\nissues: #1\nsettle-mode: semantic\npointers: x\nstate: disproved\n' >"$CASE/new"
refused 3 "a new record skipping an id" "the new record T4 is not the next id in sequence, which is T3" \
  --carry --from "$CASE/new"

printf 'T3\nclaim: unstamped\nissues: #1\nsettle-mode: semantic\npointers: x\n' >"$CASE/new"
refused 3 "a new record without state" "without a state: T3" \
  --carry --from "$CASE/new"

printf 'T1\tstate\tretired\n' >"$CASE/edits"
refused 2 "--edits without --carry" "--edits is accepted only with --carry" \
  --edits "$CASE/edits" --from "$CASE/edits"

new_case no-carried-round
persist --mode records --round 1 --carry
check "$RC" "3" "refusal: --carry with no carried round exits 3"
check_contains "$ERR" "found no round below --round 1 under" "refusal: --carry with no carried round says so"
check "$(round_records 1)" "" "refusal: --carry with no carried round writes nothing"

new_case no-round-below
seed_round 1 "$ROUND1"
persist --mode records --round 1 --carry
check "$RC" "3" "refusal: --carry with records only at --round exits 3"
check_contains "$ERR" "found no round below --round 1" "refusal: --carry with records only at --round says so"
check "$(round_records 1)" "$ROUND1" "refusal: --carry with records only at --round leaves them as they were"

# A resumed reviewer whose earlier instance stored this round's records
# stores them again: the carry reads the round below, never the round's
# own records, so the same edits rebuild the same file.
new_case resume-restore
seed_round 0 "$SEED"
printf 'T1\tstate\tdisproved\nT1\tstate-detail\tfinding 1, High\nT1\tsettled-at\taaa\n' >"$CASE/edits"
persist --mode records --round 1 --carry --edits "$CASE/edits"
check "$RC" "0" "resume: the first instance's carry is written"
persist --mode records --round 1 --carry --edits "$CASE/edits"
check "$RC" "0" "resume: a carry into the latest records round is accepted"
check "$(round_records 1)" "$ROUND1" "resume: the re-stored round is rebuilt from the round below, unchanged"
check "$(round_records 0)" "$SEED" "resume: the round below is left as it was"

printf 'T1\tstate\tunsettled\nT1\tstate-detail\t\nT1\tsettled-at\tbbb\n' >"$CASE/edits"
persist --mode records --round 1 --carry --edits "$CASE/edits"
check "$RC" "0" "resume: a carry with different edits is accepted"
check "$(round_records 1)" 'T1
claim: the seed claim
issues: #1
settle-mode: semantic
pointers: a.md
state: unsettled
state-detail:
settled-at: bbb

T2
claim: the rejected seed claim
issues: #1
settle-mode: mechanical
pointers: b.md
state: retired
state-detail: human-refuted' "resume: the edits apply to the round below, not to the round's stored records"

new_case above-round
seed_round 0 "$SEED"
seed_round 1 "$ROUND1"
seed_round 2 "$ROUND1"
persist --mode records --round 1 --carry
check "$RC" "3" "refusal: carrying below a round holding records exits 3"
check_contains "$ERR" "--mode records --carry --round 1 refused: round 2, above it, holds a records file" \
  "refusal: carrying below a round holding records names both rounds"
check "$(round_records 1)" "$ROUND1" "refusal: carrying below a round holding records leaves its records as they were"

new_case above-round-voided
seed_round 0 "$SEED"
seed_round 2 "$ROUND1"
mv "$XDG_STATE_HOME/sdlc/h.example/o/r/pr7/round2" "$XDG_STATE_HOME/sdlc/h.example/o/r/pr7/round2.voided-20260101T000000Z"
printf 'T1\tstate\tdisproved\nT1\tstate-detail\tfinding 1, High\nT1\tsettled-at\taaa\n' >"$CASE/edits"
persist --mode records --round 1 --carry --edits "$CASE/edits"
check "$RC" "0" "voided: a voided round above --round does not refuse the carry"
check "$(round_records 1)" "$ROUND1" "voided: the carry reads the round below"

# --- print-records -----------------------------------------------------

# print_records <args...>: runs print-records, leaving stdout in OUT.
print_records() {
  OUT=$("$PERSIST" --pr 'h.example/o/r#7' --mode print-records "$@" 2>"$CASE/err" </dev/null)
  RC=$?
  ERR=$(cat "$CASE/err")
}

new_case print-records
seed_round 0 "$SEED"
seed_round 1 "$ROUND1"
print_records
check "$OUT" "round 1
$ROUND1" "print-records: with no --round, the latest round's records are printed"
print_records --round 1
check "$OUT" "round 0
$SEED" "print-records: --round selects the latest round below it"
print_records --round 5
check "$(printf '%s\n' "$OUT" | sed -n 1p)" "round 1" "print-records: --round need not name a round holding records"

new_case print-records-none-below
seed_round 0 "$SEED"
print_records --round 0
check "$RC" "3" "print-records: no round below --round exits 3"
check_contains "$ERR" "no round below --round 0" "print-records: no round below --round says so"

new_case print-records-above-round
seed_round 0 "$SEED"
seed_round 1 "$ROUND1"
seed_round 2 "$ROUND1"
print_records --round 1
check "$RC" "3" "print-records: a round above --round holding records exits 3"
check "$OUT" "" "print-records: a round above --round holding records prints no records"
check_contains "$ERR" "--mode print-records --round 1 refused: round 2, above it, holds a records file" \
  "print-records: a round above --round holding records names both rounds"

new_case print-records-above-round-voided
seed_round 0 "$SEED"
seed_round 2 "$ROUND1"
mv "$XDG_STATE_HOME/sdlc/h.example/o/r/pr7/round2" "$XDG_STATE_HOME/sdlc/h.example/o/r/pr7/round2.voided-20260101T000000Z"
print_records --round 1
check "$RC" "0" "print-records: a voided round above --round does not refuse the read"
check "$OUT" "round 0
$SEED" "print-records: past a voided round above, --round reads the round below"

new_case carry-other-mode
persist --mode review --round 1 --carry
check "$RC" "2" "refusal: --carry outside --mode records exits non-zero"
check_contains "$ERR" "--carry is not accepted in --mode review" "refusal: --carry outside --mode records says so"

# --- a child's records, and which child is in flight -----------------------

round_log() {
  cat "$XDG_STATE_HOME/sdlc/h.example/o/r/pr7/round$1/log" 2>/dev/null
}

# as_child <agent-id> <args...>: runs the script from a directory named
# agent-<agent-id>, the way a child's worktree names its agent id, leaving
# stdout in OUT, stderr in ERR and the exit status in RC.
as_child() {
  local id=$1
  shift
  mkdir -p "$CASE/agent-$id"
  OUT=$(cd "$CASE/agent-$id" && "$PERSIST" --pr 'h.example/o/r#7' "$@" 2>"$CASE/err" </dev/null)
  RC=$?
  ERR=$(cat "$CASE/err")
}

# in_flight <stage> <agent>: runs print-in-flight, leaving stdout in OUT.
in_flight() {
  OUT=$("$PERSIST" --pr 'h.example/o/r#7' --mode print-in-flight --round 1 --stage "$1" --agent "$2" \
    2>"$CASE/err" </dev/null)
  RC=$?
  ERR=$(cat "$CASE/err")
}

new_case stopped-needs-agent-id
as_child A --mode enter --round 1 --theorem T1 --stage disprove
LOG_BEFORE=$(round_log 1)
persist --mode stopped --round 1 --theorem T1 --stage disprove
check "$RC" "2" "stopped: without --agent-id is refused"
check_contains "$ERR" "--agent-id is required in --mode stopped" "stopped: the refusal names the flag"
check "$(round_log 1)" "$LOG_BEFORE" "stopped: a refused stopped appends nothing to the log"

new_case stopped-carries-agent-id
persist --mode stopped --round 1 --theorem T1 --stage disprove --agent-id A
check "$RC" "0" "stopped: with --agent-id is written"
check "$(round_log 1 | awk '{print $1, $2, $3, $5}')" "stopped T1 disprove A" "stopped: the record names the child it writes off"

new_case in-flight-late-stop
as_child A --mode enter --round 1 --theorem T1 --stage disprove
as_child B --mode enter --round 1 --theorem T1 --stage disprove
persist --mode stopped --round 1 --theorem T1 --stage disprove --agent-id A
in_flight disprove theorem-disprover
check "$RC" "0" "in flight: print-in-flight exits 0"
check "$(printf '%s\n' "$OUT" | awk '{print $1, $2}')" "T1 B" \
  "in flight: an original child's stopped landing after its replacement's enter leaves the replacement in flight"

new_case in-flight-states
as_child A --mode enter --round 1 --theorem T1 --stage disprove
as_child B --mode enter --round 1 --theorem T2 --stage disprove
as_child C --mode enter --round 1 --theorem T3 --stage disprove
as_child D --mode enter --round 1 --theorem T4 --stage verify
persist --mode stopped --round 1 --theorem T2 --stage disprove --agent-id B
printf 'VERDICT: SURVIVED\nTHEOREM: T3\nCHECKED: x\n' >"$CASE/report"
as_child C --mode leave --round 1 --theorem T3 --stage disprove --agent theorem-disprover --from "$CASE/report"
in_flight disprove theorem-disprover
check "$(printf '%s\n' "$OUT" | awk '{print $1, $2}')" "T1 A" \
  "in flight: a stopped child, a child that left and another stage's child are not in flight"

new_case in-flight-result-file
as_child A --mode enter --round 1 --theorem T1 --stage disprove
printf 'VERDICT: SURVIVED\nTHEOREM: T1\nCHECKED: x\n' \
  >"$XDG_STATE_HOME/sdlc/h.example/o/r/pr7/round1/T1-theorem-disprover"
in_flight disprove theorem-disprover
check "$OUT" "" "in flight: a theorem whose result file exists has no child in flight"

new_case leave-prints-path
printf 'VERDICT: SURVIVED\nTHEOREM: T1\nCHECKED: x\n' >"$CASE/report"
as_child A --mode leave --round 1 --theorem T1 --stage disprove --agent theorem-disprover --from "$CASE/report"
check "$RC:$OUT" "0:$XDG_STATE_HOME/sdlc/h.example/o/r/pr7/round1/T1-theorem-disprover" \
  "leave: prints the result file's path"

new_case leave-spaced-state-root
export XDG_STATE_HOME="$CASE/state root"
as_child G --mode enter --round 1 --theorem list --stage generate
printf 'no new theorems\nCOUNT: mechanical 0, semantic 0\n' >"$CASE/report"
as_child G --mode leave --round 1 --theorem list --stage generate --agent theorem-generator --from "$CASE/report"
check "$RC:$OUT" "3:" "leave: a result path carrying whitespace is refused"
check_contains "$ERR" "carries whitespace" "leave: the refusal names the whitespace"
check "$([ -e "$XDG_STATE_HOME/sdlc/h.example/o/r/pr7/round1/list-theorem-generator" ] && echo written || echo none)" "none" \
  "leave: a refused leave writes no result file"
check "$(round_log 1 | grep -c '^leave')" "0" "leave: a refused leave appends no leave record"

# --- the agents a PR's state names ------------------------------------------

# print_agents: runs print-agents, leaving stdout in OUT.
print_agents() {
  OUT=$("$PERSIST" --pr 'h.example/o/r#7' --mode print-agents 2>"$CASE/err" </dev/null)
  RC=$?
  ERR=$(cat "$CASE/err")
}

new_case agents-none
print_agents
check "$RC:$OUT" "0:" "agents: a PR with no state names none"
check "$([ -e "$XDG_STATE_HOME/sdlc" ] && echo made || echo absent)" "absent" "agents: print-agents creates nothing"

new_case agents-recorded
persist --mode agent --agent issue-developer --agent-id d1
check "$RC" "0" "agents: an agent record is written"
check "$(awk '{print $1, $3, $4}' "$XDG_STATE_HOME/sdlc/h.example/o/r/pr7/agents")" "agent issue-developer d1" \
  "agents: the record names the definition and the agent id"
check "$(cat "$XDG_STATE_HOME/sdlc/h.example/o/r/repo.yml" 2>/dev/null | sed -n 2p)" "host: h.example" \
  "agents: the record's directory carries repo.yml"
check "$([ -e "$XDG_STATE_HOME/sdlc/h.example/o/r/pr7/round" ] && echo made || echo absent)" "absent" \
  "agents: an agent record creates no round directory"
persist --mode agent --agent theorem-based-pr-reviewer --agent-id r1
as_child g1 --mode enter --round 1 --theorem list --stage generate
as_child v1 --mode enter --round 1 --theorem T1 --stage disprove
as_child v1 --mode enter --round 1 --theorem T2 --stage disprove
as_child old --mode enter --round 2 --theorem list --stage generate
mv "$XDG_STATE_HOME/sdlc/h.example/o/r/pr7/round2" "$XDG_STATE_HOME/sdlc/h.example/o/r/pr7/round2.voided-20260101T000000Z"
print_agents
check "$RC" "0" "agents: print-agents exits 0"
check "$(printf '%s\n' "$OUT" | tr '\n' ' ')" "d1 g1 old r1 v1 " \
  "agents: every recorded spawn and every child that entered a round, voided rounds included, once each"

new_case agents-written-off-before-enter
persist --mode anchor --round 1 --head-sha aaa --round-type code-and-instruction-markdown
persist --mode spawn --round 1 --theorem T1 --stage disprove --agent theorem-disprover --model default --effort default
persist --mode agent --agent theorem-disprover --agent-id w1
persist --mode stopped --round 1 --theorem T1 --stage disprove --agent-id -
print_agents
check "$RC:$OUT" "0:w1" "agents: a review child written off before its enter is named by its agent record"

new_case agents-refusals
persist --mode agent --agent issue-developer
check "$RC" "2" "agents: an agent record without --agent-id is refused"
check_contains "$ERR" "--agent-id is required in --mode agent" "agents: the refusal names --agent-id"
persist --mode agent --agent-id d1
check_contains "$RC:$ERR" "2:" "agents: an agent record without --agent is refused"
check_contains "$ERR" "--agent is required in --mode agent" "agents: the refusal names --agent"
persist --mode agent --agent issue-developer --agent-id 'd 1'
check_contains "$ERR" "--agent-id must be a single token" "agents: an agent id carrying whitespace is refused"
persist --mode agent --round 1 --agent issue-developer --agent-id d1
check_contains "$ERR" "--round is not accepted in --mode agent" "agents: an agent record takes no --round"
persist --mode print-agents --round 1
check_contains "$ERR" "--round is not accepted in --mode print-agents" "agents: print-agents takes no --round"
check "$([ -e "$XDG_STATE_HOME/sdlc" ] && echo made || echo absent)" "absent" "agents: a refused record writes nothing"

# --- a generator's ids against the carried records --------------------------

# theorem_list <first> <last>: prints a generator's list of the theorems
# T<first> to T<last>, with its closing count and a retirement.
theorem_list() {
  for n in $(seq "$1" "$2"); do
    printf 'T%s\nclaim: claim %s\nissues: #1\nsettle-mode: semantic\npointers: a.md\n\n' "$n" "$n"
  done
  printf 'RETIREMENTS\nT1 — removed by the delta.\n\nCOUNT: mechanical 0, semantic %s\n' "$(($2 - $1 + 1))"
}

# Round 1's records hold T1 to T17.
SEVENTEEN=$(for n in $(seq 1 17); do
  [ "$n" -eq 1 ] || printf '\n'
  printf 'T%s\nclaim: claim %s\nissues: #1\nsettle-mode: semantic\npointers: a.md\nstate: retired\n' "$n" "$n"
done)

new_case generate-collides
seed_round 1 "$SEVENTEEN"
theorem_list 1 2 >"$CASE/list"
as_child G --mode leave --round 2 --theorem list --stage generate --agent theorem-generator --from "$CASE/list"
check "$RC:$OUT" "3:" "generate ids: a list opening at T1 over records holding T1 to T17 is refused"
check_contains "$ERR" "the new record T1 has an id a carried record already holds; the next id in sequence is T18" \
  "generate ids: the refusal names the colliding id and the expected next id"
check "$([ -e "$XDG_STATE_HOME/sdlc/h.example/o/r/pr7/round2/list-theorem-generator" ] && echo written || echo none)" "none" \
  "generate ids: a refused list writes no result file"
check "$(round_log 2 | grep -c '^leave')" "0" "generate ids: a refused list appends no leave record"

new_case generate-continues
seed_round 1 "$SEVENTEEN"
theorem_list 18 19 >"$CASE/list"
as_child G --mode leave --round 2 --theorem list --stage generate --agent theorem-generator --from "$CASE/list"
check "$RC" "0" "generate ids: a list opening at T18 over records holding T1 to T17 is stored"
check "$(round_log 2 | grep -c '^leave list generate')" "1" "generate ids: the stored list's leave record is appended"

new_case generate-skips
seed_round 1 "$SEVENTEEN"
printf 'T18\nclaim: a\nissues: #1\nsettle-mode: semantic\npointers: a.md\n\nT20\nclaim: b\nissues: #1\nsettle-mode: semantic\npointers: a.md\n\nCOUNT: mechanical 0, semantic 2\n' \
  >"$CASE/list"
as_child G --mode leave --round 2 --theorem list --stage generate --agent theorem-generator --from "$CASE/list"
check "$RC" "3" "generate ids: a list skipping an id is refused"
check_contains "$ERR" "the new record T20 is not the next id in sequence, which is T19" \
  "generate ids: the refusal names the out-of-sequence id and the expected next id"

new_case generate-round0
theorem_list 2 3 >"$CASE/list"
as_child G --mode leave --round 0 --theorem list --stage generate --agent theorem-generator --from "$CASE/list"
check "$RC" "3" "generate ids: a round-0 list opening at T2 is refused"
check_contains "$ERR" "the new record T2 is not the next id in sequence, which is T1" \
  "generate ids: a round-0 list must open at T1"

new_case generate-no-records
theorem_list 1 2 >"$CASE/list"
as_child G --mode leave --round 1 --theorem list --stage generate --agent theorem-generator --from "$CASE/list"
check "$RC" "0" "generate ids: a round with no records below it accepts a list opening at T1"

# --- round types -----------------------------------------------------------

# anchor <n> <type>: anchors round <n> on head abc as a round of <type>.
anchor() {
  persist --mode anchor --round "$1" --head-sha abc --round-type "$2"
  check "$RC" "0" "anchor: round $1 is anchored as $2"
}

new_case round-type-anchor
anchor 1 documentation
check "$(round_log 1 | awk '$1 == "anchor" {print $3, $4}')" "abc documentation" \
  "round type: the anchor line carries the round's type after its head"
OUT=$("$PERSIST" --pr 'h.example/o/r#7' --mode print --round 1 2>/dev/null </dev/null)
check "$(printf '%s\n' "$OUT" | tail -n 1)" "round-type documentation" "round type: print ends with the round's type"
persist --mode anchor --round 1 --head-sha abc --round-type code-and-instruction-markdown
check "$RC" "3" "round type: re-anchoring the same head as another type is refused"
check_contains "$ERR" "the round is anchored as documentation, not code-and-instruction-markdown" \
  "round type: the refusal names both types"
check "$(round_log 1 | grep -c '^anchor')" "1" "round type: a refused re-anchor writes nothing"
persist --mode anchor --round 2 --head-sha abc
check_contains "$RC:$ERR" "2:" "round type: an anchor without --round-type is refused"
check_contains "$ERR" "--round-type is required in --mode anchor" "round type: the refusal names --round-type"
persist --mode anchor --round 2 --head-sha abc --round-type prose
check_contains "$ERR" "--round-type must be code-and-instruction-markdown or documentation: prose" \
  "round type: a type outside the two is refused"
persist --mode spawn --round 1 --theorem T1 --stage disprove --agent theorem-disprover --model default \
  --effort default --round-type documentation
check_contains "$ERR" "--round-type is not accepted in --mode spawn" "round type: a mode that writes no anchor refuses it"

new_case round-type-unanchored
mkdir -p "$XDG_STATE_HOME/sdlc/h.example/o/r/pr7/round1"
printf 'anchor 2026-01-01T00:00:00Z abc\n' >"$XDG_STATE_HOME/sdlc/h.example/o/r/pr7/round1/log"
OUT=$("$PERSIST" --pr 'h.example/o/r#7' --mode print --round 1 2>/dev/null </dev/null)
check "$(printf '%s\n' "$OUT" | tail -n 1)" "round-type code-and-instruction-markdown" \
  "round type: an anchor naming no type is a code and instruction Markdown round"

# Rounds 0 and 1 review code; round 2 is the first documentation round.
new_case round-type-carry
seed_round 0 "$SEED"
anchor 1 code-and-instruction-markdown
seed_round 1 "$SEVENTEEN"
anchor 2 documentation
print_records --round 2
check "$RC" "3" "round type: a first documentation round carries no code records"
check_contains "$ERR" "no round below --round 2 under" "round type: the refusal says no round below holds records"
check_contains "$ERR" "of type documentation" "round type: the refusal names the round's type"
theorem_list 1 2 >"$CASE/list"
as_child G --mode leave --round 2 --theorem list --stage generate --agent theorem-generator --from "$CASE/list"
check_contains "$RC:$ERR" "3:" "round type: a first documentation round's list opening at T1 is refused"
check_contains "$ERR" "is not the next id in sequence, which is T18" \
  "round type: the expected id is above the highest id of the other type"
theorem_list 18 18 >"$CASE/list"
as_child G --mode leave --round 2 --theorem list --stage generate --agent theorem-generator --from "$CASE/list"
check "$RC" "0" "round type: a first documentation round's list continuing the PR's sequence is stored"
DOC_T18='T18
claim: the documentation claim
issues: #1
settle-mode: semantic
pointers: README.md
state: disproved
state-detail: finding 1, High
settled-at: aaa'
seed_round 2 "$DOC_T18"
anchor 3 code-and-instruction-markdown
print_records --round 3
check "$(printf '%s\n' "$OUT" | sed -n 1p)" "round 1" \
  "round type: a code round carries the code round below, past a documentation one"
seed_round 3 "$SEVENTEEN
$(printf '\nT19\nclaim: claim 19\nissues: #1\nsettle-mode: semantic\npointers: a.md\nstate: retired')"
anchor 4 documentation
print_records --round 4
check "$OUT" "round 2
$DOC_T18" "round type: a documentation round carries the documentation round below"
printf 'T18\tstate\tretired\nT18\tstate-detail\tsurvived\n' >"$CASE/edits"
printf 'T19\nclaim: a\nissues: #1\nsettle-mode: semantic\npointers: README.md\nstate: retired\n' >"$CASE/new"
persist --mode records --round 4 --carry --edits "$CASE/edits" --from "$CASE/new"
check "$RC" "3" "round type: a new record taking an id the other type holds is refused"
check_contains "$ERR" "the new record T19 is not the next id in sequence, which is T20" \
  "round type: the carry expects the id above the highest of either type"
printf 'T20\nclaim: a\nissues: #1\nsettle-mode: semantic\npointers: README.md\nstate: retired\n' >"$CASE/new"
persist --mode records --round 4 --carry --edits "$CASE/edits" --from "$CASE/new"
check "$RC" "0" "round type: a new record continuing the PR's sequence is carried"
check "$(round_records 4 | awk '/^T[0-9]+$/' | tr '\n' ' ')" "T18 T20 " \
  "round type: the carry holds the documentation records and the new one alone"
print_records --round-type documentation
check "$(printf '%s\n' "$OUT" | sed -n 1p)" "round 4" "round type: --round-type selects the latest round of that type"
print_records --round-type code-and-instruction-markdown
check "$(printf '%s\n' "$OUT" | sed -n 1p)" "round 3" "round type: --round-type selects the latest round of the other type"
print_records --round 4 --round-type documentation
check_contains "$RC:$ERR" "2:" "round type: --round-type beside --round is refused"
check_contains "$ERR" "--round-type is not accepted with --round in --mode print-records" \
  "round type: the refusal says the round's anchor names its type"

# --- an empty payload ------------------------------------------------------

# Round 1 reviews code; round 2 is a first documentation round whose
# generator emitted no theorems, and round 3 the documentation round after.
new_case empty-records-from
seed_round 0 "$SEED"
anchor 1 code-and-instruction-markdown
seed_round 1 "$SEVENTEEN"
anchor 2 documentation
: >"$CASE/new"
persist --mode records --round 2 --from "$CASE/new"
check "$RC" "0" "empty records: an empty --from file is stored by the plain form"
check "$([ -f "$XDG_STATE_HOME/sdlc/h.example/o/r/pr7/round2/records" ] && wc -c <"$XDG_STATE_HOME/sdlc/h.example/o/r/pr7/round2/records" | tr -d ' ')" "0" \
  "empty records: the round's records file is stored empty"
anchor 3 documentation
print_records --round 3
check "$RC:$OUT" "0:round 2" "empty records: a later round of the type finds the round that stored them"
persist --mode records --round 3 --carry --from "$CASE/new"
check "$RC" "0" "empty records: a later round of the type carries them forward"
check "$([ -f "$XDG_STATE_HOME/sdlc/h.example/o/r/pr7/round3/records" ] && echo stored || echo none)" "stored" \
  "empty records: the carried round's records file is stored"

new_case empty-records-stdin
persist --mode records --round 1
check "$RC" "0" "empty records: nothing on stdin is stored by the plain form"
check "$([ -f "$XDG_STATE_HOME/sdlc/h.example/o/r/pr7/round1/records" ] && wc -c <"$XDG_STATE_HOME/sdlc/h.example/o/r/pr7/round1/records" | tr -d ' ')" "0" \
  "empty records: the records file from empty stdin is stored empty"

new_case records-from-missing
persist --mode records --round 1 --from "$CASE/absent"
check "$RC" "2" "records: a --from naming no file is refused"
check_contains "$ERR" "--from names no file: $CASE/absent" "records: the refusal names the path"
check "$(round_records 1)" "" "records: a refused --from stores no records"

new_case records-from-unreadable
printf 'T1\n' >"$CASE/locked"
chmod 000 "$CASE/locked"
if [ -r "$CASE/locked" ]; then
  echo "SKIP  records: an unreadable --from file exits 1 (the file stays readable to this user)"
else
  persist --mode records --round 1 --from "$CASE/locked"
  check_contains "$RC:$ERR" "1:" "records: an unreadable --from file exits 1"
  check_contains "$ERR" "$CASE/locked could not be read" "records: the failure names the file"
  check "$([ -f "$XDG_STATE_HOME/sdlc/h.example/o/r/pr7/round1/records" ] && echo stored || echo none)" "none" \
    "records: an unreadable --from file stores no records"
fi
chmod 600 "$CASE/locked"

new_case empty-review
: >"$CASE/empty"
persist --mode review --round 1 --from "$CASE/empty"
check "$RC" "3" "empty review: an empty --from file is refused"
check_contains "$ERR" "--mode review takes the review from --from, and $CASE/empty is empty" \
  "empty review: the refusal names the file"
persist --mode review --round 1
check "$RC" "3" "empty review: nothing on stdin is refused"
check_contains "$ERR" "--mode review takes the review on stdin, and nothing arrived" \
  "empty review: the refusal says nothing arrived"
check "$([ -e "$XDG_STATE_HOME/sdlc/h.example/o/r/pr7/round1/review" ] && echo stored || echo none)" "none" \
  "empty review: a refused review stores nothing"

# empty_report <stage> <agent> <theorem>: leaves an empty report for
# <theorem> at <stage> and checks it is refused with nothing stored.
empty_report() {
  as_child A --mode leave --round 1 --theorem "$3" --stage "$1" --agent "$2" --from "$CASE/empty"
  check "$RC:$OUT" "3:" "empty report: an empty $1 report is refused"
  check_contains "$ERR" "--mode leave takes the report from --from, and $CASE/empty is empty" \
    "empty report: the $1 refusal names the file"
  check "$([ -e "$XDG_STATE_HOME/sdlc/h.example/o/r/pr7/round1/$3-$2" ] && echo stored || echo none)" "none" \
    "empty report: a refused $1 report stores no result file"
}

new_case empty-report
: >"$CASE/empty"
empty_report generate theorem-generator list
empty_report disprove theorem-disprover T1
empty_report verify counterexample-verifier T1
check "$(round_log 1 | grep -c '^leave')" "0" "empty report: a refused report appends no leave record"

# --- the repository's state directory ------------------------------------

REPO_YML='schema-version: 1
host: h.example
owner: o
repo: r'

new_case repo-yml-new
seed_round 0 "$SEED"
check "$(cat "$XDG_STATE_HOME/sdlc/h.example/o/r/repo.yml" 2>/dev/null)" "$REPO_YML" \
  "state layout: a new state directory gets repo.yml naming its repository"

# Every form github-ref item --type pr accepts names the same state: a
# short form run from a checkout of h.example/o/r takes its parts from
# origin's repository, and the state is keyed on the canonical reference.
new_case pr-short-forms
origin_checkout
mkdir -p "$XDG_STATE_HOME/sdlc/h.example/o/r/pr7/round1"
printf 'anchor 2026-01-01T00:00:00Z abc\n' >"$XDG_STATE_HOME/sdlc/h.example/o/r/pr7/round1/log"
for given in 7 '#7' 'r#7' 'o/r#7' 'h.example/o/r#7' 'h.example/o/r/#7' 'https://h.example/o/r#7' \
  'https://h.example/o/r/pull/7'; do
  OUT=$(cd "$CASE/repo" && PATH="$CASE/origin-bin:$PATH" "$PERSIST" --pr "$given" --round 1 --mode print 2>"$CASE/err" </dev/null)
  check "$?:$(printf '%s\n' "$OUT" | sed -n 1p)" "0:anchor 2026-01-01T00:00:00Z abc" \
    "--pr $given: reads the state of h.example/o/r#7"
done
OUT=$(cd "$CASE/repo" && PATH="$CASE/origin-bin:$PATH" "$PERSIST" --pr 7 --mode print-root 2>"$CASE/err" </dev/null)
check "$(printf '%s\n' "$OUT" | sed -n 1p)" "$XDG_STATE_HOME/sdlc/h.example/o/r/pr7/" \
  "--pr 7: the state directory is the canonical reference's"

new_case pr-short-no-origin
mkdir -p "$CASE/plain"
OUT=$(cd "$CASE/plain" && "$PERSIST" --pr 7 --round 1 --mode print 2>"$CASE/err" </dev/null)
check "$?" "1" "refusal: a short --pr outside a checkout exits 1"
check_contains "$(cat "$CASE/err")" "github-ref resolves no repository from the checkout's origin remote" \
  "refusal: a short --pr outside a checkout says the current repository cannot be resolved"

new_case pr-no-number
"$PERSIST" --pr 'h.example/o/r#' --round 1 --mode print >/dev/null 2>"$CASE/err" </dev/null
check "$?" "2" "refusal: a --pr without its number is a usage error"

new_case repo-flag-gone
"$PERSIST" --repo h.example/o/r --pr 'h.example/o/r#7' --round 1 --mode print >/dev/null 2>"$CASE/err" </dev/null
check "$?" "2" "refusal: there is no --repo flag"

for case in '../o/r#7|host|..' 'h.example/../r#7|owner|..' 'h.example/o/..#7|repo|..' './o/r#7|host|.' \
  'h.example/./r#7|owner|.' 'h.example/o/.#7|repo|.'; do
  dots=${case%%|*}
  refused=${case#*|}
  new_case "pr-dots-$(printf '%s' "$dots" | tr -c 'A-Za-z0-9' '_')"
  "$PERSIST" --pr "$dots" --mode delete >/dev/null 2>"$CASE/err" </dev/null
  check "$?" "2" "refusal: --pr $dots is refused"
  check "$(cat "$CASE/err")" \
    "sdlc-agent-result-persist: --pr names a repository whose ${refused%|*} github-ref refuses, '${refused#*|}': $dots" \
    "refusal: --pr $dots names the refused part"
done

# A canonical --pr <host>/<owner>/<repo>#<n> reads its state from
# sdlc/<host>/<owner>/<repo>/pr<n>/.
new_case pr-same-directory
mkdir -p "$XDG_STATE_HOME/sdlc/h.example/o/r/pr7/round1"
printf 'anchor 2026-01-01T00:00:00Z abc\n' >"$XDG_STATE_HOME/sdlc/h.example/o/r/pr7/round1/log"
OUT=$("$PERSIST" --pr 'h.example/o/r#7' --round 1 --mode print 2>"$CASE/err" </dev/null)
check "$(printf '%s\n' "$OUT" | sed -n 1p)" "anchor 2026-01-01T00:00:00Z abc" \
  "canonical --pr: reads the state directory sdlc/<host>/<owner>/<repo>/pr<n>/"

new_case repo-dot-segment
"$PERSIST" --mode list h.example/../r >/dev/null 2>"$CASE/err" </dev/null
check "$?" "2" "refusal: a .. segment in list's repository is refused"

# migrate_case <name>: a state root holding round 0 of PR 7 in the layout
# that predates the host segment, at sdlc/o/r/.
migrate_case() {
  new_case "$1"
  mkdir -p "$XDG_STATE_HOME/sdlc/o/r/pr7/round0"
  printf '%s\n' "$SEED" >"$XDG_STATE_HOME/sdlc/o/r/pr7/round0/records"
}

migrate_case migrate-on-read
OUT=$("$PERSIST" --pr 'h.example/o/r#7' --mode print-records 2>"$CASE/err" </dev/null)
check "$?" "0" "migration: a read of old-layout state succeeds"
check "$OUT" "round 0
$SEED" "migration: the read sees the moved records"
check "$([ -e "$XDG_STATE_HOME/sdlc/o" ] && echo present || echo gone)" "gone" \
  "migration: the old directory is gone"
check "$(cat "$XDG_STATE_HOME/sdlc/h.example/o/r/repo.yml" 2>/dev/null)" "$REPO_YML" \
  "migration: the moved directory gets repo.yml"

migrate_case migrate-on-list
OUT=$("$PERSIST" --mode list h.example/o/r 2>"$CASE/err" </dev/null)
check "$OUT" "h.example/o/r#7" "migration: list moves old-layout state and lists it"

migrate_case migrate-conflict
mkdir -p "$XDG_STATE_HOME/sdlc/h.example/o/r"
"$PERSIST" --mode list h.example/o/r >/dev/null 2>"$CASE/err" </dev/null
check "$?" "3" "migration: state at both paths exits 3"
check "$(grep -c "is at both $XDG_STATE_HOME/sdlc/o/r and $XDG_STATE_HOME/sdlc/h.example/o/r" "$CASE/err")" "1" \
  "migration: the refusal names both paths"
check "$([ -e "$XDG_STATE_HOME/sdlc/o/r/pr7/round0/records" ] && echo kept || echo moved)" "kept" \
  "migration: a refused move leaves the old state where it was"

# A <host>/<owner> directory of the current layout sits at the same depth
# as old-layout state, and is not mistaken for it.
new_case migrate-not-host-dir
"$PERSIST" --pr 'o/r/x#7' --round 0 --mode records --from /dev/stdin >/dev/null 2>&1 <<EOF
$SEED
EOF
"$PERSIST" --mode list h.example/o/r >/dev/null 2>"$CASE/err" </dev/null
check "$?" "0" "migration: a run beside a current-layout <host>/<owner> directory succeeds"
check "$([ -e "$XDG_STATE_HOME/sdlc/o/r/x/repo.yml" ] && echo kept || echo moved)" "kept" \
  "migration: a current-layout <host>/<owner> directory is not moved"

# --mode repos names every repository directory from its repo.yml, a
# directory whose repo.yml disagrees with its path, and old-layout state.
migrate_case repos
seed_round 0 "$SEED"
"$PERSIST" --pr 'h.example/o/x#7' --round 0 --mode records --from /dev/stdin >/dev/null 2>&1 <<EOF
$SEED
EOF
mkdir -p "$XDG_STATE_HOME/sdlc/old/one/pr3"
mv "$XDG_STATE_HOME/sdlc/h.example/o/x" "$XDG_STATE_HOME/sdlc/h.example/o/moved"
OUT=$("$PERSIST" --mode repos 2>"$CASE/err" </dev/null)
check "$OUT" "mismatch h.example/o/x h.example/o/moved
repo h.example/o/r h.example/o/r
old old/one old/one" "repos: each directory by its repo.yml, a mismatch, and old-layout state"
"$PERSIST" --mode repos --pr 'h.example/o/r#7' >/dev/null 2>"$CASE/err" </dev/null
check "$?" "2" "repos: --pr is refused"
"$PERSIST" --mode repos h.example/o/r >/dev/null 2>"$CASE/err" </dev/null
check "$?" "2" "repos: a repository operand is refused"
"$PERSIST" --mode repos --deadline-minutes 5 >/dev/null 2>"$CASE/err" </dev/null
check "$?" "2" "repos: --deadline-minutes is refused"
check_contains "$(cat "$CASE/err")" "--deadline-minutes is not accepted in --mode repos" \
  "repos: the --deadline-minutes refusal says so"
"$PERSIST" --mode repos --full >/dev/null 2>"$CASE/err" </dev/null
check "$?" "2" "repos: --full is refused"
check_contains "$(cat "$CASE/err")" "--full is not accepted in --mode repos" "repos: the --full refusal says so"
# Every other flag is refused too, the file-naming ones given a file that
# exists so only the mode can refuse them.
printf 'x\n' >"$CASE/payload"
for given in "--round 1" "--head-sha aaa" "--round-type documentation" "--theorem T1" "--stage disprove" \
  "--agent theorem-disprover" "--model default" "--effort low" "--agent-id A" "--tokens 1" "--tools 1" \
  "--ms 1" "--from $CASE/payload" "--carry" "--edits $CASE/payload" "--loop-exited" "--issues 1"; do
  read -r flag value <<<"$given"
  "$PERSIST" --mode repos "$flag" ${value:+"$value"} >/dev/null 2>"$CASE/err" </dev/null
  check "$?" "2" "repos: $flag is refused"
  check_contains "$(cat "$CASE/err")" "$flag" "repos: the $flag refusal names it"
done
# A flag is refused by its presence, so an empty value is refused too.
for flag in --pr --round --head-sha --round-type --theorem --stage --agent --model --effort --agent-id \
  --tokens --tools --ms --from --edits --deadline-minutes --issues; do
  "$PERSIST" --mode repos "$flag" "" >/dev/null 2>"$CASE/err" </dev/null
  check "$?" "2" "repos: $flag with an empty value is refused"
  check_contains "$(cat "$CASE/err")" "$flag is not accepted in --mode repos" \
    "repos: the empty $flag refusal names it"
done

# A current-layout <host>/<owner> directory with no repo.yml beneath it,
# empty or holding a repository directory, holds no pr<n> directory of its
# own, and is not old-layout state.
new_case repos-no-repo-yml
mkdir -p "$XDG_STATE_HOME/sdlc/hostx/acme" "$XDG_STATE_HOME/sdlc/hostx/beta/r1"
OUT=$("$PERSIST" --mode repos 2>"$CASE/err" </dev/null)
check "$OUT" "" "repos: a <host>/<owner> directory without repo.yml is not reported old"
"$PERSIST" --mode list h.example/hostx/acme >/dev/null 2>"$CASE/err" </dev/null
check "$([ -d "$XDG_STATE_HOME/sdlc/hostx/acme" ] && echo kept || echo moved)" "kept" \
  "migration: a <host>/<owner> directory without repo.yml is not moved"

# A move that fails leaves no empty <host>/<owner> directory behind.
migrate_case migrate-mv-fails
mkdir -p "$CASE/fakebin"
printf '#!/bin/sh\nexit 1\n' >"$CASE/fakebin/mv"
chmod +x "$CASE/fakebin/mv"
PATH="$CASE/fakebin:$PATH" "$PERSIST" --mode list h.example/o/r >/dev/null 2>"$CASE/err" </dev/null
check "$?" "1" "migration: a failed move exits 1"
check "$([ -e "$XDG_STATE_HOME/sdlc/h.example" ] && echo left || echo removed)" "removed" \
  "migration: a failed move leaves no empty <host> directory"
check "$([ -e "$XDG_STATE_HOME/sdlc/o/r/pr7/round0/records" ] && echo kept || echo moved)" "kept" \
  "migration: a failed move leaves the old state where it was"

# A move leaves an old <owner> directory that still holds another
# repository's state in place, and says nothing about it.
migrate_case migrate-owner-kept
mkdir -p "$XDG_STATE_HOME/sdlc/o/other/pr3"
"$PERSIST" --mode list h.example/o/r >/dev/null 2>"$CASE/err" </dev/null
check "$?" "0" "migration: a move beside another repository of the owner succeeds"
check "$([ -d "$XDG_STATE_HOME/sdlc/o/other/pr3" ] && echo kept || echo removed)" "kept" \
  "migration: the old <owner> directory holding another repository is kept"
check "$(cat "$CASE/err")" "" "migration: keeping a non-empty <owner> directory reports nothing"

# An empty old <owner> directory that cannot be removed is reported, and
# the move it followed stands.
migrate_case migrate-rmdir-fails
mkdir -p "$CASE/fakebin"
printf '#!/bin/sh\nexit 1\n' >"$CASE/fakebin/rmdir"
chmod +x "$CASE/fakebin/rmdir"
PATH="$CASE/fakebin:$PATH" "$PERSIST" --mode list h.example/o/r >/dev/null 2>"$CASE/err" </dev/null
check "$?" "0" "migration: a failed removal of the empty <owner> directory does not fail the move"
check_contains "$(cat "$CASE/err")" "could not remove the empty directory $XDG_STATE_HOME/sdlc/o" \
  "migration: a failed removal of the empty <owner> directory is reported"
check "$(cat "$XDG_STATE_HOME/sdlc/h.example/o/r/repo.yml" 2>/dev/null)" "$REPO_YML" \
  "migration: the move a failed removal followed gets repo.yml"

# --- list's repository operand -------------------------------------------

# list_case <name>: a state root holding PR 7's state for the current
# repository, gh.example/acme/r, PR 9's for acme/other, and PRs 8, 9 and
# 10 for elsewhere/r on that host, a checkout whose origin names the
# current repository, and a stub gh that reports the current repository
# and records each call.
list_case() {
  new_case "$1"
  for at in acme/r/pr7 acme/other/pr9 elsewhere/r/pr10 elsewhere/r/pr9 elsewhere/r/pr8; do
    mkdir -p "$XDG_STATE_HOME/sdlc/gh.example/$at"
  done
  mkdir -p "$CASE/bin"
  printf '#!/bin/sh\necho "$*" >>"%s/calls"\necho https://gh.example/acme/r\n' "$CASE" >"$CASE/bin/gh"
  chmod +x "$CASE/bin/gh"
  git init -q "$CASE/repo"
  git -C "$CASE/repo" remote add origin https://gh.example/acme/r
}

# list <operand...>: runs --mode list from a checkout of the current
# repository with the stub gh on PATH, leaving stdout in OUT and the gh
# calls in CALLS.
list() {
  OUT=$(cd "$CASE/repo" && PATH="$CASE/bin:$PATH" "$PERSIST" --mode list "$@" 2>"$CASE/err" </dev/null)
  RC=$?
  ERR=$(cat "$CASE/err")
  CALLS=$(cat "$CASE/calls" 2>/dev/null)
}

list_case list-current
list
check "$RC:$OUT" "0:gh.example/acme/r#7" "list: no operand lists the current repository, each PR as its --pr reference"
check "$CALLS" "repo view https://gh.example/acme/r --json url --jq .url" \
  "list: the current repository comes from gh repo view of origin's URL"

list_case list-repo
list other
check "$OUT" "gh.example/acme/other#9" "list: <repo> is under the current repository's owner, on its host"

list_case list-owner-repo
list elsewhere/r
check "$OUT" "gh.example/elsewhere/r#8
gh.example/elsewhere/r#9
gh.example/elsewhere/r#10" "list: <owner>/<repo> is on the current repository's host, in ascending PR order"

list_case list-host-owner-repo
list gh.example/elsewhere/r
check "$OUT:$CALLS" "gh.example/elsewhere/r#8
gh.example/elsewhere/r#9
gh.example/elsewhere/r#10:" "list: <host>/<owner>/<repo> needs no gh call"

list_case list-url
list https://gh.example/elsewhere/r/
check "$OUT:$CALLS" "gh.example/elsewhere/r#8
gh.example/elsewhere/r#9
gh.example/elsewhere/r#10:" "list: a repository URL is the same as <host>/<owner>/<repo>"

list_case list-bad
for bad in 'a/b/c/d' '/r' 'o//r' 'http://gh.example/o/r' 'https://gh.example/o'; do
  list "$bad"
  check "$RC" "2" "list: \`$bad\` is refused"
done
# Each refusal is chosen by github-ref's reason line: `shape` gets the
# operand's form, and `part|<kind>|<value>` names the refused part and its
# value, a part a shorter form takes from the checkout's repository
# included, and the operand as given.
R101=rrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrr
FORMS="--mode list takes ((<host>/)<owner>/)<repo> or https://<host>/<owner>/<repo>:"
# part <flag> <kind> <value> <operand>: the refusal naming a refused part.
part() {
  printf "%s names a repository whose %s github-ref refuses, '%s': %s" "$1" "$2" "$3" "$4"
}
for case in "gh.example/o/r/|$FORMS gh.example/o/r/" "o/r/|$FORMS o/r/" "r/|$FORMS r/" \
  "https://gh.example/o/r//|$FORMS https://gh.example/o/r//" \
  "o/r+s|$(part '--mode list' repo r+s o/r+s)" "r+s|$(part '--mode list' repo r+s r+s)" \
  "gh.example/o/..|$(part '--mode list' repo .. gh.example/o/..)" \
  "https://gh.example/o/r+s/|$(part '--mode list' repo r+s https://gh.example/o/r+s/)" \
  "gh.example/o/$R101+|$(part '--mode list' repo "$R101+" "gh.example/o/$R101+")" \
  "gh.example/-o/r|$(part '--mode list' owner -o gh.example/-o/r)" \
  "o_p_q/r|$(part '--mode list' owner o_p_q o_p_q/r)" "-r/x|unknown argument: -r/x" \
  "gh.example/o/$R101|$(part '--mode list' repo "$R101" "gh.example/o/$R101")" \
  "gh..example/o/r|$(part '--mode list' host gh..example gh..example/o/r)" \
  "h.example/h/r+s|$(part '--mode list' repo r+s h.example/h/r+s)" \
  "a.b/./r|$(part '--mode list' owner . a.b/./r)"; do
  list "${case%%|*}"
  check "$RC:$ERR" "2:sdlc-agent-result-persist: ${case#*|}" "list: \`${case%%|*}\` is refused naming what it names"
done
# The checkout's repository with a refused part, named or filled in.
printf '#!/bin/sh\necho "$*" >>"%s/calls"\necho https://gh.example/ac+me/r\n' "$CASE" >"$CASE/bin/gh"
list
check "$RC:$ERR" "1:sdlc-agent-result-persist: github-ref refuses 'ac+me' in the current repository, https://gh.example/ac+me/r" \
  "list: no operand beside a refused origin names the origin's URL and its refused part"
for case in "other|$(part '--mode list' owner ac+me other)" "o/r+s|$(part '--mode list' repo r+s o/r+s)"; do
  list "${case%%|*}"
  check "$RC:$ERR" "2:sdlc-agent-result-persist: ${case#*|}" "list: \`${case%%|*}\` beside a refused origin names what it names"
done
(cd "$CASE/repo" && PATH="$CASE/bin:$PATH" "$PERSIST" --pr 'other#7' --mode delete >/dev/null 2>"$CASE/err" </dev/null)
check "$?:$(cat "$CASE/err")" "2:sdlc-agent-result-persist: $(part --pr owner ac+me other#7)" \
  "--pr \`other#7\` beside a refused origin names the refused part it takes from origin"
printf '#!/bin/sh\necho "$*" >>"%s/calls"\necho https://gh.example/acme/r\n' "$CASE" >"$CASE/bin/gh"
PR_FORM="--pr takes <n>, #<n>, <repo>#<n>, <owner>/<repo>#<n>, <host>/<owner>/<repo>#<n> or https://<host>/<owner>/<repo>/pull/<n>:"
for case in "h.example/o/r+s#7|$(part --pr repo r+s h.example/o/r+s#7)" \
  "h.example/-o/r#7|$(part --pr owner -o h.example/-o/r#7)" \
  "h.example/o/r//#7|$PR_FORM h.example/o/r//#7" "https://h.example/o/r/issues/7|$PR_FORM https://h.example/o/r/issues/7" \
  "https://h.example/o/r+s#7|$(part --pr repo r+s https://h.example/o/r+s#7)" \
  "o/r+s#7|$(part --pr repo r+s o/r+s#7)" "h.example/o/r+s/#7|$(part --pr repo r+s h.example/o/r+s/#7)" \
  "h.example/../r#7|$(part --pr owner .. h.example/../r#7)"; do
  (cd "$CASE/repo" && PATH="$CASE/bin:$PATH" "$PERSIST" --pr "${case%%|*}" --mode delete >/dev/null 2>"$CASE/err" </dev/null)
  check "$?:$(cat "$CASE/err")" "2:sdlc-agent-result-persist: ${case#*|}" "--pr \`${case%%|*}\` is refused naming what it names"
done
list one two
check "$RC" "2" "list: two repositories are refused"
check_contains "$ERR" "--mode list takes at most one repository" "list: two repositories say so"

list_case list-pr-refused
list --pr 'gh.example/acme/r#7'
check "$RC" "2" "list: --pr is refused"

list_case list-gh-fails
printf '#!/bin/sh\necho "gh: no remote" >&2\nexit 1\n' >"$CASE/bin/gh"
list r
check "$RC" "1" "list: a current repository gh cannot resolve exits 1"
check_contains "$ERR" "github-ref resolves no repository from the checkout's origin remote" "list: the refusal names the lookup"

# --- sdlc-orchestrate-analysis's PR ----------------------------------------

# Every form of the PR reaches the same state: the script resolves it with
# pr-view --ref, stubbed here to resolve every form to h.example/o/r#7.
for given in 7 '#7' 'https://h.example/o/r/pull/7'; do
  new_case "analysis-$(printf '%s' "$given" | tr -c 'A-Za-z0-9' '_')"
  mkdir -p "$CASE/bin" "$XDG_STATE_HOME/sdlc/h.example/o/r/pr7/round1"
  printf 'anchor 2026-01-01T00:00:00Z abc\n' >"$XDG_STATE_HOME/sdlc/h.example/o/r/pr7/round1/log"
  printf '#!/bin/sh\necho "pr-view $*" >>"%s/calls"\necho "h.example/o/r#7"\n' "$CASE" >"$CASE/bin/pr-view"
  printf '#!/bin/sh\necho "gh $*" >>"%s/calls"\nexit 1\n' "$CASE" >"$CASE/bin/gh"
  link_persist "$CASE/bin"
  chmod +x "$CASE/bin/pr-view" "$CASE/bin/gh"
  OUT=$(PATH="$CASE/bin:$PATH" "$TEST_DIR/../bin/sdlc-orchestrate-analysis" "$given" 2>"$CASE/err" </dev/null)
  check "$?" "0" "analysis $given: exit 0"
  check "$(sed -n 1p "$CASE/calls")" "pr-view $given --ref" "analysis $given: resolves the PR once with pr-view --ref"
  check_contains "$OUT" "| 1 | code-and-instruction-markdown | whole round | 2026-01-01T00:00:00Z |" \
    "analysis $given: reports the canonical reference's round, with its type"
  check_contains "$(cat "$CASE/calls")" "gh api --hostname h.example repos/o/r/pulls/7" \
    "analysis $given: reads the timeline on the reference's host and repository"
  check "$(cat "$CASE/err")" "" "analysis $given: the sources it finds missing cost no line on stderr"
done

# A timeline carrying a fixer brief: the report names it as one, and
# lists each finding it rules on under the lead its ruling's kind takes.
new_case analysis-fixer-brief
mkdir -p "$CASE/bin" "$XDG_STATE_HOME/sdlc/h.example/o/r/pr7/round1"
printf 'anchor 2026-01-01T00:00:00Z abc\n' >"$XDG_STATE_HOME/sdlc/h.example/o/r/pr7/round1/log"
printf '#!/bin/sh\necho "h.example/o/r#7"\n' >"$CASE/bin/pr-view"
printf '[{"event": "commented", "created_at": "2026-01-01T00:05:00Z", "body": "%s"}]\n' \
  '<!-- sdlc:fixer-brief -->\nFindings to address:\n- T1: the defect — in scope\n- T2: the decision — in scope: the issue says to do X\n- T3: the question — settled, no fix: the repo says it is so\n- T4: the aside — outside the issue; dropped: no issue asks for it\n- T5: the neighbour — outside the issue; resolved by outside-criteria-finding: fix-in-pr\n- T6: the gap — in scope (purpose): \"I want the demo to keep working.\"\n- T7: the earlier decision — in scope: \"A failed read reaches no caller.\"\n- T8: the break — fix (regression): the demo starts\n- T9: the need — fix (purpose): \"I want the demo to keep working.\"\n- T10: the rule — fix (settled): \"Every reply is signed.\"; sign it in the helper\n- T11: the text — no fix (settled): \"The banner reads Beta.\"\n- T12: the outsider — fix\n  (config): outside-criteria-finding=fix-in-pr\n- T13: the choice — no fix (human): keep it? → yes' \
  >"$CASE/timeline.json"
cat >"$CASE/bin/gh" <<STUB
#!/usr/bin/env bash
expr=
prev=
for a in "\$@"; do
  [ "\$prev" = --jq ] && expr=\$a
  prev=\$a
done
case "\$*" in
  *pulls/7*) echo https://h.example/o/r/pull/7 ;;
  *timeline*) jq -r "\$expr" "$CASE/timeline.json" ;;
  *) exit 1 ;;
esac
STUB
link_persist "$CASE/bin"
chmod +x "$CASE/bin/pr-view" "$CASE/bin/gh"
OUT=$(PATH="$CASE/bin:$PATH" "$TEST_DIR/../bin/sdlc-orchestrate-analysis" 7 2>"$CASE/err" </dev/null)
check "$?" "0" "analysis: a timeline with a fixer brief exits 0"
check_contains "$OUT" "| fixer brief posted |" "analysis: the brief's timeline row names it a fixer brief"
check_contains "$OUT" "Accepted into the fixer brief posted 2026-01-01T00:05:00Z:" \
  "analysis: the brief's finding is listed as a ruling"
check_contains "$OUT" "Settled by the repo with a fix, per the fixer brief posted 2026-01-01T00:05:00Z:" \
  "analysis: a finding ruled in scope on a settling sentence is listed as settled by the repo"
check "$(printf '%s\n' "$OUT" | grep -c 'Settled by the repo with a fix')" "3" \
  "analysis: a settling sentence opening with a quotation mark is still settled by the repo, in either wording, and a purpose ruling is not"
check "$(printf '%s\n' "$OUT" | grep -c "In scope because the issue's purpose needs the fix, per the fixer brief posted 2026-01-01T00:05:00Z:")" "2" \
  "analysis: only the findings ruled on a purpose, in either wording, name the purpose as their basis"
check "$(printf '%s\n' "$OUT" | grep -c "Settled by the repo with no fix, per the fixer brief posted 2026-01-01T00:05:00Z:")" "2" \
  "analysis: a finding settled with no fix is listed as settled by the repo with no fix, in either wording"
check_contains "$OUT" "Dropped on a scope ruling in the fixer brief posted 2026-01-01T00:05:00Z:" \
  "analysis: a finding an earlier brief dropped on a scope ruling keeps its lead"
check "$(printf '%s\n' "$OUT" | grep -c "Resolved by a standing ruling, per the fixer brief posted 2026-01-01T00:05:00Z:")" "2" \
  "analysis: a finding a standing ruling resolved is listed as resolved by it, in either wording, its ending wrapped or not"
check_contains "$OUT" "Fixed as a regression the PR introduces, per the fixer brief posted 2026-01-01T00:05:00Z:" \
  "analysis: a finding ruled a fix at the regression step is listed as a regression"
check_contains "$OUT" "Put to the human, per the fixer brief posted 2026-01-01T00:05:00Z:" \
  "analysis: a finding the human ruled with no fix is listed as put to the human"

# A documentation round after a code round: each round's rows name its type.
new_case analysis-round-types
mkdir -p "$CASE/bin" "$XDG_STATE_HOME/sdlc/h.example/o/r/pr7/round1" "$XDG_STATE_HOME/sdlc/h.example/o/r/pr7/round2"
printf 'anchor 2026-01-01T00:00:00Z abc code-and-instruction-markdown\n' \
  >"$XDG_STATE_HOME/sdlc/h.example/o/r/pr7/round1/log"
printf 'anchor 2026-01-02T00:00:00Z def documentation\nspawn list generate 2026-01-02T00:01:00Z theorem-generator default default\nspawn list assess 2026-01-02T00:05:00Z theorem-assessor default default\n' \
  >"$XDG_STATE_HOME/sdlc/h.example/o/r/pr7/round2/log"
printf '#!/bin/sh\necho "h.example/o/r#7"\n' >"$CASE/bin/pr-view"
printf '#!/bin/sh\nexit 1\n' >"$CASE/bin/gh"
link_persist "$CASE/bin"
chmod +x "$CASE/bin/pr-view" "$CASE/bin/gh"
OUT=$(PATH="$CASE/bin:$PATH" "$TEST_DIR/../bin/sdlc-orchestrate-analysis" 7 2>"$CASE/err" </dev/null)
check "$?" "0" "analysis: rounds of both types exit 0"
check_contains "$OUT" "| 1 | code-and-instruction-markdown | whole round |" "analysis: the code round's row names its type"
check_contains "$OUT" "| 2 | documentation | whole round |" "analysis: the documentation round's row names its type"
check_contains "$OUT" "| 2 | documentation | generator |" "analysis: a stage row names its round's type"
check_contains "$OUT" "| 2 | documentation | assessor | 2026-01-02T00:05:00Z |" \
  "analysis: the assess stage is a phase of its own"

# The seed's and each round's generate-stage spawn records: the report
# names every generator's tier, round 0 included, and no review round 0.
new_case analysis-generator-tiers
mkdir -p "$CASE/bin" "$XDG_STATE_HOME/sdlc/h.example/o/r/pr7/round0" "$XDG_STATE_HOME/sdlc/h.example/o/r/pr7/round1"
printf 'spawn list generate 2026-01-01T00:00:00Z theorem-generator default low\n' \
  >"$XDG_STATE_HOME/sdlc/h.example/o/r/pr7/round0/log"
printf 'anchor 2026-01-02T00:00:00Z abc code-and-instruction-markdown\nspawn list generate 2026-01-02T00:01:00Z theorem-generator default medium\n' \
  >"$XDG_STATE_HOME/sdlc/h.example/o/r/pr7/round1/log"
printf '#!/bin/sh\necho "h.example/o/r#7"\n' >"$CASE/bin/pr-view"
printf '#!/bin/sh\nexit 1\n' >"$CASE/bin/gh"
link_persist "$CASE/bin"
chmod +x "$CASE/bin/pr-view" "$CASE/bin/gh"
OUT=$(PATH="$CASE/bin:$PATH" "$TEST_DIR/../bin/sdlc-orchestrate-analysis" 7 2>"$CASE/err" </dev/null)
check "$?" "0" "analysis: generator tiers exit 0"
check_contains "$OUT" "| 0 (seed) | 2026-01-01T00:00:00Z | theorem-generator | low |" \
  "analysis: the seed's tier is read from round 0's spawn record"
check_contains "$OUT" "| 1 | 2026-01-02T00:01:00Z | theorem-generator | medium |" \
  "analysis: a review round's tier is read from its spawn record"
check "$(printf '%s\n' "$OUT" | grep -c '^| 0 | ')" "0" "analysis: round 0 gets no review-round row"

# A seed the config settled by recommendation: round 0's log carries the
# seed-review record, and every seed ruling is worded as applied under
# config, quoting that record, never as a human's reply.
new_case analysis-seed-review
mkdir -p "$CASE/bin" "$XDG_STATE_HOME/sdlc/h.example/o/r/pr7/round0"
printf 'spawn list generate 2026-01-01T00:00:00Z theorem-generator default low\nseed-review 2026-01-01T00:10:00Z accept-recommended\n' \
  >"$XDG_STATE_HOME/sdlc/h.example/o/r/pr7/round0/log"
printf '%s\n' 'T1
claim: the accepted claim
issues: #1
settle-mode: semantic
pointers: a.md

T2
claim: the rejected claim
issues: #1
settle-mode: semantic
pointers: b.md
state: retired
state-detail: assessor-rejected
settled-at: abc

T3
claim: the added claim
issues: #1
settle-mode: semantic
pointers: c.md
minted-by: assessor' >"$XDG_STATE_HOME/sdlc/h.example/o/r/pr7/round0/records"
printf '#!/bin/sh\necho "h.example/o/r#7"\n' >"$CASE/bin/pr-view"
printf '#!/bin/sh\nexit 1\n' >"$CASE/bin/gh"
link_persist "$CASE/bin"
chmod +x "$CASE/bin/pr-view" "$CASE/bin/gh"
OUT=$(PATH="$CASE/bin:$PATH" "$TEST_DIR/../bin/sdlc-orchestrate-analysis" 7 2>"$CASE/err" </dev/null)
check "$?" "0" "analysis: a seed settled by recommendation exits 0"
check_contains "$OUT" "### The round-0 seed, applied by recommendation under config" \
  "analysis: the seed's rulings are listed as applied by recommendation under config"
check_contains "$OUT" "**Resolution.** Accepted at the seed by recommendation, applied under config. Round 0's log:

> seed-review 2026-01-01T00:10:00Z accept-recommended" "analysis: an accepted seed theorem quotes the seed-review record"
check_contains "$OUT" "**Resolution.** Rejected at the seed by recommendation, applied under config. Round 0's log, and its record:

> seed-review 2026-01-01T00:10:00Z accept-recommended
> state-detail: assessor-rejected" "analysis: a rejected seed theorem quotes the record and its retirement"
check_contains "$OUT" "**Resolution.** Minted at the seed by recommendation, applied under config. Round 0's log, and its record:

> seed-review 2026-01-01T00:10:00Z accept-recommended
> minted-by: assessor" "analysis: a seed theorem the assessment minted quotes the record and its minted-by"
check "$(printf '%s\n' "$OUT" | grep -c "human's reply")" "0" "analysis: no seed ruling is worded as the human's reply"
check "$(printf '%s\n' "$OUT" | grep -c 'the seed ruling')" "0" "analysis: no wait on the human is named the seed ruling"

# Without the record, the same seed is listed under no config heading.
new_case analysis-seed-no-review
mkdir -p "$CASE/bin" "$XDG_STATE_HOME/sdlc/h.example/o/r/pr7/round0"
printf 'spawn list generate 2026-01-01T00:00:00Z theorem-generator default low\n' \
  >"$XDG_STATE_HOME/sdlc/h.example/o/r/pr7/round0/log"
printf 'T1\nclaim: the accepted claim\nissues: #1\nsettle-mode: semantic\npointers: a.md\n' \
  >"$XDG_STATE_HOME/sdlc/h.example/o/r/pr7/round0/records"
printf '#!/bin/sh\necho "h.example/o/r#7"\n' >"$CASE/bin/pr-view"
printf '#!/bin/sh\nexit 1\n' >"$CASE/bin/gh"
link_persist "$CASE/bin"
chmod +x "$CASE/bin/pr-view" "$CASE/bin/gh"
OUT=$(PATH="$CASE/bin:$PATH" "$TEST_DIR/../bin/sdlc-orchestrate-analysis" 7 2>"$CASE/err" </dev/null)
check "$?" "0" "analysis: a seed with no seed-review record exits 0"
check "$(printf '%s\n' "$OUT" | grep -c 'by recommendation')" "0" \
  "analysis: a seed with no seed-review record is not worded as applied by recommendation"

# A reviewer spawned before the developer ran on its seed brief: its span
# is other agent work, and review rounds hold only the reviewer spawned
# after the developer.
new_case analysis-seed-reviewer-span
mkdir -p "$CASE/bin" "$XDG_STATE_HOME/sdlc/h.example/o/r/pr7/round1"
printf 'anchor 2026-01-01T00:22:00Z abc code-and-instruction-markdown\nenter T1 disprove 2026-01-01T00:23:00Z D %s\n' \
  "$CASE/sess/subagents/agent-D.jsonl" >"$XDG_STATE_HOME/sdlc/h.example/o/r/pr7/round1/log"
printf '%s\n' \
  '{"type":"user","timestamp":"2026-01-01T00:00:00.000Z","origin":{"kind":"human"},"message":{"content":"<command-name>/sdlc:orchestrate</command-name>"}}' \
  '{"type":"assistant","timestamp":"2026-01-01T00:01:00.000Z","message":{"content":[{"type":"tool_use","name":"Agent","id":"tu1","input":{"subagent_type":"sdlc:theorem-based-pr-reviewer","description":"seed"}}]}}' \
  '{"type":"user","timestamp":"2026-01-01T00:11:00.000Z","toolUseResult":{"agentId":"r1","status":"completed"},"message":{"content":[{"tool_use_id":"tu1"}]}}' \
  '{"type":"assistant","timestamp":"2026-01-01T00:12:00.000Z","message":{"content":[{"type":"tool_use","name":"Agent","id":"tu2","input":{"subagent_type":"sdlc:issue-developer","description":"develop"}}]}}' \
  '{"type":"user","timestamp":"2026-01-01T00:20:00.000Z","toolUseResult":{"agentId":"d1","status":"completed"},"message":{"content":[{"tool_use_id":"tu2"}]}}' \
  '{"type":"assistant","timestamp":"2026-01-01T00:21:00.000Z","message":{"content":[{"type":"tool_use","name":"Agent","id":"tu3","input":{"subagent_type":"sdlc:theorem-based-pr-reviewer","description":"review"}}]}}' \
  '{"type":"user","timestamp":"2026-01-01T00:26:00.000Z","toolUseResult":{"agentId":"r2","status":"completed"},"message":{"content":[{"tool_use_id":"tu3"}]}}' \
  >"$CASE/sess.jsonl"
printf '#!/bin/sh\necho "h.example/o/r#7"\n' >"$CASE/bin/pr-view"
printf '#!/bin/sh\nexit 1\n' >"$CASE/bin/gh"
link_persist "$CASE/bin"
chmod +x "$CASE/bin/pr-view" "$CASE/bin/gh"
OUT=$(PATH="$CASE/bin:$PATH" "$TEST_DIR/../bin/sdlc-orchestrate-analysis" 7 2>"$CASE/err" </dev/null)
check "$?" "0" "analysis: a transcript with a seed reviewer exits 0"
check_contains "$OUT" "| review rounds | 5m00s |" "analysis: review rounds hold only the reviewer spawned after the developer"
check_contains "$OUT" "| other agent work | 18m00s |" "analysis: the seed reviewer's span is other agent work"

# --- the seed-review record -------------------------------------------------

new_case seed-review-record
seed_round 0 "$SEED"
persist --mode seed-review --round 0 --value accept-recommended
check "$RC" "0" "seed-review: the record is written at round 0"
check "$(awk '{ print $1, $3 }' "$XDG_STATE_HOME/sdlc/h.example/o/r/pr7/round0/log")" "seed-review accept-recommended" \
  "seed-review: round 0's log carries the record and its value"
check "$(awk '$1 == "seed-review" { print ($2 ~ /^[0-9][0-9-]*T[0-9:]*Z$/) }' \
  "$XDG_STATE_HOME/sdlc/h.example/o/r/pr7/round0/log")" "1" "seed-review: the record carries its instant"

new_case seed-review-refusals
persist --mode seed-review --round 1 --value accept-recommended
check "$RC" "2" "seed-review: a round other than 0 is refused"
check_contains "$ERR" "accepted only at --round 0: 1" "seed-review: the refusal names the round"
check "$(ls "$XDG_STATE_HOME/sdlc/h.example/o/r/pr7" 2>/dev/null)" "" "seed-review: a refused call creates no round"
persist --mode seed-review --round 0
check "$RC" "2" "seed-review: a call with no --value is refused"
check_contains "$ERR" "--value is required in --mode seed-review" "seed-review: the refusal names the missing --value"
persist --mode seed-review --round 0 --value accept-as-emitted
check "$RC" "2" "seed-review: a value other than accept-recommended is refused"
check_contains "$ERR" "--value must be accept-recommended in --mode seed-review: accept-as-emitted" \
  "seed-review: the refusal names the value"
check "$(ls "$XDG_STATE_HOME/sdlc/h.example/o/r/pr7" 2>/dev/null)" "" "seed-review: a refused value writes nothing"
persist --mode spawn --round 0 --theorem list --stage generate --agent theorem-generator --model default --effort low \
  --value accept-recommended
check "$RC" "2" "seed-review: --value is refused in another mode"
check_contains "$ERR" "--value is not accepted in --mode spawn" "seed-review: the refusal names the mode"

new_case operand-other-mode
"$PERSIST" --mode delete --pr 'h.example/o/r#7' h.example/o/r >/dev/null 2>"$CASE/err" </dev/null
check "$?" "2" "refusal: a mode other than list takes no repository operand"

# --- sdlc-decision -----------------------------------------------------------
# A record is written into the case's directory, beside a file its `file:`
# evidence quotes; DECISIONS_REL is PR 7's record directory, relative to
# $XDG_STATE_HOME.

DECISION="$TEST_DIR/../bin/sdlc-decision"
DECISIONS_REL=sdlc/h.example/o/r/pr7/decisions

# decision_case <name>: starts a case whose evidence.txt holds "quoted
# line" on line 2, the line record's default evidence names.
decision_case() {
  new_case "$1"
  printf 'first line\nthe quoted line\nthird line\n' >"$CASE/evidence.txt"
}

# decision <args...>: runs the script, leaving the exit status in RC,
# stdout in OUT and stderr in ERR.
decision() {
  OUT=$("$DECISION" "$@" 2>"$CASE/err" </dev/null)
  RC=$?
  ERR=$(cat "$CASE/err")
}

# record <class> [<problem>] [<evidence of P1.1>] [<cost of P1.1>] [<recommendation>]
# [<existing pattern>] [<purpose of P1.1>] [<purpose of P1.2>]: writes a
# one-problem record to $CASE/record.yml. An argument given as the empty
# string leaves its slot empty, and a purpose given so leaves the slot out;
# `-` leaves the default, `holds` for a purpose.
record() {
  local class=$1 problem=${2--} evidence=${3--} cost=${4--} rec=${5--} pattern=${6--}
  local purpose1=${7--} purpose2=${8--}
  [ "$problem" != - ] || problem='The finding lies outside the criteria.'
  [ "$evidence" != - ] || evidence="[{file: \"$CASE/evidence.txt:2\", quote: quoted line}]"
  [ "$cost" != - ] || cost=none
  [ "$rec" != - ] || rec=P1.1
  [ "$pattern" != - ] || pattern="$CASE/evidence.txt:2"
  [ "$purpose1" != - ] || purpose1=holds
  [ "$purpose2" != - ] || purpose2=holds
  [ -z "$purpose1" ] || purpose1="
        purpose: $purpose1"
  [ -z "$purpose2" ] || purpose2="
        purpose: $purpose2"
  cat >"$CASE/record.yml" <<EOF
problems:
  - class: $class
    problem: "$problem"
    existing-pattern: "$pattern"
    options:
      - does: Fix it in this PR.
        evidence: $evidence
        cost: "$cost"$purpose1
      - does: File a follow-up issue.
        evidence:
          - command: "touch $CASE/ran"
            output: ""
        cost: Read the follow-up later.$purpose2
    recommendation: "$rec"
    why: The fix is small.
EOF
}

decision_case decision-ask
record design-gap
decision ask --format text --detail detailed --pr 'h.example/o/r#7' "$CASE/record.yml"
check "$RC" "0" "decision ask: a sound record exits 0"
check_contains "$OUT" "Decision 1

P1 (design-gap)
Problem: The finding lies outside the criteria.
Existing pattern: $CASE/evidence.txt:2
Options:
  P1.1 (purpose: holds) Fix it in this PR.
    Evidence: $CASE/evidence.txt:2: \"quoted line\"
    Cost to you: none
  P1.2 (purpose: holds) File a follow-up issue.
    Evidence: \`touch $CASE/ran\`, which printed:
      (nothing)
    Cost to you: Read the follow-up later.
Recommendation: P1.1
Why: The fix is small." "decision ask: prints the problem, the existing pattern, each option with its evidence and cost, and the pick"
check "$([ -e "$CASE/ran" ] && echo ran || echo not-run)" "not-run" "decision ask: a command: evidence is never run"
check "$([ -f "$XDG_STATE_HOME/$DECISIONS_REL/1/record.yml" ] && echo stored || echo none)" "stored" \
  "decision ask: a PR's record is stored under pr<n>/decisions/"
check "$(sed -n 2p "$XDG_STATE_HOME/$DECISIONS_REL/1/log")" "problem P1 design-gap P1.1 2" \
  "decision ask: the log records the problem's class, recommendation and option count"
decision ask --format text --detail detailed --pr 'h.example/o/r#7' "$CASE/record.yml"
check_contains "$OUT" "Decision 2" "decision ask: the next record takes the next number"

decision_case decision-issue
record design-gap
decision ask --format text --detail detailed --issue 'h.example/o/r#9' "$CASE/record.yml"
check "$RC" "0" "decision ask --issue: exits 0"
check "$([ -f "$XDG_STATE_HOME/sdlc/h.example/o/r/issue9/decisions/1/record.yml" ] && echo stored || echo none)" "stored" \
  "decision ask --issue: an issue's record is stored under issue<n>/decisions/"
for bad in 'h.example/o/r#' 'https://h.example/o/r/pull/9'; do
  decision ask --format text --detail detailed --issue "$bad" "$CASE/record.yml"
  check "$RC" "2" "decision ask --issue: \`$bad\` is refused"
  check_contains "$ERR" "\`$bad\` is not an issue reference" "decision ask --issue: the refusal of \`$bad\` names the reference"
done
decision ask --format text --detail detailed --pr 'https://h.example/o/r/issues/7' "$CASE/record.yml"
check_contains "$RC:$ERR" "2:" "decision ask --pr: an issue URL is refused"
check_contains "$ERR" "is not a PR reference" "decision ask --pr: the refusal calls it no PR reference"
# A short form, run from a checkout of h.example/o/r, keys the record set
# of the reference it resolves to.
origin_checkout
OUT=$(cd "$CASE/repo" && PATH="$CASE/origin-bin:$PATH" "$DECISION" print --issue 9 2>"$CASE/err" </dev/null)
check "$?" "0" "decision print --issue 9: exits 0 from a checkout of h.example/o/r"
check_contains "$OUT" "$XDG_STATE_HOME/sdlc/h.example/o/r/issue9/decisions/1/record.yml" \
  "decision print --issue 9: reads the records of h.example/o/r#9"

# refused <name> <slot message> <record args...>: a record ask refuses,
# naming the slot, with nothing stored.
refused() {
  local name=$1 slot=$2
  shift 2
  decision_case "decision-refuse-$name"
  record "$@"
  decision ask --format text --detail detailed --pr 'h.example/o/r#7' "$CASE/record.yml"
  check "$RC" "3" "decision ask: refuses $name"
  check_contains "$ERR" "$slot" "decision ask: the refusal of $name names the slot"
  check "$([ -e "$XDG_STATE_HOME/$DECISIONS_REL" ] && echo stored || echo none)" "none" \
    "decision ask: a refused $name stores nothing"
}
refused "an empty problem statement" "P1 problem: is empty" design-gap ''
refused "an option with no evidence" "P1.1 evidence: is missing" design-gap - '[]'
refused "an option with no cost" "P1.1 cost: is missing" design-gap - - ''
refused "a recommendation naming no option" "P1 recommendation: names no option of P1" design-gap - - - 'the first'
refused "a recommendation naming two options" "P1 recommendation: names more than one option: P1.1, P1.2" \
  design-gap - - - 'P1.1 or P1.2'
refused "a recommendation with a condition" "P1 recommendation: is one option id with nothing attached" \
  design-gap - - - 'P1.1 unless the cap is near'
refused "a class outside the class list" "P1 class: is outside the class list: scope-question" scope-question
refused "a design gap with no existing pattern" "P1 existing-pattern: is empty" design-gap - - - - ''
for class in design-gap outside-criteria-finding loop-cap-reached; do
  refused "a $class option with no purpose" "P1.2 purpose: is missing; a $class option carries holds, unmet or not-applicable" \
    "$class" - - - - - - ''
done
refused "a purpose outside its values" 'P1.1 purpose: is not holds, unmet or not-applicable: "met"' \
  design-gap - - - - - met
refused "a recommendation naming an unmet option beside one that holds" \
  "P1 recommendation: names P1.1, whose purpose is unmet, while P1.2 holds" design-gap - - - - - unmet holds

# accepted <name> <record args...>: writes the record the arguments give,
# as record does, and checks that ask stores it with no error, leaving
# ask's stdout in OUT.
accepted() {
  local name=$1
  shift
  decision_case "decision-accept-$name"
  record "$@"
  decision ask --format text --detail detailed --pr 'h.example/o/r#7' "$CASE/record.yml"
  check "$RC:$ERR" "0:" "decision ask: accepts $name"
}
accepted "an unmet recommendation when no option holds" design-gap - - - - - unmet not-applicable
check_contains "$OUT" "  P1.1 (purpose: unmet) Fix it in this PR.
    Evidence: $CASE/evidence.txt:2: \"quoted line\"
    Cost to you: none
  P1.2 (purpose: not-applicable) File a follow-up issue." "decision ask: prints each option's purpose beside its id"
decision question --pr 'h.example/o/r#7' --decision 1 --detail plain --format markdown
check_contains "$OUT" "- **P1.1** (purpose: unmet) — Fix it in this PR.
  - Cost to you: none
- **P1.2** (purpose: not-applicable) — File a follow-up issue." \
  "decision question: prints each option's purpose beside its id in the Markdown layout too"
accepted "a merge-state problem with no purpose" merge-state - - - - - '' ''
check "$(printf '%s\n' "$OUT" | grep -c '(purpose:')" "0" "decision ask: an option with no purpose prints none"
accepted "an unmet recommendation of another class with no purpose beside it" merge-state - - - - - unmet ''

decision_case decision-pattern-other-class
record merge-state - - - - ''
decision ask --format text --detail detailed --pr 'h.example/o/r#7' "$CASE/record.yml"
check "$RC" "0" "decision ask: a problem of another class needs no existing pattern"
check "$(printf '%s\n' "$OUT" | grep -c '^Existing pattern:')" "0" \
  "decision ask: an empty existing pattern is not printed"
decision_case decision-pattern-other-class-set
record merge-state
decision ask --format text --detail detailed --pr 'h.example/o/r#7' "$CASE/record.yml"
check "$RC:$(printf '%s\n' "$OUT" | grep -c '^Existing pattern:')" "0:0" \
  "decision ask: a problem of another class prints no existing pattern, even one it carries"
QUOTED="$SANDBOX/decision-refuse-a quote not on the named line/evidence.txt"
refused "a quote not on the named line" "P1.1 evidence 1 quote: is not on line 1 of $QUOTED" \
  design-gap - "[{file: \"$QUOTED:1\", quote: quoted line}]"
refused "a file that does not exist" "P1.1 evidence 1 file: $SANDBOX/missing.txt does not exist" \
  design-gap - "[{file: \"$SANDBOX/missing.txt:1\", quote: x}]"

decision_case decision-relative
cat >"$CASE/record.yml" <<EOF
problems:
  - class: unclassified
    problem: A relative path is read against the working tree's top level.
    options:
      - does: Read it.
        evidence: {file: "plugins/sdlc/test/sdlc-test.sh:1", quote: "#!/usr/bin/env bash"}
        cost: none
      - does: Do not.
        evidence: {command: "true", output: ""}
        cost: none
    recommendation: P1.1
    why: It exists.
EOF
OUT=$(cd "$TEST_DIR" && "$DECISION" ask --format text --detail detailed --pr 'h.example/o/r#7' "$CASE/record.yml" 2>&1)
check "$?" "0" "decision ask: a relative file: path is read against the working tree's top level"

decision_case decision-multi
cat >"$CASE/record.yml" <<EOF
problems:
  - class: design-gap
    problem: First.
    existing-pattern: "grep -rn 'first' . found none"
    options:
      - {does: A, evidence: {command: "true", output: ""}, cost: none, purpose: holds}
      - {does: B, evidence: {command: "true", output: ""}, cost: none, purpose: unmet}
      - {does: C, evidence: {command: "true", output: ""}, cost: none, purpose: not-applicable}
    recommendation: P1.3
    why: C.
  - class: unclassified
    problem: Second.
    options:
      - {does: D, evidence: {command: "true", output: ""}, cost: none}
      - {does: E, evidence: {command: "true", output: ""}, cost: none}
    recommendation: P2.1
    why: D.
EOF
decision ask --format text --detail detailed --pr 'h.example/o/r#7' "$CASE/record.yml"
check "$(printf '%s\n' "$OUT" | grep -E '^  P[0-9]+\.[0-9]+ ' | awk '{print $1}' | tr '\n' ' ')" "P1.1 P1.2 P1.3 P2.1 P2.2 " \
  "decision ask: every option of a multi-problem record gets an id of its own"
check_contains "$OUT" "P2 (unclassified)" "decision ask: the second problem is P2"
printf 'P1.3, and P2.2.\n' >"$CASE/reply"
decision answer --pr 'h.example/o/r#7' --decision 1 --pick P1=P1.3 --pick P2=P2.2 --reply-file "$CASE/reply"
check "$RC:$ERR" "0:" "decision answer: a multi-problem record takes a pick per problem"
decision print --pr 'h.example/o/r#7'
check_contains "$OUT" "  P1 design-gap recommended P1.3 picked P1.3
  P2 unclassified recommended P2.1 picked P2.2" "decision print: each problem of a multi-problem record shows its pick"

# The repository's state directory, laid out as sdlc-agent-result-persist
# lays it out: ask writes its repo.yml, so --mode repos lists it, and moves
# old-layout state into it first, so persist runs on after it.
decision_case decision-repo-yml
record design-gap
decision ask --format text --detail detailed --issue 'h.example/o/r#9' "$CASE/record.yml"
check "$(cat "$XDG_STATE_HOME/sdlc/h.example/o/r/repo.yml" 2>/dev/null)" "$REPO_YML" \
  "decision ask: a state directory ask creates gets repo.yml"
check "$("$PERSIST" --mode repos 2>&1 </dev/null)" "repo h.example/o/r h.example/o/r" \
  "decision ask: persist --mode repos lists the directory ask created"

migrate_case decision-migrate
printf 'first line\nthe quoted line\nthird line\n' >"$CASE/evidence.txt"
record design-gap
decision ask --format text --detail detailed --pr 'h.example/o/r#7' "$CASE/record.yml"
check "$RC" "0" "decision ask: exits 0 over old-layout state"
check "$([ -e "$XDG_STATE_HOME/sdlc/o" ] && echo present || echo gone)" "gone" \
  "decision ask: old-layout state is moved before the record is stored"
check "$(cat "$XDG_STATE_HOME/sdlc/h.example/o/r/pr7/round0/records" 2>/dev/null)" "$SEED" \
  "decision ask: the moved state keeps its records"
OUT=$("$PERSIST" --pr 'h.example/o/r#7' --mode print-records 2>&1 </dev/null)
check "$?:$OUT" "0:round 0
$SEED" "decision ask: persist runs on after ask moved old-layout state"

decision_case decision-resolved
record merge-state
decision ask --format text --detail detailed --pr 'h.example/o/r#7' --ruling merge-state=rebase "$CASE/record.yml"
check "$RC:$OUT" "0:Decision 1

P1 resolved by merge-state: rebase" "decision ask: a ruled class prints resolved by <class>: <value> and no question"
check "$(grep '^resolved ' "$XDG_STATE_HOME/$DECISIONS_REL/1/log")" "resolved P1 rebase" \
  "decision ask: the record is stored as resolved by the ruling"
decision ask --format text --detail detailed --pr 'h.example/o/r#7' --ruling merge-state=ask "$CASE/record.yml"
check_contains "$OUT" "Problem: " "decision ask: a ruling of ask resolves nothing"

# The standing rulings sdlc's config defines, each resolving a record
# of its own class.
for ruling in outside-criteria-finding=fix-in-pr recurring-finding-class=fix-class; do
  decision_case "decision-resolved-${ruling%%=*}"
  record "${ruling%%=*}"
  decision ask --format text --detail detailed --pr 'h.example/o/r#7' --ruling "$ruling" "$CASE/record.yml"
  check "$RC:$OUT" "0:Decision 1

P1 resolved by ${ruling%%=*}: ${ruling#*=}" "decision ask: --ruling $ruling resolves a record of its class with no question"
done

decision_case decision-unclassified
record unclassified
decision ask --format text --detail detailed --pr 'h.example/o/r#7' --ruling unclassified=fix --ruling design-gap=fix "$CASE/record.yml"
check "$RC" "0" "decision ask: an unclassified record with rulings exits 0"
check_contains "$OUT" "P1 (unclassified)
Problem: " "decision ask: an unclassified record prints the question whatever the rulings"
check "$(printf '%s\n' "$OUT" | grep -c 'resolved by')" "0" "decision ask: an unclassified record is never resolved"

decision_case decision-ruling-usage
record design-gap
decision ask --format text --detail detailed --pr 'h.example/o/r#7' --ruling scope=fix "$CASE/record.yml"
check "$RC" "2" "decision ask: a ruling for a class outside the class list is a usage error"

decision_case decision-answer
record design-gap
decision ask --format text --detail detailed --pr 'h.example/o/r#7' "$CASE/record.yml"
printf 'P1.2, but file it\nunder the docs epic.\n' >"$CASE/reply"
decision answer --pr 'h.example/o/r#7' --decision 1 --pick P1=P1.3 --reply-file "$CASE/reply"
check "$RC" "3" "decision answer: a pick that is no option of its problem is refused"
check_contains "$ERR" "P1.3 is not an option of P1" "decision answer: the refusal names the pick"
decision answer --pr 'h.example/o/r#7' --decision 1 --pick P1=P1.2 --reply-file "$CASE/reply"
check "$RC" "0" "decision answer: a pick of an option exits 0"
cmp -s "$CASE/reply" "$XDG_STATE_HOME/$DECISIONS_REL/1/reply"
check "$?" "0" "decision answer: the reply is stored verbatim"
decision print --pr 'h.example/o/r#7'
check_contains "$OUT" "  P1 design-gap recommended P1.1 picked P1.2
  reply:
    P1.2, but file it
    under the docs epic." "decision print: shows the pick and the reply"
check_contains "$OUT" "decision 1 asked " "decision print: names the record and when it was asked"
decision answer --pr 'h.example/o/r#7' --decision 1 --pick P1=P1.1 --reply-file "$CASE/reply"
check "$RC" "3" "decision answer: a record already answered is refused"
decision ask --format text --detail detailed --pr 'h.example/o/r#7' "$CASE/record.yml"
printf 'Neither; drop it.\n' >"$CASE/reply"
decision answer --pr 'h.example/o/r#7' --decision 2 --pick P1=none --reply-file "$CASE/reply"
decision print --pr 'h.example/o/r#7'
check_contains "$OUT" "  P1 design-gap recommended P1.1 picked none
  reply:
    Neither; drop it." "decision print: a reply in free text is stored as none, beside the reply"

# An answer whose log write fails names the log, as ask does, and leaves
# the record open.
decision_case decision-answer-log-fails
record design-gap
decision ask --format text --detail detailed --pr 'h.example/o/r#7' "$CASE/record.yml"
mkdir -p "$CASE/fakebin"
cat >"$CASE/fakebin/mv" <<'STUB'
#!/bin/sh
for a in "$@"; do last=$a; done
case $last in */log) exit 1 ;; esac
exec /bin/mv "$@"
STUB
chmod +x "$CASE/fakebin/mv"
printf 'earlier\n' >"$XDG_STATE_HOME/$DECISIONS_REL/1/reply"
printf 'P1.2\n' >"$CASE/reply"
OUT=$(PATH="$CASE/fakebin:$PATH" "$DECISION" answer --pr 'h.example/o/r#7' --decision 1 --pick P1=P1.2 \
  --reply-file "$CASE/reply" 2>"$CASE/err" </dev/null)
check "$?:$OUT" "1:" "decision answer: a failed log write exits 1 and prints no answered line"
check "$(cat "$CASE/err")" "sdlc-decision: cannot store $XDG_STATE_HOME/$DECISIONS_REL/1/log" \
  "decision answer: a failed log write names the log"
check "$(grep -c '^answered ' "$XDG_STATE_HOME/$DECISIONS_REL/1/log")" "0" \
  "decision answer: a failed log write leaves the record unanswered"
check "$(cat "$XDG_STATE_HOME/$DECISIONS_REL/1/reply")" "earlier" \
  "decision answer: a failed log write leaves the stored reply unchanged"
check "$(find "$XDG_STATE_HOME/$DECISIONS_REL/1" -name '*.partial-*')" "" \
  "decision answer: a failed log write leaves no staged file behind"

# answer_case <name>: a case holding one asked design-gap record, AT,
# whose stored reply is "earlier", a reply file holding "P1.2", and an
# empty fakebin for the case to put stubs in. The log as asked is kept
# in log.before.
answer_case() {
  decision_case "$1"
  record design-gap
  decision ask --format text --detail detailed --pr 'h.example/o/r#7' "$CASE/record.yml"
  AT=$XDG_STATE_HOME/$DECISIONS_REL/1
  printf 'earlier\n' >"$AT/reply"
  printf 'P1.2\n' >"$CASE/reply"
  cp "$AT/log" "$CASE/log.before"
  mkdir -p "$CASE/fakebin"
}

# answer_stubbed: runs answer for P1.2 with the case's fakebin first on
# PATH, leaving the exit status in RC, stdout in OUT and stderr in ERR.
answer_stubbed() {
  OUT=$(PATH="$CASE/fakebin:$PATH" "$DECISION" answer --pr 'h.example/o/r#7' --decision 1 --pick P1=P1.2 \
    --reply-file "$CASE/reply" 2>"$CASE/err" </dev/null)
  RC=$?
  ERR=$(cat "$CASE/err")
}

# stored_nothing <what> <stderr> <stored reply>: checks that an answer
# that failed as <what> exited 1 with <stderr> as its last stderr line,
# below any of the failed command's own, left the log as asked and the
# stored reply as <stored reply>, `(absent)` for none, and left no staged
# or partial file behind.
stored_nothing() {
  check "$RC:$OUT" "1:" "decision answer: $1 exits 1 and prints no answered line"
  check "$(printf '%s\n' "$ERR" | tail -n 1)" "$2" "decision answer: $1 names what it could not store"
  cmp -s "$CASE/log.before" "$AT/log"
  check "$?" "0" "decision answer: $1 leaves the log as it was"
  check "$([ -f "$AT/reply" ] && cat "$AT/reply" || echo '(absent)')" "$3" \
    "decision answer: $1 leaves the stored reply as it was"
  check "$(find "$AT" -name '*.partial-*')" "" "decision answer: $1 leaves no staged or partial file behind"
}

# A reply that cannot be moved into place leaves the log unanswered, so
# a retry is taken rather than refused as already answered.
answer_case decision-answer-reply-move-fails
cat >"$CASE/fakebin/mv" <<'STUB'
#!/bin/sh
for a in "$@"; do last=$a; done
case $last in */reply) exit 1 ;; esac
exec /bin/mv "$@"
STUB
chmod +x "$CASE/fakebin/mv"
answer_stubbed
stored_nothing "a failed reply move" "sdlc-decision: cannot store $AT/reply" "earlier"
decision answer --pr 'h.example/o/r#7' --decision 1 --pick P1=P1.2 --reply-file "$CASE/reply"
check "$RC:$(cat "$AT/reply")" "0:earlier
P1.2" "decision answer: a retry after a failed reply move stores the reply once"

# When the log cannot be put back either, the message says the log now
# records an answer whose reply is not stored.
answer_case decision-answer-log-restore-fails
cat >"$CASE/fakebin/mv" <<STUB
#!/bin/sh
for a in "\$@"; do last=\$a; done
case \$last in
  */reply) : >"$CASE/reply-move-failed"; exit 1 ;;
  */log) [ ! -e "$CASE/reply-move-failed" ] || exit 1 ;;
esac
exec /bin/mv "\$@"
STUB
chmod +x "$CASE/fakebin/mv"
answer_stubbed
check "$RC:$OUT" "1:" "decision answer: a failed reply move and log restore exits 1 and prints no answered line"
check "$ERR" "sdlc-decision: cannot store $AT/reply, and cannot restore $AT/log, which now records an answer whose reply is not stored" \
  "decision answer: a failed log restore says the log records an answer without its reply"
check "$(cat "$AT/reply")" "earlier" "decision answer: a failed log restore leaves the stored reply as it was"
check "$(find "$AT" -name '*.partial-*')" "" "decision answer: a failed log restore leaves no staged or partial file behind"

# A stored reply that cannot be read stores nothing, rather than being
# replaced by the new reply alone.
answer_case decision-answer-stored-reply-unreadable
chmod 000 "$AT/reply"
if [ -r "$AT/reply" ]; then
  echo "SKIP  decision answer: an unreadable stored reply stores nothing (the file stays readable to this user)"
else
  answer_stubbed
  chmod 600 "$AT/reply"
  stored_nothing "an unreadable stored reply" "sdlc-decision: cannot store $AT/reply" "earlier"
fi
chmod 600 "$AT/reply"

# A failed read of the stored reply's last byte stores nothing, rather
# than joining the two replies on one line.
answer_case decision-answer-tail-fails
printf 'earlier' >"$AT/reply"
printf '#!/bin/sh\nexit 1\n' >"$CASE/fakebin/tail"
chmod +x "$CASE/fakebin/tail"
answer_stubbed
stored_nothing "a failed read of the stored reply's last byte" "sdlc-decision: cannot store $AT/reply" "earlier"

# A new reply that cannot be read stores nothing, beside a stored reply
# and with none.
answer_case decision-answer-new-reply-unreadable
chmod 000 "$CASE/reply"
if [ -r "$CASE/reply" ]; then
  echo "SKIP  decision answer: an unreadable reply file stores nothing (the file stays readable to this user)"
else
  answer_stubbed
  stored_nothing "an unreadable reply file beside a stored reply" "sdlc-decision: cannot store $AT/reply" "earlier"
  rm "$AT/reply"
  answer_stubbed
  stored_nothing "an unreadable reply file with no stored reply" "sdlc-decision: cannot store $AT/reply" "(absent)"
fi
chmod 600 "$CASE/reply"

# A record directory the reply cannot be staged in stores nothing.
answer_case decision-answer-record-dir-unwritable
chmod 555 "$AT"
if [ -w "$AT" ]; then
  echo "SKIP  decision answer: an unwritable record directory stores nothing (it stays writable to this user)"
else
  answer_stubbed
  stored_nothing "an unwritable record directory" "sdlc-decision: cannot store $AT/reply" "earlier"
fi
chmod 755 "$AT"

decision_case decision-pending
decision pending --issue 'h.example/o/r#9'
check "$RC:$ERR" "0:" "decision pending: an issue with no record exits 0"
record unclassified
decision ask --format text --detail detailed --issue 'h.example/o/r#9' "$CASE/record.yml"
decision pending --issue 'h.example/o/r#9'
check "$RC" "0" "decision pending: an open record with no design gap exits 0"
record design-gap
decision ask --format text --detail detailed --issue 'h.example/o/r#9' "$CASE/record.yml"
decision pending --issue 'h.example/o/r#9'
check "$RC" "4" "decision pending: an unanswered design gap exits 4"
check "$ERR" "sdlc-decision: decision 2 P1: a design gap with no answer from the human" \
  "decision pending: the refusal names the record and the problem"
printf 'P1.1\n' >"$CASE/reply"
decision answer --issue 'h.example/o/r#9' --decision 2 --pick P1=P1.1 --reply-file "$CASE/reply"
decision pending --issue 'h.example/o/r#9'
check "$RC:$ERR" "0:" "decision pending: a design gap the human answered exits 0"

# A reply that left a design gap unanswered keeps it pending, and the
# same record takes the later answer.
decision_case decision-pending-unanswered
record design-gap
decision ask --format text --detail detailed --issue 'h.example/o/r#9' "$CASE/record.yml"
cmp -s "$XDG_STATE_HOME/sdlc/h.example/o/r/issue9/decisions/1/question" <(printf '%s\n' "$OUT")
check "$?" "0" "decision ask: the printed question is stored beside the record"
printf 'Not now.\n' >"$CASE/reply"
decision answer --issue 'h.example/o/r#9' --decision 1 --reply-file "$CASE/reply"
check "$RC" "0" "decision answer: a reply that picks nothing exits 0"
decision pending --issue 'h.example/o/r#9'
check "$RC:$ERR" "4:sdlc-decision: decision 1 P1: a design gap with no answer from the human" \
  "decision pending: a design gap the reply left unanswered is still pending"
printf 'P1.2\n' >"$CASE/reply2"
decision answer --issue 'h.example/o/r#9' --decision 1 --pick P1=P1.2 --reply-file "$CASE/reply2"
check "$RC" "0" "decision answer: a record whose problem is still unanswered takes a later answer"
decision pending --issue 'h.example/o/r#9'
check "$RC:$ERR" "0:" "decision pending: the later answer settles the design gap"
decision print --issue 'h.example/o/r#9'
check_contains "$OUT" "  P1 design-gap recommended P1.1 picked P1.2
  reply:
    Not now.
    P1.2" "decision print: the later pick wins, and both replies are kept in order"
decision answer --issue 'h.example/o/r#9' --decision 1 --pick P1=P1.1 --reply-file "$CASE/reply2"
check "$RC" "3" "decision answer: a record with no open problem left is refused"

# A stored reply with no final newline is kept apart from the next one.
decision_case decision-reply-newline
record design-gap
decision ask --format text --detail detailed --issue 'h.example/o/r#9' "$CASE/record.yml"
printf 'Not now.' >"$CASE/reply"
decision answer --issue 'h.example/o/r#9' --decision 1 --reply-file "$CASE/reply"
printf 'P1.2\n' >"$CASE/reply2"
decision answer --issue 'h.example/o/r#9' --decision 1 --pick P1=P1.2 --reply-file "$CASE/reply2"
check "$RC:$(cat "$XDG_STATE_HOME/sdlc/h.example/o/r/issue9/decisions/1/reply")" "0:Not now.
P1.2" "decision answer: a stored reply with no final newline gets one before the next reply"

# question prints a record's question again, exactly as ask printed it:
# the stored file for a record ask stored one for, and for a record an
# ask that stored none wrote, the text that ask printed, which showed no
# existing pattern.
decision_case decision-question
record design-gap
decision ask --format text --detail detailed --issue 'h.example/o/r#9' "$CASE/record.yml"
ASKED=$OUT
decision question --issue 'h.example/o/r#9' --decision 1
check "$RC:$OUT" "0:$ASKED" "decision question: prints the question ask stored for a design gap"
check_contains "$OUT" "Existing pattern: $CASE/evidence.txt:2" \
  "decision question: the stored question of a design gap keeps its existing pattern"
record merge-state
decision ask --format text --detail detailed --issue 'h.example/o/r#9' "$CASE/record.yml"
ASKED=$OUT
decision question --issue 'h.example/o/r#9' --decision 2
check "$RC:$OUT" "0:$ASKED" "decision question: prints the question ask stored for another class"
record merge-state
decision ask --format text --detail detailed --issue 'h.example/o/r#9' --ruling merge-state=rebase "$CASE/record.yml"
ASKED=$OUT
decision question --issue 'h.example/o/r#9' --decision 3
check "$RC:$OUT" "0:$ASKED" "decision question: prints the question ask stored for a resolved problem"
decision question --issue 'h.example/o/r#9' --decision 4
check "$RC" "3" "decision question: a record that does not exist is refused"

# legacy_record <n> <log>: stores $CASE/record.yml and <log> as record <n>
# of issue 9 with no question file, as an ask that stored none left it.
legacy_record() {
  local at="$XDG_STATE_HOME/sdlc/h.example/o/r/issue9/decisions/$1"
  mkdir -p "$at"
  cp "$CASE/record.yml" "$at/record.yml"
  printf '%s\n' "$2" >"$at/log"
}
# legacy_question <n> <problem lines>: the text an ask that stored no
# question file printed for record <n> holding one problem asked with
# record's default options.
legacy_question() {
  printf '%s\n' "Decision $1

$2
Options:
  P1.1 (purpose: holds) Fix it in this PR.
    Evidence: $CASE/evidence.txt:2: \"quoted line\"
    Cost to you: none
  P1.2 (purpose: holds) File a follow-up issue.
    Evidence: \`touch $CASE/ran\`, which printed:
      (nothing)
    Cost to you: Read the follow-up later.
Recommendation: P1.1
Why: The fix is small.

Reply with one option id per problem, such as P1.1, or answer in your own words."
}
decision_case decision-question-legacy
record design-gap
legacy_record 1 "asked 2026-01-01T00:00:00Z
problem P1 design-gap P1.1 2"
decision question --issue 'h.example/o/r#9' --decision 1
check "$RC:$OUT" "0:$(legacy_question 1 "P1 (design-gap)
Problem: The finding lies outside the criteria.")" \
  "decision question: a design gap with no stored question prints no existing pattern, as the ask that stored it did"
record design-gap - - - - ''
legacy_record 2 "asked 2026-01-01T00:00:00Z
problem P1 design-gap P1.1 2"
decision question --issue 'h.example/o/r#9' --decision 2
check "$RC:$OUT" "0:$(legacy_question 2 "P1 (design-gap)
Problem: The finding lies outside the criteria.")" \
  "decision question: a design gap with no stored question and no existing pattern prints as asked"
record merge-state
legacy_record 3 "asked 2026-01-01T00:00:00Z
problem P1 merge-state P1.1 2"
decision question --issue 'h.example/o/r#9' --decision 3
check "$RC:$OUT" "0:$(legacy_question 3 "P1 (merge-state)
Problem: The finding lies outside the criteria.")" \
  "decision question: another class with no stored question prints as asked"
legacy_record 4 "asked 2026-01-01T00:00:00Z
problem P1 merge-state P1.1 2
resolved P1 rebase"
decision question --issue 'h.example/o/r#9' --decision 4
check "$RC:$OUT" "0:Decision 4

P1 resolved by merge-state: rebase" \
  "decision question: a problem a ruling resolved, with no stored question, renders as resolved, from the log"
decision question --issue 'h.example/o/r#9'
check "$RC" "2" "decision question: --decision is required"

# In the text layout, --detail plain prints a record with every cost, the
# recommended option's text beside its id, and the closing line offering
# the evidence, but no evidence or existing pattern; --detail detailed
# prints each evidence and a design gap's existing pattern. Either view
# of a record is reprinted by question --detail --format, and the view
# changes no id, log line, answer, print or pending.
# plain_question <n>: the plain text question of record <n> holding
# record's default design gap.
plain_question() {
  printf '%s\n' "Decision $1

P1 (design-gap)
Problem: The finding lies outside the criteria.
Options:
  P1.1 (purpose: holds) Fix it in this PR.
    Cost to you: none
  P1.2 (purpose: holds) File a follow-up issue.
    Cost to you: Read the follow-up later.
Recommendation: P1.1 Fix it in this PR.
Why: The fix is small.

Reply with one option id per problem, such as P1.1, answer in your own words, or reply details to see the evidence."
}
# detailed_question <n>: the detailed question of the same record.
detailed_question() {
  printf '%s\n' "Decision $1

P1 (design-gap)
Problem: The finding lies outside the criteria.
Existing pattern: $CASE/evidence.txt:2
Options:
  P1.1 (purpose: holds) Fix it in this PR.
    Evidence: $CASE/evidence.txt:2: \"quoted line\"
    Cost to you: none
  P1.2 (purpose: holds) File a follow-up issue.
    Evidence: \`touch $CASE/ran\`, which printed:
      (nothing)
    Cost to you: Read the follow-up later.
Recommendation: P1.1
Why: The fix is small.

Reply with one option id per problem, such as P1.1, or answer in your own words."
}
# untimed <file>: the log in <file> with each line's instant dropped.
untimed() {
  awk '$1 == "asked" || $1 == "answered" {print $1; next} {print}' "$1"
}
decision_case decision-detail
record design-gap
decision ask --format text --detail plain --issue 'h.example/o/r#9' "$CASE/record.yml"
check "$RC:$OUT" "0:$(plain_question 1)" \
  "decision ask --format text --detail plain: prints every cost and the recommended option's text, with no evidence or existing pattern"
PLAIN=$OUT
decision ask --format text --detail detailed --issue 'h.example/o/r#10' "$CASE/record.yml"
check "$RC:$OUT" "0:$(detailed_question 1)" "decision ask --format text --detail detailed: prints the question as ask printed it before plain"
DETAILED=$OUT
check "$(printf '%s\n' "$PLAIN" | grep -E '^  P[0-9]+\.[0-9]+ ' | awk '{print $1}')" \
  "$(printf '%s\n' "$DETAILED" | grep -E '^  P[0-9]+\.[0-9]+ ' | awk '{print $1}')" \
  "decision ask: a plain and a detailed record get the same option ids"
I9=$XDG_STATE_HOME/sdlc/h.example/o/r/issue9/decisions/1
I10=$XDG_STATE_HOME/sdlc/h.example/o/r/issue10/decisions/1
check "$(untimed "$I9/log")" "$(untimed "$I10/log")" "decision ask: a plain and a detailed record log the same lines"
decision question --issue 'h.example/o/r#9' --decision 1
check "$RC:$OUT" "0:$PLAIN" "decision question: with no --detail, prints a plain record as ask printed it"
decision question --issue 'h.example/o/r#9' --decision 1 --detail detailed --format text
check "$RC:$OUT" "0:$(detailed_question 1)" "decision question --detail detailed: prints a plain record with its evidence and existing pattern"
decision question --issue 'h.example/o/r#10' --decision 1 --detail plain --format text
check "$RC:$OUT" "0:$(plain_question 1)" "decision question --detail plain: prints a detailed record in the plain view"
decision question --issue 'h.example/o/r#10' --decision 1
check "$RC:$OUT" "0:$DETAILED" "decision question: with no --detail, prints a detailed record as ask printed it"
decision pending --issue 'h.example/o/r#9'
PENDING9=$RC:$ERR
decision pending --issue 'h.example/o/r#10'
check "$PENDING9" "$RC:$ERR" "decision pending: reports a plain record as it reports a detailed one"
printf 'P1.2\n' >"$CASE/reply"
decision answer --issue 'h.example/o/r#9' --decision 1 --pick P1=P1.2 --reply-file "$CASE/reply"
check "$RC" "0" "decision answer: takes a pick for a plain record"
decision answer --issue 'h.example/o/r#10' --decision 1 --pick P1=P1.2 --reply-file "$CASE/reply"
check "$(untimed "$I9/log")" "$(untimed "$I10/log")" "decision answer: a plain and a detailed record log the same lines"
decision print --issue 'h.example/o/r#9'
PRINT9=$(printf '%s\n' "$OUT" | grep -v -e '^decision ' -e '^  record: ')
decision print --issue 'h.example/o/r#10'
check "$PRINT9" "$(printf '%s\n' "$OUT" | grep -v -e '^decision ' -e '^  record: ')" \
  "decision print: reports a plain record as it reports a detailed one"
decision ask --format text --issue 'h.example/o/r#9' "$CASE/record.yml"
check "$RC:$([ -e "$XDG_STATE_HOME/sdlc/h.example/o/r/issue9/decisions/2" ] && echo stored || echo none)" "2:none" \
  "decision ask: no --detail is a usage error and stores nothing"
decision ask --format text --detail terse --issue 'h.example/o/r#9' "$CASE/record.yml"
check "$RC" "2" "decision ask: a --detail other than plain or detailed is a usage error"
decision print --issue 'h.example/o/r#9' --detail plain
check "$RC" "2" "decision print: --detail is a usage error"

# --format markdown lays the same question out as Markdown; --format text
# is the layout above. ask requires --format, question takes it with
# --detail or not at all, and the layout changes no id, log line or file.
# md_plain_question <n>: the plain Markdown question of record <n> holding
# record's default design gap.
md_plain_question() {
  printf '%s\n' "## Decision $1

### P1 (design-gap)

**Problem**

The finding lies outside the criteria.

**Options**

- **P1.1** (purpose: holds) — Fix it in this PR.
  - Cost to you: none
- **P1.2** (purpose: holds) — File a follow-up issue.
  - Cost to you: Read the follow-up later.

**Recommended: P1.1**

The fix is small.

Reply with one option id per problem, such as P1.1, answer in your own words, or reply \`details\` to see the evidence."
}
# md_detailed_question <n>: the detailed Markdown question of the same
# record, whose existing pattern, free text, has the sandbox path's
# Markdown characters escaped.
md_detailed_question() {
  printf '%s\n' "## Decision $1

### P1 (design-gap)

**Problem**

The finding lies outside the criteria.

**Existing pattern:** $(printf '%s' "$CASE/evidence.txt:2" | sed 's/[\\`*_[<]/\\&/g')

**Options**

- **P1.1** (purpose: holds) — Fix it in this PR.
  - Evidence: \`$CASE/evidence.txt:2\`: \`quoted line\`
  - Cost to you: none
- **P1.2** (purpose: holds) — File a follow-up issue.
  - Evidence: \`touch $CASE/ran\`, which printed nothing.
  - Cost to you: Read the follow-up later.

**Recommended: P1.1**

The fix is small.

Reply with one option id per problem, such as P1.1, or answer in your own words."
}
decision_case decision-format
record design-gap
decision ask --detail plain --format markdown --issue 'h.example/o/r#9' "$CASE/record.yml"
check "$RC:$OUT" "0:$(md_plain_question 1)" "decision ask --format markdown: prints the plain question as Markdown"
MD_PLAIN=$OUT
decision ask --detail detailed --format markdown --issue 'h.example/o/r#10' "$CASE/record.yml"
check "$RC:$OUT" "0:$(md_detailed_question 1)" "decision ask --format markdown: prints the detailed question as Markdown"
MD_DETAILED=$OUT
decision ask --detail plain --format text --issue 'h.example/o/r#11' "$CASE/record.yml"
check "$RC:$OUT" "0:$(plain_question 1)" "decision ask --format text: prints the plain question as ask printed it before --format"
decision ask --detail detailed --format text --issue 'h.example/o/r#12' "$CASE/record.yml"
check "$RC:$OUT" "0:$(detailed_question 1)" "decision ask --format text: prints the detailed question as ask printed it before --format"
F9=$XDG_STATE_HOME/sdlc/h.example/o/r/issue9/decisions/1
F10=$XDG_STATE_HOME/sdlc/h.example/o/r/issue10/decisions/1
F11=$XDG_STATE_HOME/sdlc/h.example/o/r/issue11/decisions/1
check "$(cat "$F9/question")" "$MD_PLAIN" "decision ask: the stored question of a Markdown record is what ask printed"
check "$(cat "$F10/question")" "$MD_DETAILED" "decision ask: the stored question of a detailed Markdown record is what ask printed"
check "$(cd "$F9" && printf '%s ' *)" "$(cd "$F11" && printf '%s ' *)" \
  "decision ask --format markdown: stores the same files as --format text"
check "$(cd "$F9" && printf '%s ' *)" "log question record.yml " "decision ask: a record's directory holds log, question and record.yml"
check "$(untimed "$F9/log")" "$(untimed "$F11/log")" "decision ask: a Markdown and a text record log the same lines"
check "$(printf '%s\n' "$MD_PLAIN" | grep -oE '^- \*\*P[0-9]+\.[0-9]+\*\*' | tr -d '*- ')" \
  "$(plain_question 1 | grep -E '^  P[0-9]+\.[0-9]+ ' | awk '{print $1}')" \
  "decision ask: a Markdown and a text record get the same option ids"
decision question --issue 'h.example/o/r#9' --decision 1
check "$RC:$OUT" "0:$MD_PLAIN" "decision question: with neither flag, prints a Markdown record as ask printed it"
decision question --issue 'h.example/o/r#9' --decision 1 --detail plain --format markdown
check "$RC:$OUT" "0:$(md_plain_question 1)" "decision question --detail plain --format markdown: prints as ask does"
decision question --issue 'h.example/o/r#9' --decision 1 --detail detailed --format markdown
check "$RC:$OUT" "0:$(md_detailed_question 1)" "decision question --detail detailed --format markdown: prints as ask does"
decision question --issue 'h.example/o/r#9' --decision 1 --detail plain --format text
check "$RC:$OUT" "0:$(plain_question 1)" "decision question --detail plain --format text: prints as ask does"
decision question --issue 'h.example/o/r#9' --decision 1 --detail detailed --format text
check "$RC:$OUT" "0:$(detailed_question 1)" "decision question --detail detailed --format text: prints as ask does"
decision question --issue 'h.example/o/r#9' --decision 1 --detail plain
check "$RC" "2" "decision question: --detail without --format is a usage error"
decision question --issue 'h.example/o/r#9' --decision 1 --format markdown
check "$RC" "2" "decision question: --format without --detail is a usage error"
decision ask --detail plain --issue 'h.example/o/r#13' "$CASE/record.yml"
check "$RC:$([ -e "$XDG_STATE_HOME/sdlc/h.example/o/r/issue13" ] && echo stored || echo none)" "2:none" \
  "decision ask: no --format is a usage error and stores nothing"
decision ask --detail plain --format html --issue 'h.example/o/r#13' "$CASE/record.yml"
check "$RC:$([ -e "$XDG_STATE_HOME/sdlc/h.example/o/r/issue13" ] && echo stored || echo none)" "2:none" \
  "decision ask: a --format other than markdown or text is a usage error and stores nothing"
printf 'P1.1\n' >"$CASE/reply"
decision answer --issue 'h.example/o/r#9' --decision 1 --pick P1=P1.1 --reply-file "$CASE/reply" --format text
check "$RC" "2" "decision answer: --format is a usage error"
decision print --issue 'h.example/o/r#9' --format text
check "$RC" "2" "decision print: --format is a usage error"
decision pending --issue 'h.example/o/r#9' --format text
check "$RC" "2" "decision pending: --format is a usage error"

# In the Markdown layout a quote, a command or an output holding
# backticks is delimited by a longer run than any it holds, an empty
# output prints as `which printed nothing`, and a resolved problem as its
# resolved line.
decision_case decision-format-ticks
printf 'first\nthe %s line\n' "\`\`\`x\`\`" >"$CASE/ticks.txt"
cat >"$CASE/record.yml" <<EOF
problems:
  - class: unclassified
    problem: Pick one.
    options:
      - does: Quote it.
        evidence: [{file: "$CASE/ticks.txt:2", quote: "the \`\`\`x\`\` line"}]
        cost: none
      - does: Run it.
        evidence:
          - command: "\`echo\` it"
            output: "a \`\`\` b\nc"
        cost: none
    recommendation: P1.1
    why: Quoting is enough.
  - class: merge-state
    problem: Merge it?
    options:
      - does: Rebase.
        evidence: [{command: "true", output: ""}]
        cost: none
      - does: Merge.
        evidence: [{command: "true", output: ""}]
        cost: none
    recommendation: P2.1
    why: Linear history.
EOF
decision ask --detail detailed --format markdown --ruling merge-state=rebase --pr 'h.example/o/r#7' "$CASE/record.yml"
check "$RC:$OUT" "0:## Decision 1

### P1 (unclassified)

**Problem**

Pick one.

**Options**

- **P1.1** — Quote it.
  - Evidence: \`$CASE/ticks.txt:2\`: \`\`\`\`the \`\`\`x\`\` line\`\`\`\`
  - Cost to you: none
- **P1.2** — Run it.
  - Evidence: \`\` \`echo\` it \`\`, which printed:
    \`\`\`\`
    a \`\`\` b
    c
    \`\`\`\`
  - Cost to you: none

**Recommended: P1.1**

Quoting is enough.

P2 resolved by merge-state: rebase

Reply with one option id per problem, such as P1.1, or answer in your own words." \
  "decision ask --format markdown: delimits backticked text with a longer run and prints a resolved problem as its line"

# In the Markdown layout a command spanning several lines prints as a
# fenced block of its own, so neither its blank line nor its `- ` line
# opens a block, and a `<` in free text outside a code span is escaped.
decision_case decision-format-blocks
cat >"$CASE/record.yml" <<'EOF'
problems:
  - class: unclassified
    problem: The flag takes <name> and nothing else, not `<other>`.
    options:
      - does: Take <name> as given.
        evidence:
          - command: "printf a\n\n- b"
            output: ""
          - command: "printf c\n# d"
            output: "c"
        cost: Rename <name> later.
      - does: Refuse it.
        evidence: [{command: "true", output: ""}]
        cost: none
    recommendation: P1.1
    why: Use <name> everywhere.
EOF
decision ask --detail detailed --format markdown --pr 'h.example/o/r#7' "$CASE/record.yml"
check "$RC:$OUT" "0:## Decision 1

### P1 (unclassified)

**Problem**

The flag takes \\<name> and nothing else, not \`<other>\`.

**Options**

- **P1.1** — Take \\<name> as given.
  - Evidence:
    \`\`\`
    printf a

    - b
    \`\`\`
    , which printed nothing.
  - Evidence:
    \`\`\`
    printf c
    # d
    \`\`\`
    , which printed:
    \`\`\`
    c
    \`\`\`
  - Cost to you: Rename \\<name> later.
- **P1.2** — Refuse it.
  - Evidence: \`true\`, which printed nothing.
  - Cost to you: none

**Recommended: P1.1**

Use \\<name> everywhere.

Reply with one option id per problem, such as P1.1, or answer in your own words." \
  "decision ask --format markdown: fences a multi-line command and escapes < in free text"

# In the Markdown layout an `&` that opens an entity reference in free text
# outside a code span is escaped, and any other `&` is left as it is.
decision_case decision-format-entities
cat >"$CASE/record.yml" <<'EOF'
problems:
  - class: unclassified
    problem: It prints &lt;name&gt; for a & b, not `&amp;`.
    options:
      - does: Keep &#60; and &#x3C; as typed.
        evidence: [{command: "true", output: ""}]
        cost: R&D &copy; later.
      - does: Refuse it.
        evidence: [{command: "true", output: ""}]
        cost: none
    recommendation: P1.1
    why: Write &amp;; once.
EOF
decision ask --detail detailed --format markdown --pr 'h.example/o/r#7' "$CASE/record.yml"
check "$RC:$OUT" "0:## Decision 1

### P1 (unclassified)

**Problem**

It prints \\&lt;name\\&gt; for a & b, not \`&amp;\`.

**Options**

- **P1.1** — Keep \\&#60; and \\&#x3C; as typed.
  - Evidence: \`true\`, which printed nothing.
  - Cost to you: R&D \\&copy; later.
- **P1.2** — Refuse it.
  - Evidence: \`true\`, which printed nothing.
  - Cost to you: none

**Recommended: P1.1**

Write \\&amp;; once.

Reply with one option id per problem, such as P1.1, or answer in your own words." \
  "decision ask --format markdown: escapes an & that opens an entity reference in free text"

# In the Markdown layout free text renders as the record holds it but for
# its own code spans: each character Markdown would read as markup is
# escaped, a line that could open a block opens none, and each line break,
# from LF, CR or CRLF, is a hard break.
decision_case decision-format-literal
cat >"$CASE/record.yml" <<'EOF'
problems:
  - class: unclassified
    problem: "Type \\<name> and \\&lt; as typed, \\`x\\` as typed, `\\` as code, and \\\\`y` as code.\n# h\n> q\n+ i\n1. o\n2) t\n===\n~~~\n```\n    c\n\n*e* _e_ [l](u) `a\nb` a\r- b\r\n---\nend"
    options:
      - does: "Take it.\n- not a list\n  indented"
        evidence: [{command: "true", output: ""}]
        cost: " Read it."
      - does: Refuse it.
        evidence: [{command: "true", output: ""}]
        cost: none
    recommendation: P1.1
    why: "1. It is safe."
EOF
decision ask --detail detailed --format markdown --pr 'h.example/o/r#7' "$CASE/record.yml"
check "$RC" "0" "decision ask --format markdown: takes free text holding Markdown characters"
# md_literal <what>: checks that the output holds the text on stdin.
md_literal() {
  check_contains "$OUT" "$(cat)" "decision ask --format markdown: $1"
}
md_literal "escapes a backslash before a < as well as the <" <<'EOF'
Type \\\<name> and
EOF
md_literal "escapes a backslash before an entity reference as well as its &" <<'EOF'
and \\\&lt; as typed
EOF
md_literal "opens no code span at a backtick after a backslash" <<'EOF'
, \\\`x\\\` as typed,
EOF
md_literal "leaves a backslash inside a code span as it is" <<'EOF'
, `\` as code,
EOF
md_literal "opens a code span after an escaped backslash" <<'EOF'
and \\\\`y` as code.\
EOF
md_literal "escapes a #, > or + opening a line, and ends each line on a hard break" <<'EOF'
as code.\
\# h\
\> q\
\+ i\
EOF
md_literal "escapes the . or ) after digits opening a line" <<'EOF'
\
1\. o\
2\) t\
EOF
md_literal "escapes a setext underline, a tilde fence and an unclosed backtick fence opening a line" <<'EOF'
\
\===\
\~\~\~\
\`\`\`\
EOF
md_literal "writes a line's leading spaces as references, so it opens no indented code block, and keeps a blank line as a hard break" <<'EOF'
\
&#32;&#32;&#32;&#32;c\
\
\*e\*
EOF
md_literal "escapes emphasis, a link and a backtick run closed only on a later line" <<'EOF'
\
\*e\* \_e\_ \[l](u) \`a\
b\` a\
EOF
md_literal "takes a CR and a CRLF for a line break, and escapes a - opening a line" <<'EOF'
 a\
\- b\
\---\
end
EOF
md_literal "keeps an option's text lines inside its bullet, none opening a list or losing its indent" <<'EOF'
- **P1.1** — Take it.\
  \- not a list\
  &#32;&#32;indented
EOF
md_literal "keeps a cost's leading space" <<'EOF'
  - Cost to you: &#32;Read it.
EOF
md_literal "escapes a why opening on digits and a ." <<'EOF'


1\. It is safe.
EOF

# In the Markdown layout free text escapes GitHub's additions to Markdown
# too: no line is a table row, nothing strikes through, and a bare link
# or address has its `.` after www, its `:` before // or its @ escaped.
decision_case decision-format-gfm
cat >"$CASE/record.yml" <<'EOF'
problems:
  - class: unclassified
    problem: "a|b\n:-|-:\nc\n:-\nx ~~y~~ z ~w~ and `~~v~~ a|b` as code\nsee www.example.com, WWW.example.com, https://example.com/x, ftp://example.com and a@b.com"
    options:
      - does: "Take it.\n|-|"
        evidence: [{command: "true", output: ""}]
        cost: none
      - does: Refuse it.
        evidence: [{command: "true", output: ""}]
        cost: none
    recommendation: P1.1
    why: Quoting is enough.
EOF
decision ask --detail detailed --format markdown --pr 'h.example/o/r#7' "$CASE/record.yml"
check "$RC" "0" "decision ask --format markdown: takes free text holding GitHub's Markdown additions"
md_literal "escapes each | of a table's header and delimiter rows" <<'EOF'
a\|b\
\:-\|-:\
EOF
md_literal "escapes the : opening a delimiter row with no |" <<'EOF'
c\
\:-\
EOF
md_literal "escapes each ~ outside a code span, and leaves a code span as it is" <<'EOF'
x \~\~y\~\~ z \~w\~ and `~~v~~ a|b` as code\
EOF
md_literal "escapes the . after www in either letter case, the : before //, and the @ of an address" <<'EOF'
see www\.example.com, WWW\.example.com, https\://example.com/x, ftp\://example.com and a\@b.com
EOF
md_literal "escapes a | opening a line of an option's text" <<'EOF'
- **P1.1** — Take it.\
  \|-\|
EOF

# In the Markdown layout a CR or CRLF in a command, an output or a quote
# breaks the line, so the command and the quote print as fenced blocks; a
# code span whose text starts and ends on a space, or starts on a
# backtick, is padded so CommonMark strips nothing of it.
decision_case decision-format-cr
printf 'first\na\rb\nsay  x  now\n' >"$CASE/cr.txt"
cat >"$CASE/record.yml" <<EOF
problems:
  - class: unclassified
    problem: Pick one.
    options:
      - does: Quote it.
        evidence:
          - {file: "$CASE/cr.txt:2", quote: "a\rb"}
          - {file: "$CASE/cr.txt:3", quote: " x "}
        cost: none
      - does: Run it.
        evidence:
          - {command: "printf a\r- b", output: "x\ry"}
          - {command: "printf c\r\n# d", output: ""}
          - {command: "\`echo\` x", output: ""}
        cost: none
    recommendation: P1.1
    why: Quoting is enough.
EOF
decision ask --detail detailed --format markdown --pr 'h.example/o/r#7' "$CASE/record.yml"
check "$RC" "0" "decision ask --format markdown: takes evidence holding a CR"
check_contains "$OUT" "  - Evidence:
    \`\`\`
    $CASE/cr.txt:2
    \`\`\`
    :
    \`\`\`
    a
    b
    \`\`\`
" "decision ask --format markdown: fences a quote holding a CR, with its file"
check_contains "$OUT" "  - Evidence: \`$CASE/cr.txt:3\`: \`  x  \`
" "decision ask --format markdown: pads a code span whose text starts and ends on a space"
check_contains "$OUT" "  - Evidence:
    \`\`\`
    printf a
    - b
    \`\`\`
    , which printed:
    \`\`\`
    x
    y
    \`\`\`
" "decision ask --format markdown: fences a command and an output holding a CR"
check_contains "$OUT" "  - Evidence:
    \`\`\`
    printf c
    # d
    \`\`\`
    , which printed nothing.
" "decision ask --format markdown: fences a command holding a CRLF"
check_contains "$OUT" "  - Evidence: \`\` \`echo\` x \`\`, which printed nothing." \
  "decision ask --format markdown: pads a code span whose text starts on a backtick"

# plain_refused <name> <slot message> <record args...>: a record ask
# --detail plain refuses, naming the slot, with nothing stored.
plain_refused() {
  local name=$1 slot=$2
  shift 2
  decision_case "decision-plain-refuse-$name"
  record "$@"
  decision ask --format text --detail plain --pr 'h.example/o/r#7' "$CASE/record.yml"
  check "$RC" "3" "decision ask --format text --detail plain: refuses $name"
  check_contains "$ERR" "$slot" "decision ask --format text --detail plain: the refusal of $name names the slot"
  check "$([ -e "$XDG_STATE_HOME/$DECISIONS_REL" ] && echo stored || echo none)" "none" \
    "decision ask --format text --detail plain: a refused $name stores nothing"
}
plain_refused "an option with no evidence" "P1.1 evidence: is missing" design-gap - '[]'
plain_refused "a design gap with no existing pattern" "P1 existing-pattern: is empty" design-gap - - - - ''
plain_refused "a problem holding a path and line" "P1 problem: holds a <path>:<line>" design-gap \
  'See plugins/sdlc/bin/sdlc-decision:42 for it.'
plain_refused "a problem holding a backticked literal" "P1 problem: holds a backticked literal" design-gap \
  "The \`--detail\` flag is missing."
plain_refused "a cost holding a path and line" "P1.1 cost: holds a <path>:<line>" design-gap - - 'Edit README.md:3.'
plain_refused "a cost holding a backticked literal" "P1.1 cost: holds a backticked literal" design-gap - - "Run \`make\`."
# plain_slot <slot> <text>: a record whose <slot> -- does of P1.1, or
# why -- holds <text>, the rest plain.
plain_slot() {
  local does='Fix it.' why='It is small.'
  [ "$1" = does ] && does=$2
  [ "$1" = why ] && why=$2
  cat >"$CASE/record.yml" <<EOF
problems:
  - class: unclassified
    problem: A plain problem.
    options:
      - {does: "$does", evidence: {command: "true", output: ""}, cost: none}
      - {does: Leave it., evidence: {command: "true", output: ""}, cost: none}
    recommendation: P1.1
    why: "$why"
EOF
}
for slot in does why; do
  [ "$slot" = does ] && at=P1.1 || at=P1
  for term in 'Edit lib/x.sh:7.' "Pass \`--pick\`."; do
    decision_case "decision-plain-refuse-$slot"
    plain_slot "$slot" "$term"
    decision ask --format text --detail plain --pr 'h.example/o/r#7' "$CASE/record.yml"
    check_contains "$RC:$ERR" "3:sdlc-decision: $at $slot: holds a " \
      "decision ask --format text --detail plain: refuses a $slot holding $term naming the slot"
  done
  decision ask --format text --detail detailed --pr 'h.example/o/r#7' "$CASE/record.yml"
  check "$RC" "0" "decision ask --format text --detail detailed: takes a $slot holding a code term"
done
decision_case decision-plain-times
plain_slot why 'It is small: 3 of 4 rounds end by 10:30.'
decision ask --format text --detail plain --pr 'h.example/o/r#7' "$CASE/record.yml"
check "$RC:$ERR" "0:" "decision ask --format text --detail plain: a number pair such as 10:30 is no <path>:<line>"

# Quote marks exempt no slot: a problem holding a refused form is refused
# whatever quote marks it holds.
plain_refused "a problem holding a backticked literal and straight double quotes" \
  "P1 problem: holds a backticked literal" \
  design-gap "Run \\\"pnpm install\\\" with \`--frozen-lockfile\` in \\\"apps/web\\\"."
plain_refused "a problem holding a path and line and curly double quotes" "P1 problem: holds a <path>:<line>" \
  design-gap 'Run “make” at apps/web/run.sh:3.'

# A heading marker and a placeholder are refused in every slot, under a
# message naming the form; a single # before a number and a placeholder
# holding an uppercase letter or a space are not.
plain_refused "a problem holding a heading marker" "P1 problem: holds a heading marker" \
  design-gap 'The body puts ## Design mid-sentence.'
plain_refused "a problem holding a placeholder" "P1 problem: holds a placeholder" \
  design-gap 'Open <url> in a browser.'
plain_refused "a cost holding a heading marker" "P1.1 cost: holds a heading marker" \
  design-gap - - 'Write ## Design here.'
plain_refused "a cost holding a placeholder" "P1.1 cost: holds a placeholder" design-gap - - 'Open <url> later.'
for slot in does why; do
  [ "$slot" = does ] && at=P1.1 || at=P1
  for form in 'heading marker:Add ## Design to it.' 'placeholder:Open <url> now.'; do
    decision_case "decision-plain-refuse-form-$slot"
    plain_slot "$slot" "${form#*:}"
    decision ask --format text --detail plain --pr 'h.example/o/r#7' "$CASE/record.yml"
    check_contains "$RC:$ERR" "3:sdlc-decision: $at $slot: holds a ${form%%:*}" \
      "decision ask --format text --detail plain: refuses a $slot holding a ${form%%:*}, naming the slot and the form"
  done
done
# plain_taken <name> <problem>: a problem, escaped for the record's YAML,
# that ask --detail plain takes.
plain_taken() {
  decision_case "decision-plain-taken-$1"
  record design-gap "$2"
  decision ask --format text --detail plain --pr 'h.example/o/r#7' "$CASE/record.yml"
  check "$RC:$ERR" "0:" "decision ask --format text --detail plain: takes a problem holding $1"
}
plain_taken "an issue reference" 'Issue #878 asks for it.'
plain_taken "a placeholder with an uppercase letter" 'Pass <N> as the issue.'
plain_taken "a placeholder with a space" 'Pass <the issue> as the issue.'
plain_taken "a quoted sentence" 'The issue says \"the check refuses a placeholder\" and nothing more.'
decision_case decision-detailed-forms
record design-gap "Run \`make\` at apps/web/run.sh:3, under ## Design, with <url>."
decision ask --format text --detail detailed --pr 'h.example/o/r#7' "$CASE/record.yml"
check "$RC:$ERR" "0:" \
  "decision ask --format text --detail detailed: takes a problem holding a backticked literal, a path and line, a heading marker and a placeholder"

decision_case decision-print-newline
record design-gap
NL_STATE="$CASE/state
home"
OUT=$(XDG_STATE_HOME=$NL_STATE "$DECISION" ask --format text --detail detailed --pr 'h.example/o/r#7' "$CASE/record.yml" 2>&1 </dev/null)
OUT=$(XDG_STATE_HOME=$NL_STATE "$DECISION" print --pr 'h.example/o/r#7' 2>&1 </dev/null)
check_contains "$OUT" "  record: $NL_STATE/$DECISIONS_REL/1/record.yml
  P1 design-gap recommended P1.1 open" "decision print: names the record under a state root whose path holds a newline"

# ask --supersedes stores a record standing in for an open one and closes
# the old record's open problems, so pending and answer pass them over and
# print names the record that superseded them.
decision_case decision-supersede
record design-gap
decision ask --format text --detail detailed --pr 'h.example/o/r#7' "$CASE/record.yml"
AT=$XDG_STATE_HOME/$DECISIONS_REL
decision ask --format text --detail detailed --pr 'h.example/o/r#7' --supersedes 1 "$CASE/record.yml"
check "$RC:$ERR" "0:" "decision ask --supersedes: superseding an open record exits 0"
check_contains "$OUT" "Decision 2" "decision ask --supersedes: prints the new record's question"
check "$([ -f "$AT/2/log" ] && echo stored || echo none)" "stored" "decision ask --supersedes: stores the new record"
check "$(grep '^superseded ' "$AT/1/log")" "superseded P1 2" \
  "decision ask --supersedes: the old log closes its open problem as superseded by the new record"
decision pending --pr 'h.example/o/r#7'
check "$RC:$ERR" "4:sdlc-decision: decision 2 P1: a design gap with no answer from the human" \
  "decision pending: a superseded design gap is not pending, and the one superseding it is"
printf 'P1.1\n' >"$CASE/reply"
decision answer --pr 'h.example/o/r#7' --decision 1 --pick P1=P1.1 --reply-file "$CASE/reply"
check "$RC" "3" "decision answer: a superseded record is refused"
check_contains "$ERR" "decision 1: was superseded by decision 2" "decision answer: the refusal names the superseding record"
decision print --pr 'h.example/o/r#7'
check_contains "$OUT" "superseded by 2
  record: $AT/1/record.yml
  P1 design-gap recommended P1.1 superseded by 2" \
  "decision print: a superseded record and its problem show the record that superseded them"
check "$(printf '%s\n' "$OUT" | awk '$1 == "P1" && $5 == "superseded" {print $1, $2, $3, $4}')" \
  "P1 design-gap recommended P1.1" "decision print: a superseded line keeps fields 1 to 4"
decision answer --pr 'h.example/o/r#7' --decision 2 --pick P1=P1.1 --reply-file "$CASE/reply"
decision pending --pr 'h.example/o/r#7'
check "$RC:$ERR" "0:" "decision pending: answering the superseding record settles the design gap"

# A supersede closes only the problems still open: one the human already
# picked for keeps its pick.
decision_case decision-supersede-partial
cat >"$CASE/record.yml" <<EOF
problems:
  - class: unclassified
    problem: First.
    options:
      - {does: A, evidence: {command: "true", output: ""}, cost: none}
      - {does: B, evidence: {command: "true", output: ""}, cost: none}
    recommendation: P1.1
    why: A.
  - class: design-gap
    problem: Second.
    existing-pattern: "grep -rn 'second' . found none"
    options:
      - {does: C, evidence: {command: "true", output: ""}, cost: none, purpose: holds}
      - {does: D, evidence: {command: "true", output: ""}, cost: none, purpose: holds}
    recommendation: P2.1
    why: C.
EOF
decision ask --format text --detail detailed --pr 'h.example/o/r#7' "$CASE/record.yml"
printf 'P1.2; and what does D cost?\n' >"$CASE/reply"
decision answer --pr 'h.example/o/r#7' --decision 1 --pick P1=P1.2 --reply-file "$CASE/reply"
record design-gap
decision ask --format text --detail detailed --pr 'h.example/o/r#7' --supersedes 1 "$CASE/record.yml"
check "$RC:$(grep '^superseded ' "$XDG_STATE_HOME/$DECISIONS_REL/1/log")" "0:superseded P2 2" \
  "decision ask --supersedes: closes only the problems still open"
decision print --pr 'h.example/o/r#7'
check_contains "$OUT" "  P1 unclassified recommended P1.1 picked P1.2
  P2 design-gap recommended P2.1 superseded by 2" "decision print: a picked problem keeps its pick beside a superseded one"

# supersede_refused <name> <stderr> <n>: an ask superseding record <n> is
# refused, naming why, storing no record and leaving every log as it was.
supersede_refused() {
  local before
  before=$(cat "$XDG_STATE_HOME/$DECISIONS_REL"/*/log)
  decision ask --format text --detail detailed --pr 'h.example/o/r#7' --supersedes "$3" "$CASE/record.yml"
  check "$RC" "3" "decision ask --supersedes: refuses $1"
  check_contains "$ERR" "$2" "decision ask --supersedes: the refusal of $1 names it"
  check "$(find "$XDG_STATE_HOME/$DECISIONS_REL" -mindepth 1 -maxdepth 1 | sed 's,.*/,,')" "1" \
    "decision ask --supersedes: $1 stores no record"
  check "$(cat "$XDG_STATE_HOME/$DECISIONS_REL"/*/log)" "$before" "decision ask --supersedes: $1 leaves the log as it was"
}
decision_case decision-supersede-missing
record design-gap
decision ask --format text --detail detailed --pr 'h.example/o/r#7' "$CASE/record.yml"
supersede_refused "a record that does not exist" "--supersedes 5: no such record for h.example/o/r#7" 5
decision_case decision-supersede-answered
record design-gap
decision ask --format text --detail detailed --pr 'h.example/o/r#7' "$CASE/record.yml"
printf 'P1.1\n' >"$CASE/reply"
decision answer --pr 'h.example/o/r#7' --decision 1 --pick P1=P1.1 --reply-file "$CASE/reply"
supersede_refused "an answered record" "--supersedes 1: decision 1 has no open problem" 1
decision_case decision-supersede-resolved
record merge-state
decision ask --format text --detail detailed --pr 'h.example/o/r#7' --ruling merge-state=rebase "$CASE/record.yml"
supersede_refused "a record a ruling resolved" "--supersedes 1: decision 1 has no open problem" 1

decision_case decision-supersede-usage
record design-gap
for bad in 0 x ''; do
  decision ask --format text --detail detailed --pr 'h.example/o/r#7' --supersedes "$bad" "$CASE/record.yml"
  check "$RC" "2" "decision ask --supersedes: \`$bad\` is a usage error"
done
decision print --pr 'h.example/o/r#7' --supersedes 1
check "$RC" "2" "decision print: --supersedes is a usage error"

# supersede_stubbed <name> <log glob>: an ask superseding record 1 whose
# move onto a path matching <log glob> fails exits 1, stores no record
# and leaves record 1's log as it was asked, with no partial file left.
supersede_stubbed() {
  decision_case "$1"
  record design-gap
  decision ask --format text --detail detailed --pr 'h.example/o/r#7' "$CASE/record.yml"
  AT=$XDG_STATE_HOME/$DECISIONS_REL
  cp "$AT/1/log" "$CASE/log.before"
  mkdir -p "$CASE/fakebin"
  cat >"$CASE/fakebin/mv" <<STUB
#!/bin/sh
for a in "\$@"; do last=\$a; done
case \$last in $2) exit 1 ;; esac
exec /bin/mv "\$@"
STUB
  chmod +x "$CASE/fakebin/mv"
  OUT=$(PATH="$CASE/fakebin:$PATH" "$DECISION" ask --format text --detail detailed --pr 'h.example/o/r#7' --supersedes 1 "$CASE/record.yml" \
    2>"$CASE/err" </dev/null)
  RC=$?
  ERR=$(cat "$CASE/err")
  check "$RC:$OUT" "1:" "decision ask --supersedes: $1 exits 1 and prints no question"
  check "$([ -e "$AT/2" ] && echo stored || echo none)" "none" "decision ask --supersedes: $1 stores no new record"
  cmp -s "$CASE/log.before" "$AT/1/log"
  check "$?" "0" "decision ask --supersedes: $1 leaves the old log as it was"
  check "$(find "$AT" -name '*.partial-*')" "" "decision ask --supersedes: $1 leaves no partial file behind"
}
supersede_stubbed decision-supersede-close-fails '*/1/log'
check "$ERR" "sdlc-decision: cannot store $AT/1/log" "decision ask --supersedes: a failed close names the old log"
supersede_stubbed decision-supersede-store-fails '*/2/log'
check "$ERR" "sdlc-decision: cannot store $AT/2/log" "decision ask --supersedes: a failed store names the new log"

# The agreement report counts each class's problems from the PR's
# records and from those of each issue of its batch: the issue it closes,
# which the stub pr-view names by URL, and issue 8, which its head branch
# names and it does not close, as a dropped member is.
decision_case analysis-decisions
mkdir -p "$CASE/bin"
cat >"$CASE/bin/pr-view" <<'STUB'
#!/bin/sh
case "$*" in
  *closingIssuesReferences*) echo "https://h.example/o/r/issues/9" ;;
  *headRefName*) echo "issue-8-9-decision-batch" ;;
  *) echo "h.example/o/r#7" ;;
esac
STUB
printf '#!/bin/sh\nexit 1\n' >"$CASE/bin/gh"
printf '#!/bin/sh\nexec "%s" "$@"\n' "$DECISION" >"$CASE/bin/sdlc-decision"
printf '#!/bin/sh\nexec "%s" "$@"\n' "$TEST_DIR/../../git-tools/bin/git-issue-branch" >"$CASE/bin/git-issue-branch"
link_persist "$CASE/bin"
chmod +x "$CASE/bin/pr-view" "$CASE/bin/gh" "$CASE/bin/sdlc-decision" "$CASE/bin/git-issue-branch"
record design-gap
printf 'ok\n' >"$CASE/reply"
decision ask --format text --detail detailed --pr 'h.example/o/r#7' "$CASE/record.yml"
decision answer --pr 'h.example/o/r#7' --decision 1 --pick P1=P1.1 --reply-file "$CASE/reply"
decision ask --format text --detail detailed --pr 'h.example/o/r#7' "$CASE/record.yml"
decision answer --pr 'h.example/o/r#7' --decision 2 --pick P1=P1.2 --reply-file "$CASE/reply"
decision ask --format text --detail detailed --pr 'h.example/o/r#7' "$CASE/record.yml"
decision ask --format text --detail detailed --pr 'h.example/o/r#7' --supersedes 3 "$CASE/record.yml"
record merge-state
decision ask --format text --detail detailed --pr 'h.example/o/r#7' --ruling merge-state=rebase "$CASE/record.yml"
record rebase-conflict
decision ask --format text --detail detailed --issue 'h.example/o/r#9' "$CASE/record.yml"
decision answer --issue 'h.example/o/r#9' --decision 1 --pick P1=P1.1 --reply-file "$CASE/reply"
record loop-cap-reached
decision ask --format text --detail detailed --issue 'h.example/o/r#8' "$CASE/record.yml"
decision answer --issue 'h.example/o/r#8' --decision 1 --pick P1=none --reply-file "$CASE/reply"
OUT=$(PATH="$CASE/bin:$PATH" "$TEST_DIR/../bin/sdlc-orchestrate-analysis" 7 2>"$CASE/err" </dev/null)
check "$?" "0" "analysis: a PR with decision records exits 0"
check_contains "$OUT" "| Answered in free text | Superseded |" "analysis: the agreement table has a superseded column"
check_contains "$OUT" "| design-gap | 4 | 0 | 1 | 1 | 0 | 1 |" \
  "analysis: per class, the questions asked, the resolved, the picks equal to and differing from the recommendation, and the superseded, counted in no pick column"
check_contains "$OUT" "| merge-state | 0 | 1 | 0 | 0 | 0 | 0 |" "analysis: a record a ruling resolved counts as resolved, not asked"
check_contains "$OUT" "| rebase-conflict | 1 | 0 | 1 | 0 | 0 | 0 |" \
  "analysis: a record keyed on an issue the PR closes, which its branch also names, is counted once"
check_contains "$OUT" "| loop-cap-reached | 1 | 0 | 0 | 0 | 1 | 0 |" \
  "analysis: a record keyed on a batch member the PR does not close is counted"
# A closing-issue URL github-ref refuses is reported as a source missing,
# and the issues it reads besides are still counted.
cat >"$CASE/bin/pr-view" <<'STUB'
#!/bin/sh
case "$*" in
  *closingIssuesReferences*) printf '%s\n' "https://h.example/o/r+s/issues/9" "https://h.example/o/r/issues/9" ;;
  *headRefName*) echo "issue-8-9-decision-batch" ;;
  *) echo "h.example/o/r#7" ;;
esac
STUB
OUT=$(PATH="$CASE/bin:$PATH" "$TEST_DIR/../bin/sdlc-orchestrate-analysis" 7 2>"$CASE/err" </dev/null)
check "$?" "0" "analysis: a refused closing-issue URL exits 0"
check_contains "$OUT" "a closing issue of PR #7: github-ref refuses its URL, \`https://h.example/o/r+s/issues/9\`; its decision records are not counted" \
  "analysis: a refused closing-issue URL is reported as missing"
check_contains "$OUT" "| rebase-conflict | 1 | 0 | 1 | 0 | 0 | 0 |" \
  "analysis: beside a refused closing-issue URL, the issue a valid URL names is counted"

# --- unhandled failures in the persist and analysis scripts ---------------
# A command a script does not handle exits through the script's own
# failure exit, naming the command, and never with the command's status.

new_case persist-unhandled
printf 'not a directory\n' >"$CASE/state-file"
XDG_STATE_HOME="$CASE/state-file" "$PERSIST" --pr 'h.example/o/r#7' --mode anchor --round 1 --head-sha abc \
  --round-type code-and-instruction-markdown >/dev/null 2>"$CASE/err" </dev/null
check "$?" "1" "persist: an unwritable state root exits 1, as an unhandled failure does"
check_contains "$(cat "$CASE/err")" "sdlc-agent-result-persist: \`mkdir -p \"\$dir\"\` failed (exit 1)" \
  "persist: the message names the failed command"

new_case analysis-unhandled
mkdir -p "$CASE/bin"
printf '#!/bin/sh\necho "h.example/o/r#7"\n' >"$CASE/bin/pr-view"
printf '#!/bin/sh\nexit 1\n' >"$CASE/bin/gh"
printf '#!/bin/sh\nexit 9\n' >"$CASE/bin/sort"
link_persist "$CASE/bin"
chmod +x "$CASE/bin/pr-view" "$CASE/bin/gh" "$CASE/bin/sort"
PATH="$CASE/bin:$PATH" "$TEST_DIR/../bin/sdlc-orchestrate-analysis" 7 >/dev/null 2>"$CASE/err" </dev/null
check "$?" "1" "analysis: a failing sort exits 1, not sort's 9"
check_contains "$(cat "$CASE/err")" "failed (exit 9)" "analysis: the message names the failed command's status"

# A persist read exiting 3 is a source found missing; any other failure
# of one is the script's.
new_case analysis-persist-status
mkdir -p "$CASE/bin"
printf '#!/bin/sh\necho "h.example/o/r#7"\n' >"$CASE/bin/pr-view"
printf '#!/bin/sh\nexit 1\n' >"$CASE/bin/gh"
printf '#!/bin/sh\ncase "$*" in *"--mode rounds"*) exit 0 ;; esac\nexit 3\n' >"$CASE/bin/sdlc-agent-result-persist"
chmod +x "$CASE/bin/pr-view" "$CASE/bin/gh" "$CASE/bin/sdlc-agent-result-persist"
OUT=$(PATH="$CASE/bin:$PATH" "$TEST_DIR/../bin/sdlc-orchestrate-analysis" 7 2>"$CASE/err" </dev/null)
check "$?" "0" "analysis: persist reads exiting 3 exit 0"
check_contains "$OUT" "every round log: no round of PR #7 has one" "analysis: a round log read exiting 3 is reported missing"
printf '#!/bin/sh\ncase "$*" in *"--mode rounds"*) exit 0 ;; *"--mode print --round 1"*) exit 2 ;; esac\nexit 3\n' \
  >"$CASE/bin/sdlc-agent-result-persist"
PATH="$CASE/bin:$PATH" "$TEST_DIR/../bin/sdlc-orchestrate-analysis" 7 >/dev/null 2>"$CASE/err" </dev/null
check "$?" "1" "analysis: a round log read failing otherwise exits 1"
check_contains "$(cat "$CASE/err")" "\`sdlc-agent-result-persist --pr h.example/o/r#7 --mode print --round 1\` failed (exit 2)" \
  "analysis: the message names the persist call"
printf '#!/bin/sh\ncase "$*" in *"--mode rounds"*) exit 0 ;; *print-round-records*) exit 1 ;; esac\nexit 3\n' \
  >"$CASE/bin/sdlc-agent-result-persist"
PATH="$CASE/bin:$PATH" "$TEST_DIR/../bin/sdlc-orchestrate-analysis" 7 >/dev/null 2>"$CASE/err" </dev/null
check "$?" "1" "analysis: a records read failing otherwise exits 1"
check_contains "$(cat "$CASE/err")" "--mode print-round-records --round 0\` failed (exit 1)" \
  "analysis: the message names the records read"

# State at both layout paths is refused with exit 3 by every persist mode,
# and that refusal is a failure here, never a source found missing.
new_case analysis-both-paths
mkdir -p "$CASE/bin" "$XDG_STATE_HOME/sdlc/o/r/pr7/round0" "$XDG_STATE_HOME/sdlc/h.example/o/r"
printf '%s\n' "$SEED" >"$XDG_STATE_HOME/sdlc/o/r/pr7/round0/records"
printf '#!/bin/sh\necho "h.example/o/r#7"\n' >"$CASE/bin/pr-view"
printf '#!/bin/sh\nexit 1\n' >"$CASE/bin/gh"
link_persist "$CASE/bin"
chmod +x "$CASE/bin/pr-view" "$CASE/bin/gh"
OUT=$(PATH="$CASE/bin:$PATH" "$TEST_DIR/../bin/sdlc-orchestrate-analysis" 7 2>"$CASE/err" </dev/null)
check "$?:$OUT" "1:" "analysis: state at both layout paths exits 1 and writes no report"
check_contains "$(cat "$CASE/err")" "is at both $XDG_STATE_HOME/sdlc/o/r and $XDG_STATE_HOME/sdlc/h.example/o/r" \
  "analysis: persist's refusal reaches stderr"
check_contains "$(cat "$CASE/err")" "\`sdlc-agent-result-persist --pr h.example/o/r#7 --mode rounds\` failed (exit 3)" \
  "analysis: the message names the persist call"

# --- sdlc's PR reads -------------------------------------------------------
# A stub gh serves a case's pr.json for every `gh pr view` and records the
# call; a case that touches `gh-fails` makes it fail. A recording
# sdlc-agent-result-persist hands every call to the real one.

# pr_case <name> <json>: a case whose PR is <json>.
pr_case() {
  new_case "$1"
  mkdir -p "$CASE/bin"
  printf '%s\n' "$2" >"$CASE/pr.json"
  origin_checkout
  cat >"$CASE/bin/gh" <<STUB
#!/bin/sh
case "\$1 \$2" in "repo view") echo https://h.example/o/r; exit 0 ;; esac
echo "gh \$*" >>"$CASE/calls"
if [ -f "$CASE/gh-fails" ]; then echo "stub gh: refused" >&2; exit 1; fi
cat "$CASE/pr.json"
STUB
  cat >"$CASE/bin/sdlc-agent-result-persist" <<STUB
#!/bin/sh
echo "persist \$*" >>"$CASE/calls"
exec "$PERSIST" "\$@"
STUB
  chmod +x "$CASE/bin/gh" "$CASE/bin/sdlc-agent-result-persist"
}

# pr_read <script> <args...>: runs one of the scripts with the stubs on
# PATH from the case's checkout of h.example/o/r, leaving OUT, ERR, RC and
# CALLS. The stub gh resolves origin's URL and records no call for it.
pr_read() {
  local script=$1
  shift
  OUT=$(cd "$CASE/repo" && PATH="$CASE/bin:$PATH" "$TEST_DIR/../bin/$script" "$@" 2>"$CASE/err" </dev/null)
  RC=$?
  ERR=$(cat "$CASE/err")
  CALLS=$(cat "$CASE/calls" 2>/dev/null)
}

for script in sdlc-pr-round sdlc-pr-adjustments sdlc-fixer-brief sdlc-records-chain; do
  check "$([ -x "$TEST_DIR/../bin/$script" ] && echo yes)" "yes" "$script is executable"
done

# The reviews a PR can carry. A stamped one has a verdict line above its
# stamp, as pr-review-submit posts it; a legacy one is a pipeline review
# from before the stamp; the code-scanning and human ones are neither.
# Each takes the day of the month it was submitted on, and a stamped one
# the round its stamp names.
stamped_review() {
  printf '{"submittedAt": "2026-01-%02dT00:00:00Z", "body": "APPROVED\\n\\n<!-- sdlc:review-round %s -->\\n\\n## Verdicts\\n\\n## Review method"}' "$1" "$2"
}
legacy_review() {
  printf '{"submittedAt": "2026-01-%02dT00:00:00Z", "body": "APPROVED\\n\\n## Verdicts\\n\\n- APPROVED\\n\\n## Review method\\n\\nHead abc."}' "$1"
}
scanning_review() {
  printf '{"submittedAt": "2026-01-%02dT00:00:00Z", "author": {"login": "github-advanced-security"}, "body": ""}' "$1"
}
human_review() {
  printf '{"submittedAt": "2026-01-%02dT00:00:00Z", "body": "## Verdicts are mine to give\\nLooks good."}' "$1"
}
# An independent pass's review carries its marker beside both headings a
# legacy pipeline review has, and is not a pipeline review. A stamped one
# also carries, in the detail it transcribes, a stamp naming the round
# given, and is not one either.
independent_review() {
  printf '{"submittedAt": "2026-01-%02dT00:00:00Z", "body": "COMMENTED\\n\\nPASS\\n\\n<!-- sdlc:independent-review 1 1:code-review -->\\n\\n## Verdicts\\n\\n## Review method"}' "$1"
}
independent_stamped_review() {
  printf '{"submittedAt": "2026-01-%02dT00:00:00Z", "body": "COMMENTED\\n\\nPASS\\n\\n<!-- sdlc:independent-review 1 1:code-review -->\\n\\n<!-- sdlc:review-round %s -->"}' "$1" "$2"
}

# logs <round>...: gives each round a log. posted <round>...: gives each
# round a log and a review file.
logs() {
  local n
  for n in "$@"; do
    mkdir -p "$XDG_STATE_HOME/sdlc/h.example/o/r/pr7/round$n"
    printf 'anchor 2026-01-01T00:00:00Z abc code-and-instruction-markdown\n' \
      >"$XDG_STATE_HOME/sdlc/h.example/o/r/pr7/round$n/log"
  done
}
posted() {
  local n
  logs "$@"
  for n in "$@"; do
    printf '## Verdicts\n' >"$XDG_STATE_HOME/sdlc/h.example/o/r/pr7/round$n/review"
  done
}

# reviews <review>...: prints a PR's JSON carrying those reviews.
reviews() {
  local IFS=,
  printf '{"reviews": [%s]}' "$*"
}

pr_case round-none '{"reviews": []}'
pr_read sdlc-pr-round 'h.example/o/r#7'
check "$RC:$OUT" "0:1" "pr-round: no review makes round 1"
check "$CALLS" "gh pr view 7 --repo h.example/o/r --json reviews
persist --mode rounds --pr h.example/o/r#7" "pr-round: reads the reviews of the reference's PR, then its rounds"

pr_case round-scanning "$(reviews "$(scanning_review 1)")"
pr_read sdlc-pr-round 'h.example/o/r#7'
check "$RC:$OUT" "0:1" "pr-round: no logs and a code-scanning review make round 1"

pr_case round-one-to-three "$(reviews "$(stamped_review 1 1)" "$(stamped_review 2 2)" "$(stamped_review 3 3)")"
posted 1 2 3
pr_read sdlc-pr-round 'h.example/o/r#7'
check "$RC:$OUT" "0:4" "pr-round: logs 1 to 3 all posted make round 4"

given=("$(scanning_review 1)")
for n in 2 3 4 5 6 7 8 9 10; do
  given+=("$(stamped_review "$n" "$n")")
done
pr_case round-two-to-ten "$(reviews "${given[@]}")"
posted 2 3 4 5 6 7 8 9 10
pr_read sdlc-pr-round 'h.example/o/r#7'
check "$RC:$OUT" "0:11" "pr-round: logs 2 to 10 all posted, a code-scanning review first, make round 11"
logs 11
pr_read sdlc-pr-round 'h.example/o/r#7'
check "$RC:$OUT" "0:11" "pr-round: logs 2 to 10 posted and 11 begun make round 11"

pr_case round-gap "$(reviews "$(stamped_review 1 1)" "$(stamped_review 2 2)" "$(human_review 3)" \
  "$(stamped_review 4 4)" "$(stamped_review 5 5)")"
posted 1 2 4 5
pr_read sdlc-pr-round 'h.example/o/r#7'
check "$RC:$OUT" "0:6" "pr-round: logs 1, 2, 4 and 5 all posted make round 6"

pr_case round-gap-begun "$(reviews "$(stamped_review 1 1)" "$(stamped_review 2 2)")"
posted 1 2
logs 4
pr_read sdlc-pr-round 'h.example/o/r#7'
check "$RC:$OUT" "0:4" "pr-round: logs 1 and 2 posted and 4 begun make round 4"

given=()
for n in 1 2 3 4 5 6 7 8 9; do
  given+=("$(legacy_review "$n")")
done
pr_case round-placeholder "$(reviews "${given[@]}")"
logs 1
posted 2 3 4 5 6 7 8 9 10
pr_read sdlc-pr-round 'h.example/o/r#7'
check "$RC:$OUT" "0:11" "pr-round: unstamped, a placeholder round 1 with 2 to 10 posted makes round 11"

pr_case round-stamped-no-state "$(reviews "$(stamped_review 1 2)" "$(stamped_review 2 3)")"
pr_read sdlc-pr-round 'h.example/o/r#7'
check "$RC:$OUT" "0:4" "pr-round: stamped reviews with no local state number from the highest stamp"

pr_case round-legacy-no-state "$(reviews "$(legacy_review 1)" "$(legacy_review 2)")"
pr_read sdlc-pr-round 'h.example/o/r#7'
check "$RC:$OUT" "0:3" "pr-round: unstamped, fewer rounds holding a review than pipeline reviews make P + 1"

pr_case round-human "$(reviews "$(legacy_review 1)" "$(human_review 2)" "$(legacy_review 3)")"
posted 1 2
pr_read sdlc-pr-round 'h.example/o/r#7'
check "$RC:$OUT" "0:3" "pr-round: a human review with neither stamp nor headings does not shift the number"

pr_case round-independent "$(reviews "$(legacy_review 1)" "$(independent_review 2)" "$(legacy_review 3)")"
posted 1 2
pr_read sdlc-pr-round 'h.example/o/r#7'
check "$RC:$OUT" "0:3" "pr-round: an independent pass's review carrying both headings does not shift the number"

pr_case round-independent-stamped "$(reviews "$(stamped_review 1 1)" "$(stamped_review 2 2)" "$(independent_stamped_review 3 9)")"
posted 1 2
pr_read sdlc-pr-round 'h.example/o/r#7'
check "$RC:$OUT" "0:3" "pr-round: an independent pass's review carrying a stamp line does not set the round"

pr_case round-independent-stamped-only "$(reviews "$(legacy_review 1)" "$(independent_stamped_review 2 9)")"
posted 1
pr_read sdlc-pr-round 'h.example/o/r#7'
check "$RC:$OUT" "0:2" "pr-round: an independent pass's stamp line does not stand in for a pipeline review's stamp"

pr_case round-state-fails "$(reviews "$(legacy_review 1)")"
posted 1
printf '#!/bin/sh\necho "stub persist: refused" >&2\nexit 2\n' >"$CASE/bin/sdlc-agent-result-persist"
pr_read sdlc-pr-round 'h.example/o/r#7'
check "$RC:$OUT" "1:" "pr-round: a failed rounds read exits 1"
check_contains "$ERR" "stub persist: refused" "pr-round: the state read's own error passes through"
printf '#!/bin/sh\ncase "$*" in *print-review*) echo "stub persist: refused" >&2; exit 2 ;; esac\nexec "%s" "$@"\n' \
  "$PERSIST" >"$CASE/bin/sdlc-agent-result-persist"
pr_read sdlc-pr-round 'h.example/o/r#7'
check "$RC:$OUT" "1:" "pr-round: a failed review read exits 1"
check_contains "$ERR" "sdlc-pr-round: sdlc-agent-result-persist --mode print-review --round 1 failed (exit 2)" \
  "pr-round: the script's line names the review read"
# The status alone tells an absent review from a failed read.
printf '#!/bin/sh\ncase "$*" in *print-review*) echo "stub persist: no round review at x" >&2; exit 1 ;; esac\nexec "%s" "$@"\n' \
  "$PERSIST" >"$CASE/bin/sdlc-agent-result-persist"
pr_read sdlc-pr-round 'h.example/o/r#7'
check "$RC:$OUT" "1:" "pr-round: a review read exiting 1 fails, whatever its message says"
printf '#!/bin/sh\ncase "$*" in *print-review*) echo "stub persist: absent" >&2; exit 3 ;; esac\nexec "%s" "$@"\n' \
  "$PERSIST" >"$CASE/bin/sdlc-agent-result-persist"
pr_read sdlc-pr-round 'h.example/o/r#7'
check "$RC:$OUT" "0:2" "pr-round: a review read exiting 3 is an absent review, whatever its message says"

pr_case round-refs '{"reviews": []}'
for bad in 'h.example/o/r/x#7' 'h.example/o/..#7' 'h.example/o/r#' 'https://h.example/o/r/issues/7'; do
  pr_read sdlc-pr-round "$bad"
  check "$RC:$CALLS" "2:" "pr-round: \`$bad\` is a usage error that reads nothing"
done
# A short form takes its repository from the checkout's origin, and every
# form reads the same PR, by its canonical reference.
for given in 7 '#7' 'r#7' 'o/r#7' 'https://h.example/o/r/pull/7'; do
  pr_case "round-form-$(printf '%s' "$given" | tr -c 'A-Za-z0-9' '_')" '{"reviews": []}'
  pr_read sdlc-pr-round "$given"
  check "$RC:$OUT:$CALLS" "0:1:gh pr view 7 --repo h.example/o/r --json reviews
persist --mode rounds --pr h.example/o/r#7" "pr-round: \`$given\` reads h.example/o/r#7"
done

pr_case round-gh-fails '{"reviews": []}'
touch "$CASE/gh-fails"
pr_read sdlc-pr-round 'h.example/o/r#7'
check "$RC" "1" "pr-round: a failed gh read exits 1"
check_contains "$ERR" "stub gh: refused" "pr-round: gh's own error passes through"
check_contains "$ERR" "sdlc-pr-round: gh pr view of h.example/o/r#7 failed (exit 1)" "pr-round: the script's line names the read"

pr_case round-unhandled '{"reviews": []}'
printf '#!/bin/sh\nexit 9\n' >"$CASE/bin/jq"
chmod +x "$CASE/bin/jq"
pr_read sdlc-pr-round 'h.example/o/r#7'
check "$RC:$OUT" "1:" "pr-round: an unhandled failure exits 1, not the command's 9"
check_contains "$ERR" "failed (exit 9)" "pr-round: the message names the failed command's status"

# Comments out of order, so every read must sort them by createdAt.
BRIEF_OLD='<!-- sdlc:fixer-brief -->\nPR h.example/o/r#7, round 1.\nFindings to address: one'
BRIEF_NEW='<!-- sdlc:fixer-brief -->\r\nPR h.example/o/r#7, round 2.'
pr_case brief "{\"comments\": [
  {\"createdAt\": \"2026-01-03T00:00:00Z\", \"body\": \"$BRIEF_NEW\"},
  {\"createdAt\": \"2026-01-01T00:00:00Z\", \"body\": \"$BRIEF_OLD\"},
  {\"createdAt\": \"2026-01-02T00:00:00Z\", \"body\": \"A human remark\"}]}"
pr_read sdlc-fixer-brief 'h.example/o/r#7'
check "$RC" "0" "fixer-brief: exit 0 when the most recent comment is a brief"
check "$OUT" "$(printf '<!-- sdlc:fixer-brief -->\r\nPR h.example/o/r#7, round 2.')" \
  "fixer-brief: prints that comment's body, a web-form carriage return and all"
check "$CALLS" "gh pr view 7 --repo h.example/o/r --json comments" "fixer-brief: reads the PR's comments"

pr_read sdlc-fixer-brief --all 'h.example/o/r#7'
check "$RC" "0" "fixer-brief --all: exit 0"
check "$OUT" "$(printf -- '--- comment 2026-01-01T00:00:00Z ---\n<!-- sdlc:fixer-brief -->\nPR h.example/o/r#7, round 1.\nFindings to address: one\n--- comment 2026-01-03T00:00:00Z ---\n<!-- sdlc:fixer-brief -->\r\nPR h.example/o/r#7, round 2.')" \
  "fixer-brief --all: every brief, oldest first, each under its comment line"

BRIEF_SIGNED='<!-- sdlc:fixer-brief -->\nPR h.example/o/r#7, round 1.\n\nPosted by orchestrate for Test User'
pr_case brief-signed "{\"comments\": [
  {\"createdAt\": \"2026-01-01T00:00:00Z\", \"body\": \"$BRIEF_SIGNED\"}]}"
pr_read sdlc-fixer-brief 'h.example/o/r#7'
check "$RC:$OUT" "0:$(printf '<!-- sdlc:fixer-brief -->\nPR h.example/o/r#7, round 1.\n\nPosted by orchestrate for Test User')" \
  "fixer-brief: a signed brief is read as an unsigned one, its signature printed with it"

pr_case brief-not-last "{\"comments\": [
  {\"createdAt\": \"2026-01-01T00:00:00Z\", \"body\": \"$BRIEF_OLD\"},
  {\"createdAt\": \"2026-01-02T00:00:00Z\", \"body\": \"Review adjustments for round 1:\\n- T3 rejected\"}]}"
pr_read sdlc-fixer-brief 'h.example/o/r#7'
check "$RC:$OUT" "3:" "fixer-brief: exit 3 and nothing on stdout when the most recent comment is no brief"
check_contains "$ERR" "Its first line is: Review adjustments for round 1:" "fixer-brief: stderr quotes that comment's first line"

pr_case brief-no-comment '{"comments": []}'
pr_read sdlc-fixer-brief 'h.example/o/r#7'
check "$RC:$OUT" "3:" "fixer-brief: exit 3 on a PR with no comment"
pr_read sdlc-fixer-brief --all 'h.example/o/r#7'
check "$RC:$OUT" "0:" "fixer-brief --all: no brief prints nothing and exits 0"

pr_case brief-usage '{"comments": []}'
pr_read sdlc-fixer-brief --every 'h.example/o/r#7'
check "$RC:$CALLS" "2:" "fixer-brief: an unknown flag is a usage error that reads nothing"

# chunk <day> <marker>: prints one comment's JSON, created on 2026-01-0<day>,
# whose first line is the records marker carrying <marker>, as
# `<first>-<last> <i>/<N>` or, in the old form, `<i>/<N>`.
chunk() { printf '{"createdAt": "2026-01-0%sT00:00:00Z", "body": "<!-- sdlc:theorem-records %s -->\\ndetail"}' "$1" "$2"; }
pr_case chain-complete "{\"comments\": [$(chunk 4 '1-3 3/3'), $(chunk 2 '1-3 1/3'), $(chunk 1 '1-3 2/3'),
  $(chunk 3 '1-2 1/2'),
  {\"createdAt\": \"2026-01-05T00:00:00Z\", \"body\": \"<!-- sdlc:theorem-records 1-3 i/N --> prose\"}]}"
pr_read sdlc-records-chain 'h.example/o/r#7'
check "$RC:$OUT" "0:complete${TAB}1-3${TAB}3" "records-chain: markers covering 1..N print complete with the chain's range and exit 0"

pr_case chain-two "{\"comments\": [$(chunk 3 '4-5 2/2'), $(chunk 1 '1-3 1/1'), $(chunk 2 '4-5 1/2'),
  $(chunk 4 '6-6 1/2')]}"
pr_read sdlc-records-chain 'h.example/o/r#7'
check "$RC:$OUT" "0:complete${TAB}1-3${TAB}1
complete${TAB}4-5${TAB}2" "records-chain: one line per complete chain, oldest first, a partial chain beside them left out"

pr_case chain-same-total "{\"comments\": [$(chunk 1 '1-3 1/2'), $(chunk 2 '4-5 2/2')]}"
pr_read sdlc-records-chain 'h.example/o/r#7'
check "$RC:$OUT" "3:partial${TAB}1-3${TAB}1/2
partial${TAB}4-5${TAB}2/2" "records-chain: chunks of two chains with the same total never form one complete chain"

pr_case chain-old-form "{\"comments\": [$(chunk 2 2/2), $(chunk 1 1/2)]}"
pr_read sdlc-records-chain 'h.example/o/r#7'
check "$RC:$OUT" "0:complete${TAB}-${TAB}2" "records-chain: a complete chain of the old form prints - as its range"

pr_case chain-partial "{\"comments\": [$(chunk 2 '1-2 2/3'), $(chunk 1 '1-2 1/3')]}"
pr_read sdlc-records-chain 'h.example/o/r#7'
check "$RC" "3" "records-chain: an incomplete chain exits 3"
check "$OUT" "partial${TAB}1-2${TAB}1/3
partial${TAB}1-2${TAB}2/3" "records-chain: one partial line per marker, oldest first"

pr_case chain-none '{"comments": [{"createdAt": "2026-01-01T00:00:00Z", "body": "hello"}]}'
pr_read sdlc-records-chain 'h.example/o/r#7'
check "$RC:$OUT" "3:" "records-chain: no marker prints nothing and exits 3"

# The adjustment cut. Each case's PR carries a fixer brief, a records
# chunk in each marker form and one adjustment, all after the cut, and
# one other comment, which falls before the cut in some cases and after
# it in others.

# adjust_json <reviews> <other body>: prints such a PR's JSON, its reviews
# the JSON array <reviews> and its other comment's body <other body>.
adjust_json() {
  printf '{"createdAt": "2026-01-01T00:00:00Z", "reviews": %s, "comments": [
    {"createdAt": "2026-01-05T00:00:00Z", "body": "Review adjustments for round 1:\\n- T2 rejected"},
    {"createdAt": "2026-01-04T00:00:00Z", "body": "<!-- sdlc:fixer-brief -->\\nFindings"},
    {"createdAt": "2026-01-04T12:00:00Z", "body": "<!-- sdlc:theorem-records 1/1 -->\\ndetail"},
    {"createdAt": "2026-01-04T18:00:00Z", "body": "<!-- sdlc:theorem-records 1-2 1/1 -->\\ndetail"},
    {"createdAt": "2026-01-02T00:00:00Z", "body": "%s"}]}' "$1" "$2"
}
ADJUSTMENT="--- comment 2026-01-05T00:00:00Z ---
Review adjustments for round 1:
- T2 rejected"

pr_case adjust-review "$(adjust_json '[{"submittedAt": "2026-01-03T00:00:00Z", "body": "<!-- sdlc:review-round 2 -->"},
  {"submittedAt": "2026-01-02T12:00:00Z", "body": "<!-- sdlc:review-round 1 -->"}]' 'before the review')"
pr_read sdlc-pr-adjustments --pr 'h.example/o/r#7' --round 3
check "$RC" "0" "pr-adjustments: exit 0"
check "$OUT" "$ADJUSTMENT" "pr-adjustments: cuts at the newest pipeline review, and returns no marker comment"
check "$CALLS" "gh pr view 7 --repo h.example/o/r --json reviews,comments,createdAt" \
  "pr-adjustments: with a pipeline review, reads the PR alone"

pr_case adjust-requested-changes "$(adjust_json '[{"submittedAt": "2026-01-03T00:00:00Z", "body": "<!-- sdlc:review-round 2 -->"}]' \
  'All fixed.\r\n<!-- sdlc:requested-changes https://h.example/o/r/pull/7#pullrequestreview-9 -->\r\n\r\nPosted by orchestrate for Test User' |
  jq '.comments[4].createdAt = "2026-01-06T00:00:00Z"')"
pr_read sdlc-pr-adjustments --pr 'h.example/o/r#7' --round 3
check "$OUT" "$ADJUSTMENT" "pr-adjustments: a comment with a requested-changes marker line is not an adjustment"

pr_case adjust-scanning "$(adjust_json "[$(legacy_review 1), $(scanning_review 3)]" 'before the code-scanning review')"
pr_read sdlc-pr-adjustments --pr 'h.example/o/r#7' --round 2
check "$OUT" "--- comment 2026-01-02T00:00:00Z ---
before the code-scanning review
$ADJUSTMENT" "pr-adjustments: a code-scanning review after a comment leaves the comment in the adjustments"

for kind in headings stamp; do
  if [ "$kind" = headings ]; then
    independent=$(independent_review 3)
  else
    independent=$(independent_stamped_review 3 2)
  fi
  pr_case "adjust-independent-$kind" "$(adjust_json "[$(legacy_review 1), $independent]" 'before the independent review')"
  pr_read sdlc-pr-adjustments --pr 'h.example/o/r#7' --round 2
  check "$OUT" "--- comment 2026-01-02T00:00:00Z ---
before the independent review
$ADJUSTMENT" "pr-adjustments: an independent pass's review carrying a marker and the $kind does not set the cut"
done

pr_case adjust-log "$(adjust_json '[]' 'before the log ends')"
mkdir -p "$XDG_STATE_HOME/sdlc/h.example/o/r/pr7/round1"
printf 'anchor 2026-01-02T06:00:00Z abc\nspawn T1 disprove 2026-01-03T00:00:00Z theorem-disprover default default\n' \
  >"$XDG_STATE_HOME/sdlc/h.example/o/r/pr7/round1/log"
pr_read sdlc-pr-adjustments --pr 'h.example/o/r#7' --round 2
check "$OUT" "$ADJUSTMENT" "pr-adjustments: with no review, cuts at the newest instant in the round below's log"
check_contains "$CALLS" "persist --mode print --pr h.example/o/r#7 --round 1" \
  "pr-adjustments: reads that log through sdlc-agent-result-persist --mode print"

pr_case adjust-seed "$(adjust_json "[$(scanning_review 3), $(human_review 3)]" 'after the PR opened')"
pr_read sdlc-pr-adjustments --pr 'h.example/o/r#7' --round 1
check "$RC" "0" "pr-adjustments: round 1 with no pipeline review exits 0"
check "$OUT" "--- comment 2026-01-02T00:00:00Z ---
after the PR opened
$ADJUSTMENT" "pr-adjustments: with no pipeline review and no log below, ignores the other reviews and cuts at the PR's createdAt"

pr_case adjust-seed-log "$(adjust_json '[]' 'after the PR opened')"
mkdir -p "$XDG_STATE_HOME/sdlc/h.example/o/r/pr7/round0"
printf 'spawn list generate 2026-01-03T00:00:00Z theorem-generator default medium\n' \
  >"$XDG_STATE_HOME/sdlc/h.example/o/r/pr7/round0/log"
pr_read sdlc-pr-adjustments --pr 'h.example/o/r#7' --round 1
check "$OUT" "--- comment 2026-01-02T00:00:00Z ---
after the PR opened
$ADJUSTMENT" "pr-adjustments: round 1 cuts at the PR's createdAt past a round-0 log"
check "$CALLS" "gh pr view 7 --repo h.example/o/r --json reviews,comments,createdAt" \
  "pr-adjustments: round 1 reads no round-0 log"

pr_case adjust-empty-log "$(adjust_json '[]' 'after the PR opened')"
mkdir -p "$XDG_STATE_HOME/sdlc/h.example/o/r/pr7/round1"
: >"$XDG_STATE_HOME/sdlc/h.example/o/r/pr7/round1/log"
pr_read sdlc-pr-adjustments --pr 'h.example/o/r#7' --round 2
check "$OUT" "--- comment 2026-01-02T00:00:00Z ---
after the PR opened
$ADJUSTMENT" "pr-adjustments: an empty log below cuts at the PR's createdAt"

# The status alone tells an absent log from a failed read.
pr_case adjust-log-status "$(adjust_json '[]' 'after the PR opened')"
printf '#!/bin/sh\ncase "$*" in *"--mode rounds"*) exit 0 ;; esac\necho "stub persist: absent" >&2\nexit 3\n' \
  >"$CASE/bin/sdlc-agent-result-persist"
pr_read sdlc-pr-adjustments --pr 'h.example/o/r#7' --round 2
check "$RC" "0" "pr-adjustments: a log read exiting 3 is an absent log, whatever its message says"
check "$OUT" "--- comment 2026-01-02T00:00:00Z ---
after the PR opened
$ADJUSTMENT" "pr-adjustments: an absent log below cuts at the PR's createdAt"
printf '#!/bin/sh\ncase "$*" in *"--mode rounds"*) exit 0 ;; esac\necho "stub persist: no round log at x" >&2\nexit 1\n' \
  >"$CASE/bin/sdlc-agent-result-persist"
pr_read sdlc-pr-adjustments --pr 'h.example/o/r#7' --round 2
check "$RC:$OUT" "1:" "pr-adjustments: a log read exiting 1 fails, whatever its message says"
check_contains "$ERR" "sdlc-agent-result-persist --mode print --round 1 failed (exit 1)" \
  "pr-adjustments: the script's line names the log read"

# State at both layout paths is refused with exit 3 by every persist mode,
# and that refusal is a failure here, never an absent log.
pr_case adjust-both-paths "$(adjust_json '[]' 'after the PR opened')"
mkdir -p "$XDG_STATE_HOME/sdlc/o/r/pr7/round1" "$XDG_STATE_HOME/sdlc/h.example/o/r"
printf 'anchor 2026-01-02T06:00:00Z abc\n' >"$XDG_STATE_HOME/sdlc/o/r/pr7/round1/log"
pr_read sdlc-pr-adjustments --pr 'h.example/o/r#7' --round 2
check "$RC:$OUT" "1:" "pr-adjustments: state at both layout paths fails"
check_contains "$ERR" "is at both $XDG_STATE_HOME/sdlc/o/r and $XDG_STATE_HOME/sdlc/h.example/o/r" \
  "pr-adjustments: persist's refusal reaches stderr"
check_contains "$ERR" "sdlc-agent-result-persist --mode rounds failed" "pr-adjustments: the script's line names the persist call"

pr_case adjust-usage "$(adjust_json '[]' 'x')"
for args in "--pr h.example/o/r#7" "--round 2" "--pr h.example/o/r#7 --round 0" "--pr h.example/o/r#7 --round two" \
  "--pr h.example/o/r# --round 2" "--pr h.example/o/r#7 --round 2 --full"; do
  read -r -a argv <<<"$args"
  pr_read sdlc-pr-adjustments "${argv[@]}"
  check "$RC:$CALLS" "2:" "pr-adjustments: \`$args\` is a usage error that reads nothing"
done

# --- the review-detail chain ------------------------------------------------
# sdlc-pr-post-theorem-records runs against the real
# sdlc-agent-result-persist and a state root of the case's own, with a
# stub sdlc-records-chain answering from the case's chain and chain-rc
# files and a stub pr-comment that keeps each body it is handed, under
# signed/ as it was handed and under posted/ with its signature and the
# blank line above it taken off. The real sdlc-posted-by signs each chunk,
# asking a stub github-whoami ahead of the real one for the name. PATH
# holds the stubs, github-ref and the system directories alone, so no real
# pr-comment is reachable and bash is the one /usr/bin/env finds there.

POST="$TEST_DIR/../bin/sdlc-pr-post-theorem-records"
POST_PATH_TAIL=$GITHUB_TOOLS_BIN:/usr/bin:/bin
PR_DIR_REL=sdlc/h.example/o/r/pr7
POST_SIGNATURE='Posted by pr-finalizer for Test User'

# post_case <name> [<chain lines> <chain exit>]: a case whose PR carries
# the chains sdlc-records-chain reports, by default none. Its pr-comment
# refuses the post numbered in the case's comment-fails-at file, when the
# case writes one, and its github-whoami exits 3 when the case writes a
# whoami-fails file.
post_case() {
  new_case "$1"
  mkdir -p "$CASE/bin" "$CASE/posted" "$CASE/signed"
  cat >"$CASE/bin/github-whoami" <<STUB
#!/bin/sh
if [ -e "$CASE/whoami-fails" ]; then echo "no name resolved"; exit 3; fi
echo "Test User"
STUB
  printf '#!/bin/sh\nexec "%s" "$@"\n' "$TEST_DIR/../bin/sdlc-posted-by" >"$CASE/bin/sdlc-posted-by"
  chmod +x "$CASE/bin/github-whoami" "$CASE/bin/sdlc-posted-by"
  printf '%s' "${2-}" >"$CASE/chain"
  printf '%s' "${3-3}" >"$CASE/chain-rc"
  cat >"$CASE/bin/sdlc-records-chain" <<STUB
#!/bin/sh
echo "records-chain \$*" >>"$CASE/calls"
[ -s "$CASE/chain" ] && cat "$CASE/chain" && echo
exit \$(cat "$CASE/chain-rc")
STUB
  cat >"$CASE/bin/pr-comment" <<STUB
#!/bin/sh
n=\$(( \$(ls "$CASE/posted" | wc -l) + 1 ))
if [ "\$n" = "\$(cat "$CASE/comment-fails-at" 2>/dev/null)" ]; then echo "stub pr-comment: refused" >&2; exit 1; fi
cp "\$3" "$CASE/signed/\$n"
awk '{ l[NR] = \$0 } END { n = NR; if (n && index(l[n], "Posted by ") == 1) n--; if (n && l[n] == "") n--; for (i = 1; i <= n; i++) print l[i] }' "\$3" >"$CASE/posted/\$n"
echo "pr-comment \$1 \$2" >>"$CASE/calls"
echo "https://h.example/o/r/pull/7#issuecomment-\$n"
STUB
  link_persist "$CASE/bin"
  chmod +x "$CASE/bin/sdlc-records-chain" "$CASE/bin/pr-comment"
}

# state_file <round>/<file> <bytes> [<first line>]: writes a state file
# of <bytes> bytes, its last newline included, opening with <first line>
# and filled with x, and gives its round a log.
state_file() {
  local at="$XDG_STATE_HOME/$PR_DIR_REL/$1" fill=$(($2 - 1))
  mkdir -p "${at%/*}"
  [ -e "${at%/*}/log" ] || printf 'anchor 2026-01-01T00:00:00Z abc\n' >"${at%/*}/log"
  {
    if [ -n "${3-}" ]; then
      printf '%s\n' "$3"
      fill=$((fill - ${#3} - 1))
    fi
    head -c "$fill" /dev/zero | tr '\0' x
    printf '\n'
  } >"$at"
}

# post <args...>: runs the script with the stubs on PATH, leaving OUT,
# ERR, RC, CALLS and POSTED, the number of bodies pr-comment was handed.
post() {
  OUT=$(PATH="$CASE/bin:$POST_PATH_TAIL" "$POST" "$@" 2>"$CASE/err" </dev/null)
  RC=$?
  ERR=$(cat "$CASE/err")
  CALLS=$(cat "$CASE/calls" 2>/dev/null)
  POSTED=$(find "$CASE/posted" -type f | wc -l | tr -d ' ')
}

# posted_headers <n>: the marker line and the headings of posted body <n>.
posted_headers() {
  grep -E '^(<!-- sdlc:theorem-records|## )' "$CASE/posted/$1"
}

check "$([ -x "$POST" ] && echo yes)" "yes" "sdlc-pr-post-theorem-records is executable"

new_case print-root
OUT=$("$PERSIST" --mode print-root --pr 'h.example/o/r#7' 2>"$CASE/err" </dev/null)
check "$?:$OUT" "0:$XDG_STATE_HOME/$PR_DIR_REL/
\${XDG_STATE_HOME:-\$HOME/.local/state}/$PR_DIR_REL/" "persist print-root: prints the PR's state root, expanded then as its signpost"
check "$([ -e "$XDG_STATE_HOME/sdlc" ] && echo made || echo absent)" "absent" "persist print-root: creates nothing"
"$PERSIST" --mode print-root --pr 'h.example/o/r#7' --round 1 >/dev/null 2>"$CASE/err" </dev/null
check "$?" "2" "persist print-root: --round is refused"

# unfixed_round <dir> <type> <id:state>...: writes round directory <dir>
# under PR 7's state, its log anchored as <type> and its records holding
# one record per <id:state>, the state left out for an empty one.
unfixed_round() {
  local at="$XDG_STATE_HOME/$PR_DIR_REL/$1" type=$2 pair sep=
  shift 2
  mkdir -p "$at"
  printf 'anchor 2026-01-01T00:00:00Z abc %s\n' "$type" >"$at/log"
  : >"$at/records"
  for pair in "$@"; do
    printf '%sT%s\nclaim: c\nissues: #1\nsettle-mode: semantic\npointers: a.md\n' "$sep" "${pair%%:*}" >>"$at/records"
    [ -z "${pair#*:}" ] || printf 'state: %s\n' "${pair#*:}" >>"$at/records"
    sep=$'\n'
  done
}

new_case unfixed
OUT=$("$PERSIST" --mode unfixed --pr 'h.example/o/r#7' 2>"$CASE/err" </dev/null)
check "$?:$OUT" "0:" "persist unfixed: a PR with no records prints nothing and exits 0"
check "$([ -e "$XDG_STATE_HOME/sdlc" ] && echo made || echo absent)" "absent" "persist unfixed: creates nothing"
# T1 stays disproved through code rounds 1, 2 and 4, rounds 3 and 6 being
# documentation rounds and round 5 voided; T2 survives in round 2; T4 is
# unsettled in round 4; T5 stays disproved through both documentation
# rounds; T6 and T7 are disproved first in the newest round of their
# type; and the seed's T1, which holds no state, is not read.
unfixed_round round0 code-and-instruction-markdown 1: 2:
unfixed_round round1 code-and-instruction-markdown 1:disproved 2:disproved 3:retired
unfixed_round round2 code-and-instruction-markdown 1:disproved 2:retired 4:disproved
unfixed_round round3 documentation 5:disproved
unfixed_round round4 code-and-instruction-markdown 1:disproved 4:unsettled 6:disproved
unfixed_round round5.voided-20260101T000000Z code-and-instruction-markdown 1:retired
unfixed_round round6 documentation 5:disproved 7:disproved
OUT=$("$PERSIST" --mode unfixed --pr 'h.example/o/r#7' 2>"$CASE/err" </dev/null)
check "$?:$OUT" "0:$(printf 'T1\t3\nT5\t2\nT6\t1\nT7\t1')" \
  "persist unfixed: each theorem the newest round of its type holds disproved, with its consecutive disproved rounds of that type"
unfixed_round round7 code-and-instruction-markdown 1:disproved 6:retired
OUT=$("$PERSIST" --mode unfixed --pr 'h.example/o/r#7' 2>"$CASE/err" </dev/null)
check "$?:$OUT" "0:$(printf 'T1\t4\nT5\t2\nT7\t1')" \
  "persist unfixed: a theorem the newest round of its type retires is no longer printed"
"$PERSIST" --mode unfixed --pr 'h.example/o/r#7' --round 7 >/dev/null 2>"$CASE/err" </dev/null
check "$?" "2" "persist unfixed: --round is refused"

post_case post-existing "complete${TAB}1-2${TAB}2" 0
state_file round1/review 100
state_file round2/review 100
post 'h.example/o/r#7'
check "$RC:$OUT" "0:existing chain: rounds 1-2, 2 comments" \
  "post: a complete chain covering the latest round is reported with its rounds and total"
check "$POSTED" "0" "post: a re-run with no round above the covered one posts nothing"
check "$CALLS" "records-chain h.example/o/r#7" "post: asks sdlc-records-chain about the reference's PR"

# A chain posted at a close-out covers rounds 1 and 2, and round 3 ran
# after it. Round 2 is documentation, so its records are that type's
# latest, and they stay out: they are not above the covered round.
post_case post-supplementary "complete${TAB}1-2${TAB}1" 0
state_file round1/records 60 T1
state_file round1/review 50
mkdir -p "$XDG_STATE_HOME/$PR_DIR_REL/round2"
printf 'anchor 2026-01-01T00:00:00Z abc documentation\n' >"$XDG_STATE_HOME/$PR_DIR_REL/round2/log"
state_file round2/records 60 T2
state_file round2/review 50
state_file round3/records 60 T1
state_file round3/review 50
state_file round3/T1-theorem-disprover 50
post 'h.example/o/r#7'
check "$RC:$OUT" "0:existing chain: rounds 1-2, 1 comments
posted chain: rounds 3-3, 1 comments
https://h.example/o/r/pull/7#issuecomment-1" "post: a round after the covered one gets a supplementary chain, reported after the existing one"
check "$(posted_headers 1)" "<!-- sdlc:theorem-records 3-3 1/1 -->
## \`round3/records\`
## \`round3/review\`
## \`round3/T1-theorem-disprover\`" "post: the supplementary chain holds only the rounds above the covered one"

# Two complete chains, the later a supplementary one, cover up to round 3.
post_case post-two-chains "complete${TAB}1-2${TAB}1
complete${TAB}3-3${TAB}1" 0
state_file round1/review 50
state_file round3/review 50
state_file round4/review 50
post 'h.example/o/r#7'
check "$RC:$OUT" "0:existing chain: rounds 1-2, 1 comments
existing chain: rounds 3-3, 1 comments
posted chain: rounds 4-4, 1 comments
https://h.example/o/r/pull/7#issuecomment-1" "post: the covered round is the highest any complete chain covers"

# A chain of the old form names no rounds, so it covers none.
post_case post-old-form "complete${TAB}-${TAB}2" 0
state_file round1/review 50
state_file round2/review 50
post 'h.example/o/r#7'
check "$RC:$OUT" "0:posted chain: rounds 1-2, 1 comments
https://h.example/o/r/pull/7#issuecomment-1" "post: an old-form chain covers no round, so a full chain is posted"
check "$(posted_headers 1)" "<!-- sdlc:theorem-records 1-2 1/1 -->
## \`round1/review\`
## \`round2/review\`" "post: the full chain after an old-form one holds every round"

post_case post-partial "partial${TAB}1-1${TAB}1/2" 3
mkdir -p "$XDG_STATE_HOME/$PR_DIR_REL/round0"
printf 'T1\nclaim: seed\n' >"$XDG_STATE_HOME/$PR_DIR_REL/round0/records"
state_file round1/T2-theorem-disprover 50
state_file round1/T1-counterexample-verifier 50
state_file round1/T1-theorem-disprover 50
state_file round1/list-theorem-assessor 50
state_file round1/list-theorem-generator 50
state_file round1/review 50
state_file round1/records 60 T1
state_file round2/review 50
post 'h.example/o/r#7'
check "$RC:$OUT" "0:posted chain: rounds 1-2, 1 comments
https://h.example/o/r/pull/7#issuecomment-1" \
  "post: a partial chain covers no round, so a complete chain is posted, its URL printed"
check "$(posted_headers 1)" "<!-- sdlc:theorem-records 1-2 1/1 -->
## \`round1/records\`
## \`round1/list-theorem-generator\`
## \`round1/list-theorem-assessor\`
## \`round1/review\`
## \`round1/T1-theorem-disprover\`
## \`round1/T1-counterexample-verifier\`
## \`round1/T2-theorem-disprover\`
## \`round2/review\`" "post: the pieces in assembly order, each headed by its path under the state root"
check "$(sed -n '3,5p' "$CASE/posted/1")" "## \`round1/records\`

T1" "post: the records piece leaves out print-records' round line"
check_contains "$CALLS" "pr-comment h.example/o/r#7 --body-file" "post: posts on the reference's PR by body file"
check "$(tail -n 2 "$CASE/signed/1")" "
$POST_SIGNATURE" "post: a chunk ends in a blank line and the pr-finalizer signature"
check "$(grep -c '^Posted by ' "$CASE/signed/1")" "1" "post: a chunk carries one signature"

# The seed's round-0 records are the latest, and round 1 has a log: the
# records ride in the chain, and its range names round 1 alone.
post_case post-seed-records
mkdir -p "$XDG_STATE_HOME/$PR_DIR_REL/round0"
printf 'T1\nclaim: seed\n' >"$XDG_STATE_HOME/$PR_DIR_REL/round0/records"
state_file round1/review 50
post 'h.example/o/r#7'
check "$RC:$OUT" "0:posted chain: rounds 1-1, 1 comments
https://h.example/o/r/pull/7#issuecomment-1" "post: the seed's round-0 records do not widen the range to round 0"
check "$(posted_headers 1)" "<!-- sdlc:theorem-records 1-1 1/1 -->
## \`round0/records\`
## \`round1/review\`" "post: the seed's round-0 records still ride in the chain"

# With no round listed, the seed's records alone name the range.
post_case post-seed-only
mkdir -p "$XDG_STATE_HOME/$PR_DIR_REL/round0"
printf 'T1\nclaim: seed\n' >"$XDG_STATE_HOME/$PR_DIR_REL/round0/records"
post 'h.example/o/r#7'
check "$RC:$(head -n 1 "$CASE/posted/1" 2>/dev/null)" "0:<!-- sdlc:theorem-records 0-0 1/1 -->" \
  "post: records with no round listed name their own round as the range"

# Round 1 reviews code and round 2 documentation: each type's latest
# records are posted, code first.
post_case post-round-types
state_file round1/records 60 T1
mkdir -p "$XDG_STATE_HOME/$PR_DIR_REL/round2"
printf 'anchor 2026-01-01T00:00:00Z abc documentation\n' >"$XDG_STATE_HOME/$PR_DIR_REL/round2/log"
state_file round2/records 60 T2
post 'h.example/o/r#7'
check "$RC" "0" "post: a PR with rounds of both types exits 0"
check "$(posted_headers 1)" "<!-- sdlc:theorem-records 1-2 1/1 -->
## \`round1/records\`
## \`round2/records\`" "post: the latest records of each round type, code and instruction Markdown first"

# A round number with no log, before the first round or between two,
# ends nothing: every round with a log is posted.
post_case post-from-round-two
state_file round2/review 50
state_file round3/review 50
post 'h.example/o/r#7'
check "$RC" "0" "post: logs starting at round 2 exit 0"
check "$(posted_headers 1)" "<!-- sdlc:theorem-records 2-3 1/1 -->
## \`round2/review\`
## \`round3/review\`" "post: every round with a log, when logs start at round 2"

post_case post-middle-gap
state_file round1/review 50
state_file round2/review 50
state_file round4/review 50
post 'h.example/o/r#7'
check "$(posted_headers 1)" "<!-- sdlc:theorem-records 1-4 1/1 -->
## \`round1/review\`
## \`round2/review\`
## \`round4/review\`" "post: every round with a log, when a middle round has none"

# Rounds 1 and 3 have a log and nothing stored: the chain's range still
# takes them in.
post_case post-empty-rounds
state_file round2/review 50
mkdir -p "$XDG_STATE_HOME/$PR_DIR_REL/round1" "$XDG_STATE_HOME/$PR_DIR_REL/round3"
printf 'anchor 2026-01-01T00:00:00Z abc\n' >"$XDG_STATE_HOME/$PR_DIR_REL/round1/log"
printf 'anchor 2026-01-01T00:00:00Z abc\n' >"$XDG_STATE_HOME/$PR_DIR_REL/round3/log"
post 'h.example/o/r#7'
check "$RC:$OUT" "0:posted chain: rounds 1-3, 1 comments
https://h.example/o/r/pull/7#issuecomment-1" "post: a round with a log and nothing stored, at either end, is in the chain's range"
check "$(head -n 1 "$CASE/posted/1")" "<!-- sdlc:theorem-records 1-3 1/1 -->" \
  "post: the marker names the rounds with a log and nothing stored"

# Pieces of 25,000, 40,000 (T1's two reports) and 30,000 bytes: no two
# adjacent pieces fit one chunk.
post_case post-chunks
state_file round1/review 25000
state_file round1/T1-theorem-disprover 20000
state_file round1/T1-counterexample-verifier 20000
state_file round1/T2-theorem-disprover 30000
post 'h.example/o/r#7'
check "$RC:$OUT" "0:posted chain: rounds 1-1, 3 comments
https://h.example/o/r/pull/7#issuecomment-1
https://h.example/o/r/pull/7#issuecomment-2
https://h.example/o/r/pull/7#issuecomment-3" "post: several chunks print one URL each, in chunk order"
check "$(for n in 1 2 3; do head -n 1 "$CASE/posted/$n"; done)" '<!-- sdlc:theorem-records 1-1 1/3 -->
<!-- sdlc:theorem-records 1-1 2/3 -->
<!-- sdlc:theorem-records 1-1 3/3 -->' "post: each chunk opens with its marker, the chain complete"
check "$(for n in 1 2 3; do [ "$(wc -c <"$CASE/signed/$n")" -le 60000 ] || echo "$n over"; done)" "" \
  "post: no chunk exceeds 60,000 bytes"
check "$(posted_headers 2)" "<!-- sdlc:theorem-records 1-1 2/3 -->
## \`round1/T1-theorem-disprover\`
## \`round1/T1-counterexample-verifier\`" "post: a theorem's disprover and verifier reports share one chunk"
check "$(awk '/^x+$/ { print length }' "$CASE/posted/2")" '19999
19999' "post: neither report in the shared chunk is cut"

# put_state <round>/<file> <source>: copies <source> into the state as
# that file, and gives its round a log.
put_state() {
  local at="$XDG_STATE_HOME/$PR_DIR_REL/$1"
  mkdir -p "${at%/*}"
  [ -e "${at%/*}/log" ] || printf 'anchor 2026-01-01T00:00:00Z abc\n' >"${at%/*}/log"
  cp -- "$2" "$at"
}

# A chunk whose text ends in a `Posted by ` line keeps that line when it
# is signed.
post_case post-text-ends-posted-by
printf 'A review.\nPosted by a reviewer for someone\n' >"$CASE/report"
put_state round1/review "$CASE/report"
post 'h.example/o/r#7'
check "$RC:$POSTED" "0:1" "post: a chunk whose text ends in a Posted by line is posted"
check "$(tail -n 3 "$CASE/signed/1")" "Posted by a reviewer for someone

$POST_SIGNATURE" "post: the text's last Posted by line is kept above the signature"

# A report of about 80,000 bytes, most of it one code fence of 99-byte
# lines of y, between two small pieces.
post_case post-split-fence
line=$(printf '%099d' 0 | tr 0 y)
{
  printf 'intro\n```text\n'
  for n in $(seq 800); do
    printf '%s\n' "$line"
  done
  printf '```\nafter\n'
} >"$CASE/report"
state_file round1/review 50
put_state round1/T1-theorem-disprover "$CASE/report"
state_file round1/T2-theorem-disprover 50
post 'h.example/o/r#7'
check "$RC:$POSTED" "0:3" "post: a piece over the chunk limit is split across consecutive chunks"
check "$(for n in 1 2 3; do [ "$(wc -c <"$CASE/signed/$n")" -le 60000 ] || echo "$n over"; done)" "" \
  "post: no chunk of a split piece exceeds 60,000 bytes"
check "$(posted_headers 2)" "<!-- sdlc:theorem-records 1-1 2/3 -->
## \`round1/T1-theorem-disprover\`" "post: a split piece starts a chunk of its own"
check "$(tail -n 1 "$CASE/posted/2")" '```' "post: a code fence open at the break is closed in that chunk"
check "$(sed -n '3,5p' "$CASE/posted/3")" "## \`round1/T1-theorem-disprover\` (continued)

\`\`\`text" "post: the continuation opens with the file's heading plus (continued), then the same fence line"
check "$(cat "$CASE/posted/2" "$CASE/posted/3" | awk '/^y+$/ { n++; if (length != 99) cut++ } END { print n, cut + 0 }')" \
  "800 0" "post: every line of the split piece is posted, none cut"
check_contains "$(cat "$CASE/posted/3")" '```
after' "post: the split piece's tail is posted after its fence closes"
check "$(posted_headers 3)" "<!-- sdlc:theorem-records 1-1 3/3 -->
## \`round1/T1-theorem-disprover\` (continued)
## \`round1/T2-theorem-disprover\`" "post: the piece after a split one follows it in its last chunk"

# A theorem's disprover report ends inside a fence it never closes, and
# its verifier report does not fit the chunk after it, so the split piece
# breaks at the verifier report's heading.
post_case post-unclosed-fence
{
  printf '```text\n'
  for n in $(seq 590); do
    printf '%s\n' "$line"
  done
} >"$CASE/report"
put_state round1/T1-theorem-disprover "$CASE/report"
state_file round1/T1-counterexample-verifier 5000
post 'h.example/o/r#7'
check "$RC:$POSTED" "0:2" "post: a split piece breaking at a file after an unclosed fence is posted"
check "$(tail -n 1 "$CASE/posted/1")" '```' "post: a fence a file leaves open is closed at that file's end"
check "$(grep -c '^```' "$CASE/posted/1")" "2" "post: the chunk a file's open fence ends in balances its fences"
check "$(for n in 1 2; do [ "$(wc -c <"$CASE/signed/$n")" -le 60000 ] || echo "$n over"; done)" "" \
  "post: no chunk with a fence closed at a file's end exceeds 60,000 bytes"

# A theorem's disprover report ends inside a fence it never closes, in a
# piece small enough to be posted whole, its verifier report after it and
# a review piece before it in the same chunk.
post_case post-whole-unclosed-fence
printf 'intro\n~~~~text\ninside\n' >"$CASE/report"
state_file round1/review 50
put_state round1/T1-theorem-disprover "$CASE/report"
state_file round1/T1-counterexample-verifier 50
post 'h.example/o/r#7'
check "$RC:$POSTED" "0:1" "post: a whole piece with a file that leaves a fence open is posted in one chunk"
check "$(grep -B 2 -F "## \`round1/T1-counterexample-verifier\`" "$CASE/posted/1" | head -n 1)" '~~~~' \
  "post: a whole piece closes a fence a file leaves open at that file's end, before the next file's heading"
check "$(grep -c -e '^```' -e '^~~~' "$CASE/posted/1")" "2" "post: the chunk a whole piece's open fence ends in balances its fences"
check "$(grep -A 3 -F "## \`round1/T1-theorem-disprover\`" "$CASE/posted/1" | tail -n 2)" 'intro
~~~~text' "post: a whole piece's file is posted verbatim up to its closing line"

# One line of 131,073 bytes: an a, then 65,536 two-byte characters, so
# a cut at a byte count alone would land inside a character.
post_case post-split-line
wide=é
for n in $(seq 16); do
  wide=$wide$wide
done
printf 'a%s\n' "$wide" >"$CASE/report"
put_state round1/T1-theorem-disprover "$CASE/report"
post 'h.example/o/r#7'
check "$RC:$POSTED" "0:3" "post: a line over the chunk limit is cut across chunks"
check "$(for n in 1 2 3; do [ "$(wc -c <"$CASE/signed/$n")" -le 60000 ] || echo "$n over"; done)" "" \
  "post: no chunk of a cut line exceeds 60,000 bytes"
grep -h -v -e '^<!--' -e '^## ' -e '^$' "$CASE/posted/1" "$CASE/posted/2" "$CASE/posted/3" >"$CASE/parts"
check "$(LC_ALL=C awk '{ gsub(/é/, "") } $0 != "" && $0 != "a" { bad++ } END { print NR, bad + 0 }' "$CASE/parts")" "3 0" \
  "post: a line is cut at a UTF-8 character boundary, each part whole characters"
check "$(tr -d '\n' <"$CASE/parts")" "a$wide" "post: the cut line's parts rejoin to the whole line"

# A chunk body's budget, the room a one-round chain's widest marker line
# and the signature, with the blank line above it, leave; the heading of
# round1/T1-theorem-disprover; and the room a continuation chunk of that
# file leaves after its heading.
POST_WIDEST='<!-- sdlc:theorem-records 1-1 9999/9999 -->'
POST_BUDGET=$((60000 - ${#POST_WIDEST} - 1 - ${#POST_SIGNATURE} - 2))
POST_HEADING="## \`round1/T1-theorem-disprover\`

"
POST_CONTINUED="
## \`round1/T1-theorem-disprover\` (continued)

"
POST_ROOM=$((POST_BUDGET - ${#POST_CONTINUED}))

# x_line <bytes>: a line of <bytes> x, without its newline.
x_line() {
  head -c "$1" /dev/zero | tr '\0' x
}

# short_then_long <bytes>: a report of 1,000 short lines, then one line of
# <bytes> x.
short_then_long() {
  {
    for n in $(seq 1000); do
      printf 'short\n'
    done
    x_line "$1"
    printf '\n'
  } >"$CASE/report"
}

# A line that just fits a continuation chunk's room follows other lines:
# it moves to the next chunk whole.
post_case post-line-fits-room
short_then_long $((POST_ROOM - 1))
put_state round1/T1-theorem-disprover "$CASE/report"
post 'h.example/o/r#7'
check "$RC:$POSTED" "0:2" "post: a line that fits a continuation chunk's room takes one chunk break"
check "$(awk '/^x+$/ { print length }' "$CASE/posted/1" "$CASE/posted/2")" "$((POST_ROOM - 1))" \
  "post: a line that fits a continuation chunk's room is not cut"
check "$(tail -n +2 "$CASE/posted/2" | wc -c | tr -d ' ')" "$POST_BUDGET" \
  "post: that line fills its continuation chunk's budget"
marker='<!-- sdlc:theorem-records 1-1 2/2 -->'
check "$(wc -c <"$CASE/signed/2" | tr -d ' ')" "$((60000 - ${#POST_WIDEST} + ${#marker}))" \
  "post: signed, the chunk that fills its budget stops short of 60,000 bytes by its marker's unused room alone"

# One byte longer, the line fits no continuation chunk, so it is cut, its
# first part filling the chunk it follows the short lines in.
post_case post-line-over-room
short_then_long "$POST_ROOM"
put_state round1/T1-theorem-disprover "$CASE/report"
post 'h.example/o/r#7'
check "$RC:$POSTED" "0:2" "post: a line one byte over a continuation chunk's room is cut across two chunks"
check "$(for n in 1 2; do [ "$(wc -c <"$CASE/signed/$n")" -le 60000 ] || echo "$n over"; done)" "" \
  "post: no chunk of a line cut after other lines exceeds 60,000 bytes"
check "$(tail -n 1 "$CASE/posted/1" | grep -c '^x')" "1" "post: the cut line's first part ends the chunk the short lines are in"
check "$(grep -h '^x' "$CASE/posted/1" "$CASE/posted/2" | tr -d '\n')" "$(x_line "$POST_ROOM")" \
  "post: the line cut after other lines rejoins to the whole line"

# A fence-opening line that fills a chunk with its heading and the
# fence's closing line, so it leaves a continuation chunk no room beside
# it, then 40 lines inside the fence: the continuation reopens the fence
# with its bare marker.
post_case post-long-fence-open
fence_open='```'$(x_line $((POST_BUDGET - 1 - ${#POST_HEADING} - 1 - 4 - 3)))
{
  printf '%s\n' "$fence_open"
  for n in $(seq 40); do
    printf '%099d\n' 0 | tr 0 y
  done
  printf '```\n'
} >"$CASE/report"
put_state round1/T1-theorem-disprover "$CASE/report"
post 'h.example/o/r#7'
check "$RC:$POSTED" "0:2" "post: a fence-opening line that leaves a continuation chunk no room is posted"
check "$(for n in 1 2; do [ "$(wc -c <"$CASE/signed/$n")" -le 60000 ] || echo "$n over"; done)" "" \
  "post: no chunk after a fence-opening line that leaves no room exceeds 60,000 bytes"
check "$(sed -n '3,5p' "$CASE/posted/2")" "## \`round1/T1-theorem-disprover\` (continued)

\`\`\`" "post: the continuation reopens the fence with its bare marker when the opening line leaves no room"
check "$(cat "$CASE/posted/1" "$CASE/posted/2" | awk '/^y+$/ { n++ } END { print n }')" "40" \
  "post: every line inside that fence is posted"

# A fence-opening line too long for any chunk is cut, and the fence its
# first part opens is closed there and reopened with its bare marker.
post_case post-cut-fence-open
fence_open='```'$(x_line 70000)
{
  printf '%s\n' "$fence_open"
  printf 'inside\n```\nafter\n'
} >"$CASE/report"
put_state round1/T1-theorem-disprover "$CASE/report"
post 'h.example/o/r#7'
check "$RC:$POSTED" "0:2" "post: a fence-opening line over the chunk limit is cut across chunks"
check "$(for n in 1 2; do [ "$(wc -c <"$CASE/signed/$n")" -le 60000 ] || echo "$n over"; done)" "" \
  "post: no chunk of a cut fence-opening line exceeds 60,000 bytes"
check "$(tail -n 1 "$CASE/posted/1")" '```' "post: the fence a cut opening line opens is closed in its chunk"
check "$(sed -n '3,5p' "$CASE/posted/2")" "## \`round1/T1-theorem-disprover\` (continued)

\`\`\`" "post: the fence a cut opening line opens is reopened with its bare marker"
check "$(grep -h -e '^```x' -e '^x' "$CASE/posted/1" "$CASE/posted/2" | tr -d '\n')" "$fence_open" \
  "post: the cut fence-opening line's parts rejoin to the whole line"
check_contains "$(cat "$CASE/posted/2")" 'inside
```
after' "post: the lines after a cut fence-opening line are posted whole"

# A fence marker of 59,990 backticks leaves no room for any part of a
# line, so the layout fails and nothing is posted.
post_case post-no-room
head -c 59990 /dev/zero | tr '\0' '`' >"$CASE/report"
printf '\n' >>"$CASE/report"
put_state round1/T1-theorem-disprover "$CASE/report"
post 'h.example/o/r#7'
check "$RC:$POSTED" "1:0" "post: a line no chunk has room for exits 1 and posts nothing"
check_contains "$ERR" "leaves no room" "post: stderr says the line leaves no room"

post_case post-empty
post 'h.example/o/r#7'
check "$RC:$OUT:$POSTED" "0:nothing to assemble:0" "post: an empty state directory posts nothing"

post_case post-no-pr-comment
rm "$CASE/bin/pr-comment"
state_file round1/review 100
post 'h.example/o/r#7'
check "$RC:$OUT" "3:" "post: a missing pr-comment exits 3"
check_contains "$ERR" "pr-comment" "post: stderr names the missing pr-comment"
check "$CALLS" "" "post: a missing command is found before anything is read"

post_case post-no-posted-by
rm "$CASE/bin/sdlc-posted-by"
state_file round1/review 100
post 'h.example/o/r#7'
check "$RC:$OUT" "3:" "post: a missing sdlc-posted-by exits 3"
check_contains "$ERR" "sdlc-posted-by" "post: stderr names the missing sdlc-posted-by"

post_case post-sign-fails
state_file round1/review 40000
state_file round1/T1-theorem-disprover 40000
: >"$CASE/whoami-fails"
post 'h.example/o/r#7'
check "$RC:$POSTED" "1:0" "post: a chunk sdlc-posted-by cannot sign exits 1 and posts nothing"
check_contains "$ERR" "no name resolved" "post: stderr relays github-whoami's message"

post_case post-command-fails
state_file round1/review 100
printf '#!/bin/sh\necho "stub wc: refused" >&2\nexit 7\n' >"$CASE/bin/wc"
chmod +x "$CASE/bin/wc"
post 'h.example/o/r#7'
check "$RC:$POSTED" "1:0" "post: a failed command it does not handle exits 1 and posts nothing"
check_contains "$ERR" "wc -c" "post: stderr names the command that failed"

post_case post-chain-fails "" 1
state_file round1/review 100
post 'h.example/o/r#7'
check "$RC:$OUT:$POSTED" "4::0" "post: a failed sdlc-records-chain exits 4 and posts nothing"

post_case post-comment-fails
state_file round1/review 40000
state_file round1/T1-theorem-disprover 40000
echo 2 >"$CASE/comment-fails-at"
post 'h.example/o/r#7'
check "$RC:$OUT" "5:https://h.example/o/r/pull/7#issuecomment-1" \
  "post: a failed post exits 5, the URLs already posted on stdout"
check_contains "$ERR" "chunk 2 of 2" "post: stderr names the chunk that failed"

post_case post-usage
for args in "" "h.example/o/r#" "h.example/o/r#7 extra"; do
  read -r -a argv <<<"$args"
  post ${argv[@]+"${argv[@]}"}
  check "$RC:$CALLS" "2:" "post: \`$args\` is a usage error that reads nothing"
done

echo
echo
if [ "$FAILURES" -eq 0 ]; then
  echo "all passed"
else
  echo "$FAILURES failed"
  exit 1
fi
