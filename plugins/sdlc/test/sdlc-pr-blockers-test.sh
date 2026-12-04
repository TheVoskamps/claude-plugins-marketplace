#!/usr/bin/env bash
#
# sdlc-pr-blockers-test.sh -- drive plugins/sdlc/bin/sdlc-pr-blockers
# against a stub gh serving a case's GraphQL read, its PR comments and its
# Actions runs: each line kind, each check and review that prints none,
# the query's server-side review filters, comments too large for one
# command-line argument, the --rerun limit on a run's
# first and later attempts, a re-run GitHub refuses, a page too many,
# the usage errors and a failing read. Every run starts in an empty
# directory with an empty TMPDIR, so a file the script left behind is
# seen.
#
# Needs jq, and plugins/github-tools/bin/github-ref in the same checkout.
# Reaches no network.
#
# Usage: sdlc-pr-blockers-test.sh    (exit 0 when every case passes)

set -uo pipefail

TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BLOCKERS="$TEST_DIR/../bin/sdlc-pr-blockers"
SANDBOX="$(mktemp -d "${TMPDIR:-/tmp}/sdlc-pr-blockers-test.XXXXXX")"
trap 'rm -rf "$SANDBOX"' EXIT
GITHUB_TOOLS_BIN="$(cd "$TEST_DIR/../../github-tools/bin" && pwd)"
FAILURES=0
PR='h.example/o/r#7'
URL=https://h.example/o/r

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

# The stub gh logs each call's argv, one call per line with newlines
# flattened, to $CASE/calls. It serves $CASE/graphql.json for the GraphQL
# read and $CASE/comments.json for `pr view`, $CASE/run-<id>.json through
# the call's --jq for a run read, and records a re-run request, refusing
# it when $CASE/refuse exists; $CASE/fail-graphql makes the GraphQL read
# fail.
mkdir -p "$SANDBOX/bin"
cat >"$SANDBOX/bin/gh" <<'STUB'
#!/usr/bin/env bash
S=$STUB_DIR
printf '%s\n' "$*" | tr '\n' ' ' >>"$S/calls"
echo >>"$S/calls"
jq_expr=
prev=
for a in "$@"; do
  [ "$prev" = --jq ] && jq_expr=$a
  prev=$a
done
if [ "$1 $2" = "api --hostname" ]; then
  [ "$3" = h.example ] || { echo "stub gh: wrong host $3" >&2; exit 1; }
  shift 3
  set -- api "$@"
fi
case "$1 $2" in
  "api graphql")
    if [ -f "$S/fail-graphql" ]; then echo "stub gh: graphql refused" >&2; exit 1; fi
    cat "$S/graphql.json"
    ;;
  "pr view") cat "$S/comments.json" ;;
  "api repos/o/r/actions/runs/"*) jq -r "$jq_expr" "$S/run-${2##*/}.json" ;;
  "api -X")
    if [ -f "$S/refuse" ]; then echo "HTTP 403: Resource not accessible" >&2; exit 1; fi
    ;;
  *)
    echo "stub gh: unexpected call: $*" >&2
    exit 1
    ;;
esac
STUB
chmod +x "$SANDBOX/bin/gh"

# new_case <name>: a fresh case directory with no checks, no reviews and
# no comments.
new_case() {
  CASE="$SANDBOX/case-$1"
  mkdir -p "$CASE/cwd" "$CASE/tmp"
  CHECKS='[]'
  REVIEWS='[]'
  echo '{"comments": []}' >"$CASE/comments.json"
}

# cr <name> <status> <conclusion> <required> [<run id>]: a CheckRun, its
# id <run id>1, or 91 when it has no run id and so belongs to no Actions
# run.
cr() {
  local run=${5:-} id
  id=${run:-9}1
  jq -nc --arg n "$1" --arg s "$2" --arg c "$3" --argjson req "$4" \
    --arg run "$run" --argjson id "$id" \
    '{__typename: "CheckRun", name: $n, status: $s,
      conclusion: (if $c == "" then null else $c end), isRequired: $req,
      databaseId: $id,
      detailsUrl: "https://h.example/o/r/checks/\($n)",
      checkSuite: {workflowRun: (if $run == "" then null else {databaseId: ($run | tonumber)} end)}}'
}

# sc <context> <state> <required>: a StatusContext.
sc() {
  jq -nc --arg n "$1" --arg s "$2" --argjson req "$3" \
    '{__typename: "StatusContext", context: $n, state: $s, isRequired: $req,
      targetUrl: "https://ci.example/\($n)"}'
}

# rv <state> <id> [<body>]: a review.
rv() {
  jq -nc --arg s "$1" --arg id "$2" --arg b "${3:-Please fix.}" \
    '{state: $s, url: "https://h.example/o/r/pull/7#pullrequestreview-\($id)", body: $b}'
}

# add_check <json>, add_review <json>: append to the case's lists.
add_check() { CHECKS=$(jq -c --argjson x "$1" '. + [$x]' <<<"$CHECKS"); }
add_review() { REVIEWS=$(jq -c --argjson x "$1" '. + [$x]' <<<"$REVIEWS"); }

# comment <author> <body>: append a PR comment.
comment() {
  jq --arg a "$1" --arg b "$2" '.comments += [{author: {login: $a}, body: $b}]' \
    "$CASE/comments.json" >"$CASE/comments.next"
  mv "$CASE/comments.next" "$CASE/comments.json"
}

# run_on <attempt> <status> <minutes since it ended> <run id>: the run's
# REST view.
run_on() {
  jq -n --argjson a "$1" --arg s "$2" --argjson m "$3" \
    '{run_attempt: $a, status: $s, updated_at: (now - $m * 60 | todate)}' >"$CASE/run-$4.json"
}

# run [<arg>...]: write the case's GraphQL read, then run the script on
# $PR from the case's empty cwd, leaving OUT, ERR and RC.
run() {
  jq -n --argjson c "$CHECKS" --argjson r "$REVIEWS" --argjson more "${MORE:-false}" \
    '{data: {viewer: {login: "me"}, repository: {pullRequest: {
       latestOpinionatedReviews: {pageInfo: {hasNextPage: false}, nodes: $r},
       commits: {nodes: [{commit: {statusCheckRollup: {contexts: {
         pageInfo: {hasNextPage: $more}, nodes: $c}}}}]}}}}}' >"$CASE/graphql.json"
  OUT=$(cd "$CASE/cwd" && PATH="$SANDBOX/bin:$GITHUB_TOOLS_BIN:$PATH" STUB_DIR="$CASE" \
    TMPDIR="$CASE/tmp" "$BLOCKERS" "$@" 2>"$CASE/err")
  RC=$?
  ERR=$(cat "$CASE/err")
}

calls() { cat "$CASE/calls" 2>/dev/null; }

# --- failing ------------------------------------------------------------

new_case failing
add_check "$(cr build COMPLETED FAILURE true 5)"
add_check "$(cr slow COMPLETED TIMED_OUT true 5)"
add_check "$(sc ci/legacy ERROR true)"
add_check "$(sc ci/other FAILURE true)"
run "$PR"
check "$RC" 0 "failing: exit 0"
check "$OUT" "failing build https://h.example/o/r/checks/build
failing slow https://h.example/o/r/checks/slow
failing ci/legacy https://ci.example/ci/legacy
failing ci/other https://ci.example/ci/other" "failing: a line per required check that ran and did not pass"
check_contains "$(calls)" "api --hostname h.example graphql" "failing: reads through the PR's host"
check_contains "$(calls)" "isRequired(pullRequestNumber: \$pr)" "failing: asks GitHub which checks are required"

new_case quiet-checks
add_check "$(cr optional COMPLETED FAILURE false 5)"
add_check "$(cr queued QUEUED "" true 5)"
add_check "$(cr running IN_PROGRESS "" true 5)"
add_check "$(cr ok COMPLETED SUCCESS true 5)"
add_check "$(cr skipped COMPLETED SKIPPED true 5)"
add_check "$(cr neutral COMPLETED NEUTRAL true 5)"
add_check "$(sc ci/pending PENDING true)"
add_check "$(sc ci/expected EXPECTED true)"
add_check "$(sc ci/optional ERROR false)"
run "$PR"
check "$RC.$OUT" "0." "quiet: no line for an optional, queued, running or passing check"

new_case no-checks
run "$PR"
check "$RC.$OUT" "0." "never created: a PR with no checks prints nothing"

new_case null-rollup
run "$PR"
jq '.data.repository.pullRequest.commits.nodes[0].commit.statusCheckRollup = null' "$CASE/graphql.json" >"$CASE/g"
mv "$CASE/g" "$CASE/graphql.json"
OUT=$(cd "$CASE/cwd" && PATH="$SANDBOX/bin:$GITHUB_TOOLS_BIN:$PATH" STUB_DIR="$CASE" "$BLOCKERS" "$PR" 2>"$CASE/err")
check "$?.$OUT" "0." "never created: a commit with no rollup prints nothing"

# --- not-run ------------------------------------------------------------

new_case not-run
add_check "$(cr cancelled COMPLETED CANCELLED true 5)"
add_check "$(cr startup COMPLETED STARTUP_FAILURE true 5)"
add_check "$(cr stale COMPLETED STALE true 5)"
add_check "$(cr optional-cancelled COMPLETED CANCELLED false 5)"
add_check "$(cr optional-stale COMPLETED STALE false 5)"
run "$PR"
check "$OUT" "not-run cancelled https://h.example/o/r/checks/cancelled
not-run startup https://h.example/o/r/checks/startup
not-run stale https://h.example/o/r/checks/stale" \
  "not-run: a line per required CheckRun concluded CANCELLED, STARTUP_FAILURE or STALE, none for an optional one"
check "$(calls | grep -c 'actions/')" 0 "not-run: without --rerun no run is read or re-run"

# --- changes-requested -------------------------------------------------

new_case changes
add_review "$(rv CHANGES_REQUESTED 1)"
add_review "$(rv APPROVED 2)"
add_review "$(rv CHANGES_REQUESTED 3)"
comment me "Done.
<!-- sdlc:requested-changes $URL/pull/7#pullrequestreview-3 -->"
run "$PR"
check "$OUT" "changes-requested $URL/pull/7#pullrequestreview-1" \
  "changes-requested: a line for a standing review, none for an approval or a review marked handled"
check_contains "$(calls)" "latestOpinionatedReviews(first: 100, writersOnly: true)" \
  "changes-requested: reads each writer's latest opinionated review, so a superseded review or a non-writer's is never read"

new_case changes-other-author
add_review "$(rv CHANGES_REQUESTED 1)"
comment someone "<!-- sdlc:requested-changes $URL/pull/7#pullrequestreview-1 -->"
comment me "Not handled: <!-- sdlc:requested-changes $URL/pull/7#pullrequestreview-1 -->"
run "$PR"
check "$OUT" "changes-requested $URL/pull/7#pullrequestreview-1" \
  "changes-requested: a marker by another user, or not on a line of its own, does not handle the review"

new_case changes-crlf
add_review "$(rv CHANGES_REQUESTED 1)"
comment me "Fixed."$'\r\n'"<!-- sdlc:requested-changes $URL/pull/7#pullrequestreview-1 -->"$'\r'
run "$PR"
check "$OUT" "" "changes-requested: a marker line ending in CRLF handles the review"

new_case changes-pipeline
add_review "$(rv CHANGES_REQUESTED 1 "Verdict
<!-- sdlc:review-round 2 -->")"
add_review "$(rv CHANGES_REQUESTED 2 "FAIL
<!-- sdlc:independent-review 1 1:code-review -->")"
run "$PR"
check "$OUT" "" "changes-requested: none for a pipeline review or an independent-pass review"

new_case changes-large-comments
add_review "$(rv CHANGES_REQUESTED 1)"
add_review "$(rv CHANGES_REQUESTED 2)"
comment me "<!-- sdlc:requested-changes $URL/pull/7#pullrequestreview-2 -->"
jq '.comments += [{author: {login: "me"}, body: ("x" * 2097152)}]' "$CASE/comments.json" >"$CASE/comments.next"
mv "$CASE/comments.next" "$CASE/comments.json"
run "$PR"
check "$RC" 0 "changes-requested: comments too large for one command-line argument still exit 0"
check "$OUT" "changes-requested $URL/pull/7#pullrequestreview-1" \
  "changes-requested: comments too large for one command-line argument are still read"

new_case superseded
add_review "$(rv APPROVED 4)"
run "$PR"
check "$OUT" "" "changes-requested: a reviewer whose latest opinionated review approves prints none"

new_case both
add_check "$(cr build COMPLETED FAILURE true 5)"
add_review "$(rv CHANGES_REQUESTED 1)"
run "$PR"
check "$OUT" "failing build https://h.example/o/r/checks/build
changes-requested $URL/pull/7#pullrequestreview-1" "both: the check lines, then the review lines"

# --- --rerun ------------------------------------------------------------

new_case rerun-first
add_check "$(cr cancelled COMPLETED CANCELLED true 5)"
add_check "$(cr build COMPLETED FAILURE true 6)"
run_on 1 completed 0 5
run --rerun "$PR"
check "$RC" 0 "rerun first attempt: exit 0"
check "$OUT" "not-run cancelled https://h.example/o/r/checks/cancelled
failing build https://h.example/o/r/checks/build" "rerun first attempt: the lines as without --rerun, in the rollup's order"
check_contains "$(calls)" "api --hostname h.example -X POST repos/o/r/actions/jobs/51/rerun" \
  "rerun first attempt: re-runs the not-run check's job at once"
check "$(calls | grep -c -e '-X POST')" 1 "rerun first attempt: re-runs no failing check"

new_case rerun-two-in-one-run
add_check "$(cr a COMPLETED CANCELLED true 5)"
add_check "$(cr b COMPLETED STALE true 5)"
run_on 1 completed 0 5
run --rerun "$PR"
check "$(calls | grep -c -e '-X POST')" 2 "rerun: two not-run jobs of one first-attempt run are both re-run"

new_case rerun-later-recent
add_check "$(cr cancelled COMPLETED CANCELLED true 5)"
run_on 2 completed 29 5
run --rerun "$PR"
check "$(calls | grep -c -e '-X POST')" 0 "rerun later attempt: not within 30 minutes of its end"

new_case rerun-later-old
add_check "$(cr cancelled COMPLETED CANCELLED true 5)"
run_on 3 completed 31 5
run --rerun "$PR"
check "$(calls | grep -c -e '-X POST')" 1 "rerun later attempt: re-run once 30 minutes have passed since it ended"

new_case rerun-later-running
add_check "$(cr cancelled COMPLETED CANCELLED true 5)"
run_on 2 in_progress 120 5
run --rerun "$PR"
check "$(calls | grep -c -e '-X POST')" 0 "rerun later attempt: not while that attempt is still running"

new_case rerun-not-actions
add_check "$(cr external COMPLETED CANCELLED true)"
run --rerun "$PR"
check "$OUT" "not-run external https://h.example/o/r/checks/external" "rerun outside Actions: still reported"
check "$(calls | grep -c 'actions/')" 0 "rerun outside Actions: no run read and no re-run"

new_case rerun-optional
add_check "$(cr optional COMPLETED CANCELLED false 5)"
run_on 1 completed 0 5
run --rerun "$PR"
check "$(calls | grep -c 'actions/')" 0 "rerun: an optional check is never re-run"

new_case rerun-refused
add_check "$(cr cancelled COMPLETED CANCELLED true 5)"
run_on 1 completed 0 5
touch "$CASE/refuse"
run --rerun "$PR"
check "$RC" 0 "rerun refused: exit 0"
check "$OUT" "not-run cancelled https://h.example/o/r/checks/cancelled" "rerun refused: the lines still print"
check "$ERR" "HTTP 403: Resource not accessible
sdlc-pr-blockers: GitHub refused the re-run of job 51 on $PR" "rerun refused: GitHub's error, then the script's line, on stderr"

# --- no state -----------------------------------------------------------

new_case no-state
add_check "$(cr cancelled COMPLETED CANCELLED true 5)"
run_on 1 completed 0 5
run --rerun "$PR"
first=$(calls)
rm "$CASE/calls"
run --rerun "$PR"
check "$(calls)" "$first" "no state: a second run makes the same calls as the first"
check "$(find "$CASE/cwd" "$CASE/tmp" -mindepth 1 | grep -c .)" 0 "no state: no file is left in the cwd or TMPDIR"

# --- refusals and failures ----------------------------------------------

new_case paged
MORE=true run "$PR"
check "$RC" 1 "paged: more than one page of checks exits 1"
check "$ERR" "sdlc-pr-blockers: $PR has more than 100 checks or reviews; none is reported" "paged: the message"
check "$OUT" "" "paged: nothing on stdout"

new_case graphql-fails
touch "$CASE/fail-graphql"
run "$PR"
check "$RC" 1 "read fails: exit 1"
check "$ERR" "stub gh: graphql refused
sdlc-pr-blockers: gh api graphql for $PR failed (exit 1)" "read fails: gh's error, then the script's line"

new_case usage
run
check "$RC" 2 "usage: no PR exits 2"
run "$PR" "$PR"
check "$RC" 2 "usage: two PRs exit 2"
run --again "$PR"
check "$RC" 2 "usage: an unknown flag exits 2"
check "$(calls)" "" "usage: no gh call"

echo
if [ "$FAILURES" -eq 0 ]; then
  echo "All cases passed."
else
  echo "$FAILURES case(s) failed."
  exit 1
fi
