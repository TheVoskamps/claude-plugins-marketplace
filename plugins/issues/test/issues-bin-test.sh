#!/usr/bin/env bash
#
# issues-bin-test.sh -- drive every script in plugins/issues/bin/, under the
# bash 3.2 macOS ships, against fake-gh.py: a `gh` on PATH backed by a small
# in-memory GitHub persisted in a JSON file. Each new_case starts from the same
# fixture state and its own sandbox git repo, so no case sees another case's
# writes and no case reaches the real GitHub; the runs inside one case share
# its state and build on each other.
#
# The fake's call log is how a case asserts which gh calls a run made, or that
# a refusal made none. PATH also carries a stub curl, the same fake reading an
# issue body as stored, so a body read that went through gh fails its case,
# and a sleep that returns at once and logs each wait, so a case asserts the
# waits a verb made without spending them.
#
# Usage: issues-bin-test.sh    (exit 0 when every case passes)

set -uo pipefail

TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BIN="$TEST_DIR/../bin"
# github-ref, which the github-tools plugin puts on PATH beside this one.
GITHUB_TOOLS_BIN="$(cd "$TEST_DIR/../../github-tools/bin" && pwd)"
SANDBOX="$(mktemp -d "${TMPDIR:-/tmp}/issues-bin-test.XXXXXX")"
FAILURES=0
CASES=0

VERBS="issue-close issue-comment issue-create issue-field-options issue-list issue-set-blocked-by issue-set-blocks
issue-set-child issue-set-parent issue-set-priority issue-set-size issue-set-status issue-set-type
issue-sub-list issue-unset-blocked-by issue-unset-blocks issue-unset-child issue-unset-parent
issue-update issue-view issue-view-tree"

mkdir -p "$SANDBOX/bin"
cat >"$SANDBOX/bin/gh" <<EOF
#!/bin/sh
exec python3 "$TEST_DIR/fake-gh.py" "\$@"
EOF
chmod +x "$SANDBOX/bin/gh"
# The stub `curl`, which reads an issue body from fake-gh.py's state as stored.
cat >"$SANDBOX/bin/curl" <<EOF
#!/bin/sh
exec python3 "$TEST_DIR/fake-gh.py" --curl "\$@"
EOF
chmod +x "$SANDBOX/bin/curl"
# A `sleep` that returns at once, logging each wait to $FAKE_SLEEP_LOG.
cat >"$SANDBOX/bin/sleep" <<'EOF'
#!/bin/sh
echo "$1" >>"$FAKE_SLEEP_LOG"
EOF
chmod +x "$SANDBOX/bin/sleep"

FRONT_MATTER='---
schema-version: 7
source-control: GitHub
issues: GitHub
issue-link-prefix: "#"
default-issue-source-branch: main
default-pr-target-branch: main
issue-branch-naming-prefix: none
---
'

CONFIG_MAIN="$FRONT_MATTER
github-project:
  project-id: PVT_1
  fields:
    status:
      kind: single-select
      id: PVTSSF_status
      default: Backlog
      options:
        Backlog:     OPT_backlog
        In progress: OPT_inprogress
        Done:        OPT_done
    priority:
      kind: issue-field
      data-type: single-select
      field-id: IFSS_priority
      field-name: Priority
      default: Medium
      options:
        High:   IFSSO_high
        Medium: IFSSO_medium
        Low:    IFSSO_low
    size:
      kind: label
      namespace: \"size:\"
      default: M
      options: [S, M, L]
  issue-types:
    default: Feature
    Bug:       IT_bug
    Feature:   IT_feature
    Tech Debt: IT_debt

# Repo Config

Never hand-edit this file — re-run \`/repo-config\`."

CONFIG_NUMBER="$FRONT_MATTER
github-project:
  project-id: PVT_1
  fields:
    priority:
      kind: number
      id: PVTF_prio
      default: 3
      min: 1
      max: 9
    size:
      kind: skip
  issue-types:
    default: Bug
    Bug:       IT_bug
"

CONFIG_NO_BLOCK="$FRONT_MATTER
# Repo Config
"

# The fixture: acme/widgets is the current repo, acme/other a second one
# under its owner, octo/lib one under another owner, and corp/tools one on a
# GitHub Enterprise host; every other repo is on github.com.
BASE_STATE="$SANDBOX/base-state.json"
python3 - "$BASE_STATE" "$CONFIG_MAIN" "$(printf '%s\n' "$FRONT_MATTER" | sed 's/^issues: GitHub$/issues: Jira/')" <<'PY'
import json, sys
path, config, jira_config = sys.argv[1], sys.argv[2], sys.argv[3]
def issue(repo, n, title, **kw):
    d = {"id": "I_%s_%d" % (repo.replace("/", "_"), n), "number": n, "title": title, "body": "Body of %d.\n" % n,
         "state": "OPEN", "labels": [], "assignees": [], "blockedBy": [], "projectItems": [], "issueFields": {}}
    d.update(kw)
    return d
widgets = {str(n): issue("acme/widgets", n, "Widget issue %d" % n) for n in range(1, 11)}
widgets["2"]["labels"] = ["bug", "size:S"]
widgets["2"]["assignees"] = ["octocat"]
widgets["2"]["issueType"] = "IT_bug"
widgets["2"]["projectItems"] = [{"id": "PVTI_2", "project": "PVT_1",
                                  "fields": {"PVTSSF_status": {"name": "In progress", "optionId": "OPT_inprogress"}}}]
widgets["2"]["issueFields"] = {"IFSS_priority": {"name": "High", "optionId": "IFSSO_high"}}
widgets["2"]["parent"] = "I_acme_widgets_1"
widgets["2"]["blockedBy"] = ["I_acme_other_3"]
widgets["2"]["closedBy"] = [{"number": 60, "state": "MERGED"}, {"number": 61, "state": "OPEN"},
                            {"number": 7, "state": "CLOSED", "repo": "octo/lib"}]
widgets["4"]["labels"] = ["size:S", "size:L"]
widgets["5"]["viewerCanSetFields"] = False
# A parent-to-child chain 1 -> 6 -> 7 -> 8 -> 9 -> 10 -> 11: walked from 1,
# issue 10 sits at depth 5, so its child 11 falls past the depth cap.
for child, parent in (("6", "1"), ("7", "6"), ("8", "7"), ("9", "8"), ("10", "9")):
    widgets[child]["parent"] = "I_acme_widgets_" + parent
# Every issue connection a script reads runs past one page of 100 somewhere:
# issue 3's sub-issues; issue 12's labels, assignees, blocked-by and blocking edges,
# its project items on other boards before the one on PVT_1, that item's field
# values before its status, and its native field values before its priority.
# Each value the tests read sits past page one.
big = {}
for n in range(100, 210):
    big[str(n)] = issue("acme/widgets", n, "Child %d" % n, parent="I_acme_widgets_3", blockedBy=["I_acme_widgets_12"])
widgets.update(big)
widgets["11"] = issue("acme/widgets", 11, "Leaf", parent="I_acme_widgets_10")
widgets["50"] = issue("acme/widgets", 50, "A pull request", pullRequest=True)
many_fields = {"PVTF_other%d" % n: {"number": n} for n in range(110)}
many_fields["PVTSSF_status"] = {"name": "In progress", "optionId": "OPT_inprogress"}
many_issue_fields = {"IFSS_other%d" % n: {"name": "x", "optionId": "IFSSO_x"} for n in range(105)}
many_issue_fields["IFSS_priority"] = {"name": "High", "optionId": "IFSSO_high"}
widgets["12"] = issue(
    "acme/widgets", 12, "Many of everything",
    labels=["lbl-%03d" % n for n in range(119)] + ["size:L"],
    assignees=["user-%03d" % n for n in range(1, 106)],
    blockedBy=["I_acme_widgets_%d" % n for n in range(100, 210)],
    projectItems=[{"id": "PVTI_12_%d" % n, "project": "PVT_other%d" % n, "fields": {}} for n in range(105)]
    + [{"id": "PVTI_12", "project": "PVT_1", "fields": many_fields}],
    issueFields=many_issue_fields)
state = {
    "current": "acme/widgets",
    "user": "octocat",
    "repos": {
        "acme/widgets": {"issues": widgets, "config": config,
                         "validLabels": ["bug", "docs", "size:S", "size:M", "size:L"],
                         "collaborators": ["octocat", "hubot"] + ["user-%03d" % n for n in range(1, 106)]},
        "acme/other": {"issues": {"3": issue("acme/other", 3, "Other repo issue")}, "config": None,
                       "validLabels": ["bug"], "collaborators": ["octocat"]},
        "acme/stale": {"issues": {}, "config": "---\nschema-version: 5\n---\n", "validLabels": [],
                       "collaborators": ["octocat"]},
        "acme/jira": {"issues": {}, "config": jira_config, "validLabels": [], "collaborators": ["octocat"]},
        "octo/lib": {"issues": {"5": issue("octo/lib", 5, "Library issue")}, "config": None,
                     "validLabels": [], "collaborators": ["octocat"]},
        "corp/tools": {"host": "ghe.example.com", "issues": {}, "config": None, "validLabels": ["bug"],
                       "collaborators": ["octocat"]},
    },
    "projectFields": ["PVTSSF_status", "PVTF_prio"] + list(many_fields),
    "projectOptions": {"OPT_backlog": "Backlog", "OPT_inprogress": "In progress", "OPT_done": "Done"},
    "issueFieldIds": ["IFSS_priority"],
    "issueFieldOptions": {"IFSSO_high": "High", "IFSSO_medium": "Medium", "IFSSO_low": "Low"},
    "issueTypes": {"IT_bug": "Bug", "IT_feature": "Feature", "IT_debt": "Tech Debt"},
}
# What issues-discover reads: acme's boards, the fields of board 1 -- the
# number and single-select ones past a first page of text fields -- and
# acme/widgets' native issue fields and issue types, each list mixing in the
# kinds the script filters out.
board_fields = [{"id": "PVTF_text%d" % n, "name": "Text %d" % n, "dataType": "TEXT"} for n in range(105)]
board_fields += [
    {"id": "PVTF_title", "name": "Title", "dataType": "TITLE"},
    {"id": "PVTSSF_status", "name": "Status", "dataType": "SINGLE_SELECT",
     "options": [{"id": "OPT_backlog", "name": "Backlog"}, {"id": "OPT_done", "name": "Done"}]},
    {"id": "PVTF_prio", "name": "Priority", "dataType": "NUMBER"},
    {"id": "PVTIF_sprint", "name": "Sprint", "dataType": "ITERATION"},
]
state["owners"] = {"acme": {"projects": [
    {"number": 1, "title": "Roadmap", "id": "PVT_1", "fields": board_fields},
    {"number": 2, "title": "Ops", "id": "PVT_2", "fields": []},
]}}
state["repos"]["acme/widgets"]["issueFields"] = [
    {"__typename": "IssueFieldSingleSelect", "name": "Priority", "dataType": "SINGLE_SELECT", "id": "IFSS_priority",
     "options": [{"id": "IFSSO_high", "name": "High"}, {"id": "IFSSO_low", "name": "Low"}]},
    {"__typename": "IssueFieldDate", "name": "Due", "dataType": "DATE"},
    {"__typename": "IssueFieldSingleSelect", "name": "Effort", "dataType": "SINGLE_SELECT", "id": "IFSS_effort",
     "options": [{"id": "IFSSO_e_low", "name": "Low"}]},
]
# Board 1's views, for issue-list: one that neither filters nor sorts, one
# that filters and sorts by a number field descending then the status field's
# option order, and one sorting by a field issue-list cannot order by.
status_field = {"id": "PVTSSF_status", "name": "Status", "dataType": "SINGLE_SELECT",
                "options": [{"id": "OPT_backlog"}, {"id": "OPT_inprogress"}, {"id": "OPT_done"}]}
state["projects"] = {"PVT_1": {"views": [
    {"number": 1, "name": "Board", "filter": "", "sortByFields": []},
    {"number": 2, "name": "Ready queue", "filter": "label:bug OR label:docs", "sortByFields": [
        {"direction": "DESC", "field": {"id": "PVTF_prio", "name": "Priority", "dataType": "NUMBER"}},
        {"direction": "ASC", "field": status_field}]},
    {"number": 3, "name": "Roadmap", "filter": "", "sortByFields": [
        {"direction": "ASC", "field": {"id": "PVTF_assignees", "name": "Assignees", "dataType": "ASSIGNEES"}}]},
]}}
state["repos"]["acme/widgets"]["issueTypes"] = [
    {"id": "IT_bug", "name": "Bug", "isEnabled": True},
    {"id": "IT_legacy", "name": "Legacy", "isEnabled": False},
    {"id": "IT_feature", "name": "Feature", "isEnabled": True},
]
json.dump(state, open(path, "w"), indent=1)
PY

# new_case <config-text or "none">: a fresh repo, state and call log.
new_case() {
  gql_audit
  CASES=$((CASES + 1))
  CASE_DIR="$SANDBOX/case-$CASES"
  mkdir -p "$CASE_DIR/repo"
  git -C "$CASE_DIR/repo" init -q
  # The fake answers `gh repo view` with its current repository whatever URL
  # it is given; github-ref only needs an origin to hand it.
  git -C "$CASE_DIR/repo" remote add origin https://github.com/acme/widgets
  if [ "$1" != none ]; then
    mkdir -p "$CASE_DIR/repo/.issues"
    printf '%s\n' "$1" >"$CASE_DIR/repo/.issues/repo-config.md"
  fi
  cp "$BASE_STATE" "$CASE_DIR/state.json"
  : >"$CASE_DIR/gh.log"
  : >"$CASE_DIR/sleep.log"
}

# run <verb> <args...>: run a script under /bin/bash in the case repo; sets
# RC and OUT (stdout and stderr together).
run() {
  run_in "$CASE_DIR/repo" "$@"
}

# run_in <dir> <verb> <args...>: the same, from <dir>.
run_in() {
  local dir=$1 verb=$2
  shift 2
  OUT=$(cd "$dir" &&
    PATH="$SANDBOX/bin:$GITHUB_TOOLS_BIN:$PATH" FAKE_GH_STATE="$CASE_DIR/state.json" FAKE_GH_LOG="$CASE_DIR/gh.log" \
      FAKE_SLEEP_LOG="$CASE_DIR/sleep.log" XDG_CONFIG_HOME="$CASE_DIR/xdg" GIT_CEILING_DIRECTORIES="$SANDBOX" \
      /bin/bash "$BIN/$verb" "$@" 2>&1)
  RC=$?
}

pass() { echo "PASS  $1"; }
failed() {
  echo "FAIL  $1"
  echo "      $2"
  printf '%s\n' "$OUT" | sed 's/^/      | /'
  FAILURES=$((FAILURES + 1))
}

# expect <name> <rc> <substring>...: RC is <rc> and OUT holds each substring.
expect() {
  local name=$1 rc=$2 s
  shift 2
  if [ "$RC" != "$rc" ]; then
    failed "$name" "expected exit $rc, got $RC"
    return
  fi
  for s in "$@"; do
    case "$OUT" in
      *"$s"*) ;;
      *)
        failed "$name" "missing: $s"
        return
        ;;
    esac
  done
  pass "$name"
}

# expect_absent <name> <substring>: OUT does not hold it.
expect_absent() {
  case "$OUT" in
    *"$2"*) failed "$1" "unexpected: $2" ;;
    *) pass "$1" ;;
  esac
}

# state <jq-program>: query the case's fake GitHub.
state() {
  jq -r "$1" "$CASE_DIR/state.json"
}

# check <actual> <expected> <name>: the two strings are equal.
check() {
  if [ "$1" = "$2" ]; then pass "$3"; else
    OUT="expected: $2${ISS_NL}actual:   $1"
    failed "$3" "state mismatch"
  fi
}
ISS_NL='
'

# gql_scope <text>: the owner= and repo= fields, space-joined, of the case's
# last GraphQL call whose query holds <text>.
gql_scope() {
  jq -r --arg t "$1" 'select(index("graphql") != null and any(.[]; startswith("query=") and contains($t)))
    | [.[] | select(startswith("owner=") or startswith("repo="))] | join(" ")' "$CASE_DIR/gh.log" | tail -n 1
}

# The GraphQL calls gql_audit has read, and the cases it has failed.
GQL_CALLS=0
GQL_BAD=0

# gql_audit: fail the current case when one of its GraphQL calls carries an
# owner= field other than once, or a repo= field more than once. new_case runs
# it on the case it replaces, and clear_log before it empties the call log.
gql_audit() {
  local n bad
  [ -n "${CASE_DIR:-}" ] && [ -f "$CASE_DIR/gh.log" ] || return 0
  n=$(jq -c 'select(index("graphql") != null)' "$CASE_DIR/gh.log" | wc -l | tr -d ' ')
  GQL_CALLS=$((GQL_CALLS + n))
  bad=$(jq -c 'select(index("graphql") != null)
    | select(([.[] | select(startswith("owner="))] | length) != 1
             or ([.[] | select(startswith("repo="))] | length) > 1)' "$CASE_DIR/gh.log")
  [ -n "$bad" ] || return 0
  GQL_BAD=$((GQL_BAD + 1))
  OUT=$bad
  failed "case $CASES: every GraphQL call carries owner= once and repo= at most once" "offending calls"
}

# clear_log: audit the case's calls so far, then empty its call log, so a
# check can count the calls made after it.
clear_log() {
  gql_audit
  : >"$CASE_DIR/gh.log"
}

# args_for <verb>: sets ARGS to arguments that pass the verb's usage check,
# so a gate case reaches the repo-config read rather than stopping at usage.
args_for() {
  case "$1" in
    issue-field-options) ARGS=(status) ;;
    issue-create) ARGS=(--title x --body-file x) ;;
    issue-comment) ARGS=(2 --body-file x) ;;
    issue-update) ARGS=(2 --title x) ;;
    issue-set-blocked-by | issue-set-blocks | issue-unset-blocked-by | issue-unset-blocks | issue-set-child | issue-set-parent | issue-unset-child)
      ARGS=(2 3)
      ;;
    issue-set-priority | issue-set-size | issue-set-status | issue-set-type) ARGS=(2 x) ;;
    issue-list) ARGS=(--status Done) ;;
    *) ARGS=(2) ;;
  esac
}

# ---------------------------------------------------------------------------
# Every script: the repo-config and tracker gates.
# ---------------------------------------------------------------------------

for verb in $VERBS; do
  new_case none
  args_for "$verb"
  run "$verb" "${ARGS[@]}"
  expect "$verb: missing repo-config" 1 "This repo has no \`.issues/repo-config.md\`. Run \`/repo-config\` to create one."

  new_case "---
schema-version: 5
source-control: GitHub
---"
  args_for "$verb"
  run "$verb" "${ARGS[@]}"
  expect "$verb: stale schema-version" 1 "is at schema-version \`5\`; this skill requires \`6\`"

  new_case "---
source-control: GitHub
---"
  args_for "$verb"
  run "$verb" "${ARGS[@]}"
  expect "$verb: absent schema-version" 1 "predates schema versioning"

  new_case "$(printf '%s\n' "$FRONT_MATTER" | sed 's/^issues: GitHub$/issues: Jira/')"
  args_for "$verb"
  run "$verb" "${ARGS[@]}"
  expect "$verb: Jira exits non-zero" 1 "\`issues: Jira\` is configured, and this script serves only the GitHub backend."
  check "$(wc -l <"$CASE_DIR/gh.log" | tr -d ' ')" 0 "$verb: Jira makes no gh call"
done

for verb in issue-close issue-set-status issue-set-type issue-sub-list issue-unset-parent issue-update issue-view issue-view-tree; do
  new_case "$CONFIG_MAIN"
  case "$verb" in
    issue-set-status) run "$verb" 999 Done ;;
    issue-set-type) run "$verb" 999 Bug ;;
    issue-update) run "$verb" 999 --title x ;;
    *) run "$verb" 999 ;;
  esac
  expect "$verb: issue not found" 1 "issue \`#999\` not found in \`acme/widgets\`"
done

new_case "$(printf '%s\n' "$FRONT_MATTER" | sed 's/^issue-link-prefix.*$//')"
run issue-view 2
expect "incomplete front-matter names the field" 1 "is missing the canonical field \`issue-link-prefix\`"

# with_link_prefix <config> <prefix>: the config with issue-link-prefix set to
# <prefix>.
with_link_prefix() {
  printf '%s\n' "$1" | sed "s|^issue-link-prefix:.*\$|issue-link-prefix: \"$2\"|"
}
BAD_PREFIX_MESSAGE="which is neither \`#\`, empty, nor at most 100 letters, digits, \`.\`, \`_\` and \`-\`. Run \`/repo-config\` to fix it."
PREFIX_100=$(printf '%0100d' 0 | tr 0 a)
PREFIX_101=${PREFIX_100}a

# An issue-link-prefix other than # or empty that is not a valid repository
# name is a config error wherever a repo-config is read: the current
# repo's, before any gh call, even when every operand names another repository
# ...
for verb in $VERBS; do
  new_case "$(with_link_prefix "$CONFIG_MAIN" 'x##')"
  args_for "$verb"
  run "$verb" "${ARGS[@]}"
  expect "$verb: a local issue-link-prefix with # is refused" 1 \
    "This repo's \`.issues/repo-config.md\` sets \`issue-link-prefix\` to \`x##\`, $BAD_PREFIX_MESSAGE"
  check "$(wc -l <"$CASE_DIR/gh.log" | tr -d ' ')" 0 "$verb: a local issue-link-prefix with #: no gh call"
done
new_case "$(with_link_prefix "$CONFIG_MAIN" 'https://h/')"
run issue-view octo/lib#5
expect "issue-view: a local https:// issue-link-prefix is refused for another repo's issue too" 1 \
  "sets \`issue-link-prefix\` to \`https://h/\`, $BAD_PREFIX_MESSAGE"
check "$(wc -l <"$CASE_DIR/gh.log" | tr -d ' ')" 0 "issue-view: a local https:// issue-link-prefix: no gh call"
new_case "$(with_link_prefix "$CONFIG_MAIN" 'a b')"
run issue-view 'a b2'
expect "issue-view: a local issue-link-prefix with a space is refused" 1 \
  "sets \`issue-link-prefix\` to \`a b\`, $BAD_PREFIX_MESSAGE"
check "$(wc -l <"$CASE_DIR/gh.log" | tr -d ' ')" 0 "issue-view: a local issue-link-prefix with a space: no gh call"
new_case "$(with_link_prefix "$FRONT_MATTER" 'x#')"
run issue-branch-prefix
expect "issue-branch-prefix: a local issue-link-prefix with # is refused" 1 \
  "sets \`issue-link-prefix\` to \`x#\`, $BAD_PREFIX_MESSAGE"
new_case "$(with_link_prefix "$CONFIG_MAIN" "$PREFIX_101")"
run issue-view "${PREFIX_101}2"
expect "issue-view: a local 101-character issue-link-prefix is refused" 1 \
  "sets \`issue-link-prefix\` to \`$PREFIX_101\`, $BAD_PREFIX_MESSAGE"
check "$(wc -l <"$CASE_DIR/gh.log" | tr -d ' ')" 0 "issue-view: a local 101-character issue-link-prefix: no gh call"
# A non-ASCII letter is refused under a UTF-8 locale too, where a bracket range
# can match letters outside ASCII.
for prefix in 'é-' 'aé' 'ÀB'; do
  new_case "$(with_link_prefix "$CONFIG_MAIN" "$prefix")"
  LC_ALL=en_US.UTF-8 run issue-view "${prefix}2"
  expect "issue-view: a non-ASCII issue-link-prefix $prefix is refused under a UTF-8 locale" 1 \
    "sets \`issue-link-prefix\` to \`$prefix\`, $BAD_PREFIX_MESSAGE"
  check "$(wc -l <"$CASE_DIR/gh.log" | tr -d ' ')" 0 "issue-view: a non-ASCII issue-link-prefix $prefix: no gh call"
done

# ... and a target's, before the target's issue is read or written.
new_case "$CONFIG_MAIN"
printf 'New body.\n' >"$CASE_DIR/repo/new.md"
jq --arg cfg "$(with_link_prefix "$CONFIG_MAIN" 'x##')" \
  '.repos["acme/prefixed"] = {issues: {"1": .repos["acme/other"].issues["3"]}, config: $cfg,
    validLabels: [], collaborators: ["octocat"]}' "$CASE_DIR/state.json" >"$CASE_DIR/state.new" &&
  mv "$CASE_DIR/state.new" "$CASE_DIR/state.json"
TARGET_PREFIX_MESSAGE="target repo \`acme/prefixed\`: This repo's \`.issues/repo-config.md\` sets \`issue-link-prefix\` to \`x##\`, $BAD_PREFIX_MESSAGE"
run issue-create acme/prefixed --title "Prefixed" --body-file new.md
expect "issue-create <repo>: a target issue-link-prefix with # is refused" 1 "$TARGET_PREFIX_MESSAGE"
check "$(state '.repos["acme/prefixed"].issues | length')" 1 "issue-create <repo>: nothing created under a bad target prefix"
run issue-create acme/prefixed --title "Prefixed" --body-file new.md --parent 12
expect "issue-create <repo> --parent N: a target issue-link-prefix with # is refused" 1 "$TARGET_PREFIX_MESSAGE"
run issue-view acme/prefixed#1
expect "issue-view: a target issue-link-prefix with # is refused" 1 "$TARGET_PREFIX_MESSAGE"
run issue-field-options acme/prefixed --all
expect "issue-field-options <repo>: a target issue-link-prefix with # is refused" 1 "$TARGET_PREFIX_MESSAGE"
jq --arg cfg "$(with_link_prefix "$CONFIG_MAIN" 'a b')" '.repos["acme/prefixed"].config = $cfg' \
  "$CASE_DIR/state.json" >"$CASE_DIR/state.new" && mv "$CASE_DIR/state.new" "$CASE_DIR/state.json"
run issue-create acme/prefixed --title "Prefixed" --body-file new.md
expect "issue-create <repo>: a target issue-link-prefix with a space is refused" 1 \
  "target repo \`acme/prefixed\`: This repo's \`.issues/repo-config.md\` sets \`issue-link-prefix\` to \`a b\`, $BAD_PREFIX_MESSAGE"
check "$(state '.repos["acme/prefixed"].issues | length')" 1 \
  "issue-create <repo>: nothing created under a target prefix with a space"
jq --arg cfg "$(with_link_prefix "$CONFIG_MAIN" "$PREFIX_101")" '.repos["acme/prefixed"].config = $cfg' \
  "$CASE_DIR/state.json" >"$CASE_DIR/state.new" && mv "$CASE_DIR/state.new" "$CASE_DIR/state.json"
run issue-create acme/prefixed --title "Prefixed" --body-file new.md --parent "${PREFIX_101}1"
expect "issue-create <repo> --parent: a 101-character target issue-link-prefix is refused" 1 \
  "target repo \`acme/prefixed\`: This repo's \`.issues/repo-config.md\` sets \`issue-link-prefix\` to \`$PREFIX_101\`, $BAD_PREFIX_MESSAGE"
check "$(state '.repos["acme/prefixed"].issues | length')" 1 \
  "issue-create <repo>: nothing created under a 101-character target prefix"

# An empty prefix, and one that is a valid repository name, up to 100
# characters, are accepted.
for prefix in '' 'GH-' 'a.B_9-' "$PREFIX_100"; do
  new_case "$(with_link_prefix "$CONFIG_MAIN" "$prefix")"
  run issue-view "${prefix}2"
  expect "issue-view: issue-link-prefix $prefix is accepted" 0 "#2 Widget issue 2    (OPEN)"
done

# ---------------------------------------------------------------------------
# Reads.
# ---------------------------------------------------------------------------

new_case "$CONFIG_MAIN"
run issue-view 2
expect "issue-view: full block" 0 \
  "#2 Widget issue 2    (OPEN)" "https://github.com/acme/widgets/issues/2" \
  "Labels:     bug, size:S" "Assignees:  octocat" "Type:       Bug" \
  "Status:     In progress" "Priority:   High" "Size:       S" \
  "Parent:     #1 Widget issue 1" "Blocked by:${ISS_NL}  - other#3 Other repo issue" \
  "Sub-issues:${ISS_NL}  (none)" "Body:${ISS_NL}Body of 2."
expect "issue-view: closed-by lists every closing PR, closed and merged ones included" 0 \
  "Parent:     #1 Widget issue 1${ISS_NL}closed-by: #60 (MERGED), #61 (OPEN), octo/lib#7 (CLOSED)${ISS_NL}"

run issue-view 4
expect "issue-view: two size labels read (multiple), off-board status" 0 \
  "Size:       (multiple)" "Status:     (not on project board)" "Priority:   (none)" "Parent:     (none)"
expect "issue-view: closed-by reads none when no PR closes the issue" 0 "${ISS_NL}closed-by: none${ISS_NL}"

new_case "$CONFIG_NO_BLOCK"
run issue-view 2
expect_absent "issue-view: no github-project block omits slot rows" "Status:"

new_case "$CONFIG_MAIN"
run issue-sub-list 3
expect "issue-sub-list: pages past one page" 0 "Sub-issues of #3 \"Widget issue 3\":" "  - #100 Child 100" "  - #209 Child 209"
check "$(printf '%s\n' "$OUT" | grep -c '^  - ')" 110 "issue-sub-list: all 110 children listed"
run issue-sub-list 2
expect "issue-sub-list: none" 0 "  (none)"

run issue-view-tree 1
expect "issue-view-tree: walks and caps depth" 0 \
  "#1 Widget issue 1  https://github.com/acme/widgets/issues/1" \
  "  #2 Widget issue 2  " "    Blocked by:${ISS_NL}      - other#3 Other repo issue" \
  "          #10 Widget issue 10  " "            ... (depth cap)"
expect_absent "issue-view-tree: nothing past the cap" "#11 Leaf"

new_case "$CONFIG_MAIN"
run issue-field-options
expect "issue-field-options: every slot" 0 \
  "status: single-select (default: Backlog)${ISS_NL}  Backlog${ISS_NL}  In progress${ISS_NL}  Done" \
  "priority: issue-field (default: Medium)${ISS_NL}  High${ISS_NL}  Medium${ISS_NL}  Low" \
  "size: label (default: M)${ISS_NL}  S${ISS_NL}  M${ISS_NL}  L"
run issue-field-options effort
expect "issue-field-options: unconfigured slot" 0 "effort: unconfigured"
run issue-field-options size
expect "issue-field-options: one slot of the current repository" 0 "size: label (default: M)${ISS_NL}  S${ISS_NL}  M${ISS_NL}  L"
expect_absent "issue-field-options: only that slot" "status:"
run issue-field-options --all
expect "issue-field-options --all: every slot of the current repository" 0 \
  "status: single-select (default: Backlog)" "size: label (default: M)"
check "$(wc -l <"$CASE_DIR/gh.log" | tr -d ' ')" 0 "issue-field-options: makes no gh call"

new_case "$(printf '%s\n' "$CONFIG_MAIN" | sed -e 's/default: Backlog/default: in PROGRESS/' -e '/default: Medium/d')"
run issue-field-options
expect "issue-field-options: a default in the options' own capitalization" 0 \
  "status: single-select (default: In progress)${ISS_NL}  Backlog" "priority: issue-field${ISS_NL}  High"
expect_absent "issue-field-options: no default reported for a slot without one" "priority: issue-field ("

new_case "$CONFIG_NUMBER"
run issue-field-options
expect "issue-field-options: number bounds and skip" 0 "priority: number (default: 3)${ISS_NL}  min: 1${ISS_NL}  max: 9" "size: unconfigured"
new_case "$CONFIG_NO_BLOCK"
run issue-field-options
expect "issue-field-options: no block" 0 "No fields configured."
run issue-field-options acme/widgets --all
expect "issue-field-options <repo> --all: the target's slots, not this repo's" 0 \
  "status: single-select (default: Backlog)${ISS_NL}  Backlog${ISS_NL}  In progress${ISS_NL}  Done" \
  "priority: issue-field (default: Medium)${ISS_NL}  High${ISS_NL}  Medium${ISS_NL}  Low" \
  "size: label (default: M)${ISS_NL}  S${ISS_NL}  M${ISS_NL}  L"
check "$(grep -c '"repos/acme/widgets/contents/.issues/repo-config.md"' "$CASE_DIR/gh.log")" 1 \
  "issue-field-options <repo>: reads the target's repo-config"
run issue-field-options --all widgets
expect "issue-field-options --all <repo>: the repo form names a repo under the current owner" 0 \
  "status: single-select (default: Backlog)"
run issue-field-options acme/widgets size
expect "issue-field-options <repo> <slot>: one slot" 0 "size: label (default: M)${ISS_NL}  S${ISS_NL}  M${ISS_NL}  L"
expect_absent "issue-field-options <repo> <slot>: only the named slot" "status:"
run issue-field-options acme/other --all
expect "issue-field-options <repo>: target without repo-config" 0 "No fields configured."
run issue-field-options acme/other status
expect "issue-field-options <repo>: a slot in a target without repo-config" 0 "status: unconfigured"
run issue-field-options acme/stale --all
expect "issue-field-options <repo>: stale target schema aborts" 1 \
  "target repo \`acme/stale\`: This repo's \`.issues/repo-config.md\` is at schema-version \`5\`"
run issue-field-options acme/jira --all
expect "issue-field-options <repo>: Jira target exits non-zero" 1 \
  "\`issues: Jira\` is configured, and this script serves only the GitHub backend."
run issue-field-options a//b status
expect "issue-field-options <repo>: a malformed repository is a usage error" 2 "\`a//b\` is not a repository"
run issue-field-options --repo acme/widgets
expect "issue-field-options --repo: a usage error naming the positional form" 2 \
  "\`--repo\` is not an issue-field-options flag; name the repository positionally: issue-field-options <repo> <slot>"
run issue-field-options acme/widgets status priority
expect "issue-field-options: three positionals is a usage error" 2 "usage: issue-field-options"
run issue-field-options acme/widgets status --all
expect "issue-field-options: --all with a slot is a usage error" 2 "\`--all\` reports every slot, so it takes no slot"

new_case "$(printf '%s\n' "$FRONT_MATTER" | sed 's/^issues: GitHub$/issues: Jira/')"
run issue-field-options acme/widgets status
expect "issue-field-options <repo>: the invoking repo's tracker is not read" 0 \
  "status: single-select (default: Backlog)${ISS_NL}  Backlog${ISS_NL}  In progress${ISS_NL}  Done"
new_case none
run issue-field-options acme/widgets priority
expect "issue-field-options <repo>: no local repo-config needed" 0 "priority: issue-field (default: Medium)${ISS_NL}  High"
run issue-field-options ghe.example.com/corp/tools --all
expect "issue-field-options host/owner/repo: a target on another host" 0 "No fields configured."
check "$(jq -c 'select(.[0] == "api")' "$CASE_DIR/gh.log" | tail -n 1)" \
  '["api","--hostname","ghe.example.com","repos/corp/tools/contents/.issues/repo-config.md","--jq",".content"]' \
  "issue-field-options host/owner/repo: reads the target's repo-config on its host"

# ---------------------------------------------------------------------------
# Board listing. The fake returns every item on board 1 whatever the search
# says, so a line for an item the search would exclude shows issue-list
# printing what it was given rather than filtering it.
# ---------------------------------------------------------------------------

TAB=$(printf '\t')

# edit_state <jq-program>: rewrite the case's fake GitHub with <jq-program>.
edit_state() {
  jq "$1" "$CASE_DIR/state.json" >"$CASE_DIR/state.new" && mv "$CASE_DIR/state.new" "$CASE_DIR/state.json"
}

# last_search: the search the case's last board items query sent.
last_search() {
  jq -r '.[] | select(startswith("search=")) | sub("^search="; "")' "$CASE_DIR/gh.log" | tail -n 1
}

# refs: the issue references OUT lists, in order, joined with spaces.
refs() {
  printf '%s\n' "$OUT" | awk -F'\t' 'NF >= 7 { printf "%s%s", sep, $1; sep = " " }'
}

# Board 1 holds #2 and #12 at position 0. #12 runs past one page in its
# labels, assignees, blockers, field values and native field values.
new_case "$CONFIG_MAIN"
run issue-list --status 'in PROGRESS'
check "$OUT" "#2${TAB}In progress${TAB}High${TAB}S${TAB}1${TAB}octocat${TAB}Widget issue 2${ISS_NL}#12${TAB}In progress${TAB}High${TAB}L${TAB}110${TAB}$(seq -f 'user-%03g' 1 105 | paste -sd, -)${TAB}Many of everything" \
  "issue-list: one tab-separated line per item, in column order, past one page of each list"
check "$(last_search)" 'repo:acme/widgets status:"In progress" is:issue is:open' \
  "issue-list: the search names the repo, the status as configured, and open issues"
check "$(gql_scope 'ProjectV2FieldCommon { name }') / $(gql_scope 'items(first')" "owner=acme / owner=acme" \
  "issue-list: the board-field and board-item reads by project node carry the board's owner and no repo"

edit_state '.repos["acme/other"].issues["3"].state = "CLOSED"
  | .repos["acme/widgets"].issues["3"].projectItems += [{id: "PVTI_L3", project: "PVT_1", position: 1,
      fields: {PVTSSF_status: {name: "Done", optionId: "OPT_done"}}}]'
run issue-list --status Done
expect "issue-list: a closed blocker is not counted, and an unset slot reads -" 0 \
  "#2${TAB}In progress${TAB}High${TAB}S${TAB}0${TAB}octocat${TAB}" "#3${TAB}Done${TAB}-${TAB}-${TAB}0${TAB}-${TAB}Widget issue 3"
check "$(refs)" "#2 #12 #3" "issue-list: drops no item the connection returns"

# Across pages: 110 more items, in descending position by number.
new_case "$CONFIG_MAIN"
edit_state '.repos["acme/widgets"].issues |= with_entries(
  if (.key | tonumber) >= 100 and (.key | tonumber) < 210
  then .value.projectItems += [{id: "PVTI_L\(.key)", project: "PVT_1", position: (1000 - (.key | tonumber)), fields: {}}]
  else . end)'
run issue-list --status Backlog
check "$(refs)" "#2 #12 $(seq -f '#%g' 209 -1 100 | paste -sd' ' -)" "issue-list: lines keep the connection's order across pages"
check "$(jq -c 'select(any(.[]; startswith("search=")))' "$CASE_DIR/gh.log" | wc -l | tr -d ' ')" 2 \
  "issue-list: the items are read in two pages"
run issue-list --status Backlog --limit 3
check "$(refs)" "#2 #12 #209" "issue-list: --limit prints the first lines after ordering"
run issue-list --status Backlog --limit 0
check "$OUT" "" "issue-list: --limit 0 prints nothing"

# A view that sorts by priority descending, then by status in option order.
new_case "$CONFIG_MAIN"
edit_state '
  def put(n; pos; fields): .repos["acme/widgets"].issues[n | tostring].projectItems +=
    [{id: "PVTI_L\(n)", project: "PVT_1", position: pos, fields: fields}];
  def st(o; name): {PVTSSF_status: {name: name, optionId: o}};
  put(3; 1; st("OPT_backlog"; "Backlog") + {PVTF_prio: {number: 5}})
  | put(4; 2; st("OPT_done"; "Done") + {PVTF_prio: {number: 9}})
  | put(5; 3; st("OPT_backlog"; "Backlog"))
  | put(6; 4; st("OPT_inprogress"; "In progress") + {PVTF_prio: {number: 5}})
  | put(7; 5; st("OPT_backlog"; "Backlog") + {PVTF_prio: {number: 5}})'
run issue-list --status Backlog
check "$(refs)" "#2 #12 #3 #4 #5 #6 #7" "issue-list: without --view, position order"
run issue-list --status Backlog --view board
check "$(refs)" "#2 #12 #3 #4 #5 #6 #7" "issue-list: a view with no sort fields keeps position order"
check "$(last_search)" 'repo:acme/widgets status:"Backlog" is:issue is:open' "issue-list: a view with no filter adds no group"
run issue-list --status Backlog --view 'ready QUEUE'
check "$(refs)" "#4 #3 #7 #6 #5 #2 #12" \
  "issue-list: a view's sort fields order the lines, stably, in their direction, with no value last"
check "$(last_search)" '(label:bug OR label:docs) repo:acme/widgets status:"Backlog" is:issue is:open' \
  "issue-list: the view's filter leads the search, parenthesized"
run issue-list --status Backlog --view 2 --limit 2
check "$(refs)" "#4 #3" "issue-list: a view named by number, and --limit after its sort"
run issue-list --status Backlog --view roadmap
expect "issue-list: a sort field it cannot read aborts" 1 \
  "view \`Roadmap\` sorts by \`Assignees\`, a \`ASSIGNEES\` field, which this verb cannot order by"
check "$(refs)" "" "issue-list: an unreadable sort field prints no issue line"
run issue-list --status Backlog --view nope
expect "issue-list: an unknown view lists the board's views" 1 \
  "no view \`nope\` on the project board. Views: \`Board, Ready queue, Roadmap\`"
check "$(refs)" "" "issue-list: an unknown view prints no issue line"

# The assignee group.
run issue-list --status Done --assignee a --assignee b --unassigned
check "$(last_search)" 'repo:acme/widgets status:"Done" is:issue is:open (assignee:a,b OR no:assignee)' \
  "issue-list: --assignee and --unassigned are one parenthesized OR group"
run issue-list --status Done --assignee a --assignee b
check "$(last_search)" 'repo:acme/widgets status:"Done" is:issue is:open assignee:a,b' "issue-list: --assignee alone has no OR"
run issue-list --status Done --unassigned --view 2
check "$(last_search)" '(label:bug OR label:docs) repo:acme/widgets status:"Done" is:issue is:open no:assignee' \
  "issue-list: --unassigned alone has no OR"
run issue-list --status Done --assignee mona_acme --assignee a-b
check "$(last_search)" 'repo:acme/widgets status:"Done" is:issue is:open assignee:mona_acme,a-b' \
  "issue-list: an Enterprise Managed User's login, with its _, is an assignee"

# Aborts and usage errors.
run issue-list --status Ready
expect "issue-list: a status outside the slot's options" 1 \
  "value \`Ready\` is not in \`status\`'s options. Known options: \`Backlog, In progress, Done\`."
check "$(refs)" "" "issue-list: an unknown status prints no issue line"
for call in "issue-list" "issue-list --status" "issue-list --status Done --limit x" "issue-list --status Done --assignee a,b" \
  "issue-list --status Done --sort x" "issue-list widgets other --status Done"; do
  run $call
  expect "$call: a usage error" 2 "issue-list"
done
run issue-list --status Done --limit x
expect "issue-list: a non-integer --limit prints the synopsis" 2 "\`--limit\` takes a non-negative integer, not \`x\`; usage: issue-list"
run issue-list acme/other --status Done
expect "issue-list <repo>: a target without repo-config" 1 "\`acme/other\` has no \`.issues/repo-config.md\`"
run issue-list acme/jira --status Done
expect "issue-list <repo>: a Jira-tracked target" 1 "\`issues: Jira\` is configured"
# One trailing / is ignored on every form, and two are refused.
for target in other/ acme/other/ github.com/acme/other/ https://github.com/acme/other/; do
  run issue-list "$target" --status Done
  expect "issue-list $target: one trailing / is ignored" 1 "\`acme/other\` has no \`.issues/repo-config.md\`"
done
for target in other// acme/other// github.com/acme/other// https://github.com/acme/other//; do
  run issue-list "$target" --status Done
  expect "issue-list $target: two trailing / are refused" 2 "\`$target\` is not a repository"
done

new_case none
jq --arg cfg "$CONFIG_MAIN" '.repos["acme/other"].config = $cfg
  | .repos["acme/other"].issues["3"].projectItems += [{id: "PVTI_O3", project: "PVT_1", position: 1, fields: {}}]' \
  "$CASE_DIR/state.json" >"$CASE_DIR/state.new" && mv "$CASE_DIR/state.new" "$CASE_DIR/state.json"
# Each line's reference names the issue's own repository, so #2 and #12, which
# the fake returns whatever the search's repo: says, stay in acme/widgets.
run issue-list acme/other --status 'In progress'
check "$(refs)" "#2 #12 other#3" "issue-list <repo>: the target's repo-config governs, with none here"
check "$(last_search)" 'repo:acme/other status:"In progress" is:issue is:open' "issue-list <repo>: the search names the target"
run issue-list acme/widgets --status 'In progress'
expect "issue-list <repo>: naming the current repository reads its repo-config" 1 \
  "This repo has no \`.issues/repo-config.md\`."
jq --arg cfg "$CONFIG_MAIN" '.repos["octo/lib"].config = $cfg
  | .repos["octo/lib"].issues["5"].projectItems += [{id: "PVTI_L5", project: "PVT_1", position: 1, fields: {}}]' \
  "$CASE_DIR/state.json" >"$CASE_DIR/state.new" && mv "$CASE_DIR/state.new" "$CASE_DIR/state.json"
run issue-list github.com/octo/lib --status 'In progress'
check "$(refs)" "#2 #12 other#3 octo/lib#5" "issue-list <repo>: an issue under another owner names its owner and repository"

new_case "$(printf '%s\n' "$CONFIG_MAIN" | sed 's/^issue-link-prefix: "#"$/issue-link-prefix: GH-/')"
run issue-list --status 'In progress'
check "$(refs)" "GH-2 GH-12" "issue-list: an issue here prints with the repo-config's issue-link-prefix"

# A repository spelled as the issue-link-prefix here prints with its owner,
# since its repo#N would read back as an issue here -- whether the verb read
# the local repo-config itself or only a target's. An issue here prints with
# that prefix even when another repository is listed.
new_case "$(printf '%s\n' "$CONFIG_MAIN" | sed 's/^issue-link-prefix: "#"$/issue-link-prefix: other/')"
printf 'New body.\n' >"$CASE_DIR/repo/new.md"
run issue-create acme/other --title "Elsewhere" --body-file new.md
expect "issue-create <repo>: a repository named as the issue-link-prefix here names its owner" 0 \
  "Created issue acme/other#4 \"Elsewhere\""
run issue-view 2
expect "issue-view: a repository named as the issue-link-prefix names its owner" 0 \
  "Blocked by:${ISS_NL}  - acme/other#3 Other repo issue"
jq --arg cfg "$CONFIG_MAIN" '.repos["acme/other"].config = $cfg
  | .repos["acme/other"].issues["3"].projectItems += [{id: "PVTI_O3", project: "PVT_1", position: 1, fields: {}}]' \
  "$CASE_DIR/state.json" >"$CASE_DIR/state.new" && mv "$CASE_DIR/state.new" "$CASE_DIR/state.json"
run issue-list acme/other --status 'In progress'
check "$(refs)" "other2 other12 acme/other#3" \
  "issue-list <repo>: an issue here takes the issue-link-prefix here, and a repository named as it names its owner"

# The status group names the board field backing the status slot, as the
# board's filter grammar spells it.
new_case "$CONFIG_MAIN"
stage_field='def name(n): .owners.acme.projects[0].fields |= map(if .id == "PVTSSF_status" then .name = n else . end);'
edit_state "$stage_field name(\"Stage\")"
run issue-list --status Done
check "$(last_search)" 'repo:acme/widgets stage:"Done" is:issue is:open' "issue-list: a status field named Stage filters on stage"
edit_state "$stage_field name(\"Work Stage\")"
run issue-list --status Done
check "$(last_search)" 'repo:acme/widgets work-stage:"Done" is:issue is:open' \
  "issue-list: a multi-word status field filters on its hyphenated name"
edit_state '.owners.acme.projects[0].fields |= map(select(.id != "PVTSSF_status"))'
run issue-list --status Done
expect "issue-list: a status field gone from the board aborts" 1 \
  "project field \`PVTSSF_status\` no longer exists on project \`PVT_1\`"
check "$(refs)" "" "issue-list: a status field gone from the board prints no issue line"

# Only GitHub's NOT_FOUND on the board's node reads as a stale ID.
new_case "$CONFIG_MAIN"
edit_state '.boardError = "Something was not found"'
run issue-list --status Done
expect "issue-list: a board read failing otherwise reports GitHub's error" 1 \
  "GitHub GraphQL call failed: gh: Something was not found"
expect_absent "issue-list: a board read failing otherwise is not a stale ID" "may be stale"

new_case "$CONFIG_NO_BLOCK"
run issue-list --status Done
expect "issue-list: no github-project block" 1 "no \`github-project:\` block in \`repo-config.md\`" "\`/issues:repo-config\`"
new_case "$CONFIG_NUMBER"
run issue-list --status Done
expect "issue-list: no status slot" 1 "no \`status\` slot in \`github-project:\`" "\`/issues:repo-config\`"
new_case "$(printf '%s\n' "$CONFIG_MAIN" | sed 's/kind: single-select/kind: label/')"
run issue-list --status Done
expect "issue-list: a status slot that is no board field" 1 "the \`status\` slot in \`github-project:\` in \`repo-config.md\` is \`kind: label\`"
new_case "$(printf '%s\n' "$CONFIG_MAIN" | sed 's/project-id: PVT_1/project-id: PVT_9/')"
run issue-list --status Done
expect "issue-list: a board that does not resolve" 1 "project \`PVT_9\` did not resolve to a board on \`github.com\`" "\`/issues:repo-config\`"

# A bare word without --project is a repository under the current owner.
new_case "$CONFIG_MAIN"
run issue-list other --status Done
expect "issue-list <repo>: a bare word without --project is a repository here" 1 \
  "\`acme/other\` has no \`.issues/repo-config.md\`"

# ---------------------------------------------------------------------------
# A board named by --project or a URL: listed across the repositories on it,
# or in one, with no repo-config gating the run.
# ---------------------------------------------------------------------------

# board_state: board 1's Status field gains In progress and the board a Size
# field; acme/other's #3 and #4, acme/jira's #1 and acme/stale's #1 join it.
# acme/other has no repo-config, acme/jira's is Jira-tracked and acme/stale's
# at schema-version 5, so each of their rows reads its priority and size from
# the board's fields of those names.
board_state() {
  edit_state '
    def blank(nwo; n; title): {id: "I_\(nwo | sub("/"; "_"))_\(n)", number: n, title: title, state: "OPEN",
      labels: [], assignees: [], blockedBy: [], projectItems: [], issueFields: {}};
    def on_board(id; pos; fields): .projectItems += [{id: id, project: "PVT_1", position: pos, fields: fields}];
    .owners.acme.projects[0].fields |= (map(if .id == "PVTSSF_status" then .options = [{id: "OPT_backlog", name: "Backlog"},
        {id: "OPT_inprogress", name: "In progress"}, {id: "OPT_done", name: "Done"}] else . end)
      + [{id: "PVTSSF_size", name: "Size", dataType: "SINGLE_SELECT",
          options: [{id: "OPT_s", name: "S"}, {id: "OPT_l", name: "L"}]}])
    | .repos["acme/other"].issues["3"] |= on_board("PVTI_O3"; 1; {PVTSSF_status: {name: "Done", optionId: "OPT_done"},
        PVTF_prio: {number: 5}, PVTSSF_size: {name: "L", optionId: "OPT_l"}})
    | .repos["acme/other"].issues["4"] = (blank("acme/other"; 4; "Other repo issue 4") | on_board("PVTI_O4"; 2; {}))
    | .repos["acme/jira"].issues["1"] = (blank("acme/jira"; 1; "Jira issue") | on_board("PVTI_J1"; 3; {PVTF_prio: {number: 2}}))
    | .repos["acme/stale"].issues["1"] = (blank("acme/stale"; 1; "Stale issue")
        | on_board("PVTI_S1"; 4; {PVTSSF_size: {name: "S", optionId: "OPT_s"}}))'
}

# contents_reads <nwo>: how many repo-config reads the case made of <nwo>.
contents_reads() {
  jq -c --arg p "repos/$1/contents/" 'select(any(.[]; startswith($p)))' "$CASE_DIR/gh.log" | wc -l | tr -d ' '
}

BOARD_REFS="#2 #12 other#3 other#4 jira#1 stale#1"
new_case "$CONFIG_MAIN"
board_state
run issue-list acme --project 1 --status 'done'
board_out=$OUT
expect "issue-list <owner> --project: every repository's items, each row's slots from its own repo-config or the board" 0 \
  "#2${TAB}In progress${TAB}High${TAB}S${TAB}1${TAB}octocat${TAB}Widget issue 2" \
  "${ISS_NL}#12${TAB}In progress${TAB}High${TAB}L${TAB}110${TAB}" \
  "other#3${TAB}Done${TAB}5${TAB}L${TAB}0${TAB}-${TAB}Other repo issue${ISS_NL}" \
  "other#4${TAB}-${TAB}-${TAB}-${TAB}0${TAB}-${TAB}Other repo issue 4" \
  "jira#1${TAB}-${TAB}2${TAB}-${TAB}0${TAB}-${TAB}Jira issue" \
  "stale#1${TAB}-${TAB}-${TAB}S${TAB}0${TAB}-${TAB}Stale issue"
check "$(refs)" "$BOARD_REFS" "issue-list <owner> --project: drops no item, from any repository"
check "$(last_search)" 'status:"Done" is:issue is:open' \
  "issue-list <owner> --project: the search has no repo: term, and keys the board's Status option on status"
check "$(jq -r '.[] | select(startswith("owner="))' "$CASE_DIR/gh.log" | sort -u)" "owner=acme" \
  "issue-list <owner> --project: a bare positional is the board's owner"
check "$(gql_scope ') { number title id }') / $(gql_scope 'fields(first')" "owner=acme / owner=acme" \
  "issue-list <owner> --project: the board lookup and its field list carry owner and no repo"
check "$(contents_reads acme/other) $(contents_reads acme/widgets)" "1 1" \
  "issue-list <owner> --project: each repository's repo-config is read once, the current one's from its default branch too"
run issue-list --project https://github.com/orgs/acme/projects/1 --status Done
check "$OUT" "$board_out" "issue-list --project <url>: the URL names the owner and the board"
check "$(last_search)" 'status:"Done" is:issue is:open' "issue-list --project <url>: the search has no repo: term"
run issue-list ACME --project https://github.com/users/acme/projects/1/ --status Done
check "$OUT" "$board_out" "issue-list --project <url>: a user's board URL, and a positional owner that agrees with it"
run issue-list acme/other --project 1 --status Done
expect "issue-list <owner>/<repo> --project: runs for a repository with no repo-config" 0 "other#3${TAB}Done"
check "$(last_search)" 'repo:acme/other status:"Done" is:issue is:open' "issue-list <owner>/<repo> --project: the search names the repository"
# One trailing / is ignored on every form, a board named or not.
for target in acme/other/ github.com/acme/other/ https://github.com/acme/other/; do
  run issue-list "$target" --project 1 --status Done
  expect "issue-list $target --project: one trailing / is ignored" 0 "other#3${TAB}Done"
  check "$(last_search)" 'repo:acme/other status:"Done" is:issue is:open' "issue-list $target --project: the search names the repository"
done
run issue-list acme/ --project 1 --status Done
check "$OUT" "$board_out" "issue-list <owner>/ --project: one trailing / is ignored on an owner"
for target in acme/other// https://github.com/acme/other//; do
  run issue-list "$target" --project 1 --status Done
  expect "issue-list $target --project: two trailing / are refused" 2 "\`$target\` is not a repository"
done

run issue-list acme --project 1 --view 2 --status Done
view_out=$OUT
view_search=$(last_search)
check "$(refs)" "other#3 jira#1 #2 #12 other#4 stale#1" "issue-list <owner> --project --view: the view's sort orders the board's items"
check "$view_search" '(label:bug OR label:docs) status:"Done" is:issue is:open' "issue-list <owner> --project --view: the view's filter leads"
run issue-list --view https://github.com/orgs/acme/projects/1/views/2 --status Done
check "$OUT" "$view_out" "issue-list --view <url>: lists what <owner> --project <n> --view <v> lists"
check "$(last_search)" "$view_search" "issue-list --view <url>: sends the search <owner> --project <n> --view <v> sends"
run issue-list --project 1 --view https://github.com/orgs/acme/projects/1/views/2 --status Done
check "$OUT" "$view_out" "issue-list --project <n> --view <url>: agreeing project numbers"

# Aborts, each before any board item is read.
run issue-list acme --project 2 --status Done
expect "issue-list --project: a board with no Status field aborts" 1 \
  "project \`2\` of \`acme\` has no single-select field named \`Status\`"
check "$(refs)" "" "issue-list --project: a board with no Status field prints no issue line"
run issue-list acme --project 9 --status Done
expect "issue-list --project: a board that does not exist aborts" 1 "no project \`9\` under \`acme\` on \`github.com\`"
run issue-list other --project 1 --status Done
expect "issue-list <word> --project: a bare word is an owner, never a repository" 1 "no project \`1\` under \`other\`"
run issue-list acme --project 1 --status Ready
expect "issue-list --project: --status resolves against the board's Status options" 1 \
  "value \`Ready\` is not in \`Status\`'s options. Known options: \`Backlog, In progress, Done\`."
check "$(refs)" "" "issue-list --project: an unknown status prints no issue line"
clear_log
run issue-list octo --project https://github.com/orgs/acme/projects/1 --status Done
expect "issue-list: a URL's owner disagreeing with the positional aborts" 2 \
  "\`https://github.com/orgs/acme/projects/1\` names the owner \`acme\`, which disagrees with the owner \`octo\`"
run issue-list octo/lib --view https://github.com/orgs/acme/projects/1/views/2 --status Done
expect "issue-list: a view URL's owner disagreeing with <owner>/<repo> aborts" 2 "names the owner \`acme\`, which disagrees with the owner \`octo\`"
run issue-list ghe.example.com/acme/x --project https://github.com/orgs/acme/projects/1 --status Done
expect "issue-list: a URL's host disagreeing with the positional's aborts" 2 \
  "names the owner \`github.com/acme\`, which disagrees with the owner \`ghe.example.com/acme\`"
run issue-list --project 2 --view https://github.com/orgs/acme/projects/1/views/2 --status Done
expect "issue-list: --view <url> and --project <n> naming different projects aborts" 2 \
  "names project \`1\`, which disagrees with \`--project\` naming project \`2\`"
run issue-list --project https://github.com/orgs/octo/projects/1 --view https://github.com/orgs/acme/projects/1/views/2 --status Done
expect "issue-list: --view <url> and --project <url> naming different projects aborts" 2 \
  "names project \`github.com/acme/1\`, which disagrees with \`--project\` naming project \`github.com/octo/1\`"
for call in "issue-list --project 1 --status Done" "issue-list --project x --status Done" \
  "issue-list --project https://github.com/acme/widgets --status Done" \
  "issue-list --project https://github.com/orgs/acme/projects/1/views/2 --status Done" \
  "issue-list --view https://github.com/orgs/acme/projects/1 --status Done" \
  "issue-list acme_x_y --project 1 --status Done" "issue-list --project --status Done"; do
  run $call
  expect "$call: a usage error" 2 "usage: issue-list"
done
check "$(wc -l <"$CASE_DIR/gh.log" | tr -d ' ')" 0 "issue-list: a URL disagreeing with another argument, and a usage error, make no gh call"

# The local repo-config never gates a run on a named board: missing,
# Jira-tracked or stale, and its issue-link-prefix still spells the
# references, read unvalidated.
new_case none
board_state
run issue-list acme --project 1 --status Done
expect "issue-list --project: runs with no repo-config here" 0 "other#3${TAB}Done"
check "$(refs)" "$BOARD_REFS" "issue-list --project: with no repo-config here, the references take #"
new_case "$(printf '%s\n' "$FRONT_MATTER" | sed -e 's/^issues: GitHub$/issues: Jira/' -e 's/^issue-link-prefix: "#"$/issue-link-prefix: GH-/')"
board_state
run issue-list acme --project 1 --status Done
expect "issue-list --project: runs with a Jira-tracked repo-config here" 0 "other#3${TAB}Done"
check "$(refs)" "GH-2 GH-12 other#3 other#4 jira#1 stale#1" "issue-list --project: the Jira-tracked repo-config's prefix spells the references"
expect "issue-list --project: an issue here takes its slots from its default branch's repo-config, not the local one" 0 \
  "GH-2${TAB}In progress${TAB}High${TAB}S${TAB}1"
new_case "---
schema-version: 5
issue-link-prefix: \"bad prefix\"
---"
board_state
run issue-list acme --project 1 --status Done
expect "issue-list --project: runs with a stale repo-config here, its prefix unvalidated" 0 "bad prefix2${TAB}In progress"

# From outside any checkout a view URL names everything.
new_case none
board_state
mkdir -p "$CASE_DIR/outside"
run_in "$CASE_DIR/outside" issue-list --view https://github.com/orgs/acme/projects/1/views/2 --status Done
expect "issue-list --view <url>: runs outside a checkout" 0 "github.com/acme/other#3${TAB}Done"
run_in "$CASE_DIR/outside" issue-list acme --project 1 --status Done
expect "issue-list <owner> --project: runs outside a checkout, on gh's default host" 0 "acme/other#3${TAB}Done"
clear_log
run_in "$CASE_DIR/outside" issue-list acme --status Done
expect "issue-list <owner>: a bare owner with no --project or URL aborts" 2 \
  "\`acme\` names no repository here, since there is no current repository, and an owner can hold many boards"
check "$(wc -l <"$CASE_DIR/gh.log" | tr -d ' ')" 0 "issue-list <owner>: a bare owner with no board named makes no gh call"
check "$(refs)" "" "issue-list <owner>: a bare owner with no board named prints no issue line"

# ---------------------------------------------------------------------------
# A slot default: the slot would refuse is an invalid repo-config.
# ---------------------------------------------------------------------------

# bad_default <name> <config> <slot> <default> <accepts>: every script refuses
# the config with the one error, before any gh call.
bad_default() {
  local name=$1 config=$2 msg
  msg="sets \`$3\`'s \`default:\` to \`$4\`, which is not $5. Run \`/repo-config\` to fix it."
  new_case "$config"
  run issue-field-options
  expect "invalid default, $name: issue-field-options refuses it" 1 "$msg"
  run issue-create --title x --body-file x
  expect "invalid default, $name: issue-create refuses it" 1 "$msg"
  run issue-view 2
  expect "invalid default, $name: issue-view refuses it" 1 "$msg"
  check "$(wc -l <"$CASE_DIR/gh.log" | tr -d ' ')" 0 "invalid default, $name: no gh call"
}
bad_default "number above max" "$(printf '%s\n' "$CONFIG_NUMBER" | sed 's/default: 3/default: 12/')" \
  priority 12 "an integer in \`[1, 9]\`"
bad_default "number below min" "$(printf '%s\n' "$CONFIG_NUMBER" | sed 's/default: 3/default: 0/')" \
  priority 0 "an integer in \`[1, 9]\`"
bad_default "number not an integer" "$(printf '%s\n' "$CONFIG_NUMBER" | sed 's/default: 3/default: three/')" \
  priority three "an integer in \`[1, 9]\`"
bad_default "single-select" "$(printf '%s\n' "$CONFIG_MAIN" | sed 's/default: Backlog/default: Blocked/')" \
  status Blocked "one of its options: \`Backlog, In progress, Done\`"
bad_default "issue-field" "$(printf '%s\n' "$CONFIG_MAIN" | sed 's/default: Medium/default: Urgent/')" \
  priority Urgent "one of its options: \`High, Medium, Low\`"
bad_default "label" "$(printf '%s\n' "$CONFIG_MAIN" | sed 's/default: M$/default: XL/')" \
  size XL "one of its options: \`S, M, L\`"

bad_default "number a float" "$(printf '%s\n' "$CONFIG_NUMBER" | sed 's/default: 3/default: 3.5/')" \
  priority 3.5 "an integer in \`[1, 9]\`"

new_case "$(printf '%s\n' "$CONFIG_NUMBER" | sed -e 's/default: 3/default: 9/')"
run issue-field-options
expect "valid default: a number default at max is accepted" 0 "priority: number (default: 9)"

# bad_range <name> <config> <min> <max>: every script refuses a number slot
# whose range makes no sense, with the one error naming the slot.
bad_range() {
  local name=$1 config=$2 msg
  msg="sets \`priority\`'s range to \`[$3, $4]\`, which is not an integer range with \`min:\` at most \`max:\`."
  new_case "$config"
  run issue-field-options
  expect "invalid range, $name: issue-field-options refuses it" 1 "$msg"
  run issue-set-priority 2 3
  expect "invalid range, $name: issue-set-priority refuses it" 1 "$msg"
  run issue-view 2
  expect "invalid range, $name: issue-view refuses it" 1 "$msg"
  check "$(wc -l <"$CASE_DIR/gh.log" | tr -d ' ')" 0 "invalid range, $name: no gh call"
}
bad_range "float min" "$(printf '%s\n' "$CONFIG_NUMBER" | sed 's/min: 1$/min: 0.5/')" 0.5 9
bad_range "float max" "$(printf '%s\n' "$CONFIG_NUMBER" | sed 's/max: 9$/max: 9.5/')" 1 9.5
bad_range "min above max" "$(printf '%s\n' "$CONFIG_NUMBER" | sed -e 's/min: 1$/min: 9/' -e 's/max: 9$/max: 1/')" 9 1
bad_range "float bound, no default" \
  "$(printf '%s\n' "$CONFIG_NUMBER" | sed -e '/default: 3/d' -e 's/max: 9$/max: 9.5/')" 1 9.5
bad_range "float bound, other bound absent" \
  "$(printf '%s\n' "$CONFIG_NUMBER" | sed -e '/max: 9$/d' -e 's/min: 1$/min: 1.5/')" 1.5 inf

new_case none
jq '.repos["acme/widgets"].config |= sub("default: M\n"; "default: XL\n")' "$CASE_DIR/state.json" >"$CASE_DIR/state.new" &&
  mv "$CASE_DIR/state.new" "$CASE_DIR/state.json"
run issue-field-options acme/widgets --all
expect "invalid default <repo>: issue-field-options refuses the target's config" 1 \
  "target repo \`acme/widgets\`: This repo's \`.issues/repo-config.md\` sets \`size\`'s \`default:\` to \`XL\`"
run issue-create acme/widgets --title x --body-file x
expect "invalid default <repo>: issue-create refuses the target's config" 1 \
  "target repo \`acme/widgets\`: This repo's \`.issues/repo-config.md\` sets \`size\`'s \`default:\` to \`XL\`"

# ---------------------------------------------------------------------------
# repo-config-write: a draft is written only when it passes the loader checks.
# ---------------------------------------------------------------------------

# refuse_write <name> <draft> <substring>: the writer refuses the draft with
# the substring, and the repo keeps the config it had.
refuse_write() {
  new_case "$CONFIG_MAIN"
  printf '%s\n' "$2" >"$CASE_DIR/draft.md"
  run repo-config-write "$CASE_DIR/draft.md"
  expect "repo-config-write, $1: refused" 1 "refusing to write the draft" "$3"
  check "$(cat "$CASE_DIR/repo/.issues/repo-config.md")" "$CONFIG_MAIN" "repo-config-write, $1: config unchanged"
  check "$(ls -A "$CASE_DIR/repo/.issues")" "repo-config.md" "repo-config-write, $1: no file left behind"
}
refuse_write "float min" "$(printf '%s\n' "$CONFIG_NUMBER" | sed 's/min: 1$/min: 0.5/')" \
  "sets \`priority\`'s range to \`[0.5, 9]\`"
refuse_write "float max" "$(printf '%s\n' "$CONFIG_NUMBER" | sed 's/max: 9$/max: 9.5/')" \
  "sets \`priority\`'s range to \`[1, 9.5]\`"
refuse_write "min above max" "$(printf '%s\n' "$CONFIG_NUMBER" | sed -e 's/min: 1$/min: 9/' -e 's/max: 9$/max: 1/')" \
  "sets \`priority\`'s range to \`[9, 1]\`"
refuse_write "float default" "$(printf '%s\n' "$CONFIG_NUMBER" | sed 's/default: 3/default: 3.5/')" \
  "sets \`priority\`'s \`default:\` to \`3.5\`"
refuse_write "number default out of range" "$(printf '%s\n' "$CONFIG_NUMBER" | sed 's/default: 3/default: 12/')" \
  "sets \`priority\`'s \`default:\` to \`12\`, which is not an integer in \`[1, 9]\`"
refuse_write "default outside the options" "$(printf '%s\n' "$CONFIG_MAIN" | sed 's/default: M$/default: XL/')" \
  "sets \`size\`'s \`default:\` to \`XL\`, which is not one of its options: \`S, M, L\`"
refuse_write "stale schema" "$(printf '%s\n' "$CONFIG_MAIN" | sed 's/^schema-version: 7$/schema-version: 5/')" \
  "is at schema-version \`5\`"
refuse_write "missing front-matter field" "$(printf '%s\n' "$CONFIG_MAIN" | sed '/^issue-branch-naming-prefix:/d')" \
  "missing the canonical field \`issue-branch-naming-prefix\`"
for prefix in 'x##' 'https://h/' 'a b' 'GH/' "$PREFIX_101"; do
  refuse_write "issue-link-prefix $prefix" \
    "$(printf '%s\n' "$CONFIG_MAIN" | sed "s|^issue-link-prefix:.*\$|issue-link-prefix: \"$prefix\"|")" \
    "sets \`issue-link-prefix\` to \`$prefix\`, $BAD_PREFIX_MESSAGE"
done

new_case none
run repo-config-write "$CASE_DIR/nosuch.md"
expect "repo-config-write: a missing draft is refused" 1 "draft \`$CASE_DIR/nosuch.md\` does not exist"
check "$(ls -A "$CASE_DIR/repo")" ".git" "repo-config-write: nothing written for a missing draft"
run repo-config-write
expect "repo-config-write: usage" 2 "usage: repo-config-write <draft-path>"

new_case none
printf '%s\n' "$CONFIG_NUMBER" >"$CASE_DIR/draft.md"
run repo-config-write "$CASE_DIR/draft.md"
expect "repo-config-write: a valid draft is written" 0 "Wrote "
check "$(cmp "$CASE_DIR/draft.md" "$CASE_DIR/repo/.issues/repo-config.md" && echo same)" same \
  "repo-config-write: the file is the draft, byte for byte"
run issue-field-options priority
expect "repo-config-write: the written file reads" 0 "priority: number (default: 3)${ISS_NL}  min: 1${ISS_NL}  max: 9"

new_case "$CONFIG_NUMBER"
printf '%s\n' "$FRONT_MATTER" | sed 's/^issues: GitHub$/issues: Jira/' >"$CASE_DIR/draft.md"
run repo-config-write "$CASE_DIR/draft.md"
expect "repo-config-write: a Jira draft replaces the config" 0 "Wrote "
check "$(grep -c '^issues: Jira$' "$CASE_DIR/repo/.issues/repo-config.md")" 1 "repo-config-write: the Jira file landed"

# A jira: block's slot defaults and number ranges get the github-project:
# block's checks.
CONFIG_JIRA="$(printf '%s\n' "$FRONT_MATTER" | sed 's/^issues: GitHub$/issues: Jira/')
jira:
  project-key: SET
  fields:
    status:
      kind: status
      default: Backlog
      options:
        Backlog: Backlog
        In Progress: In Progress
    priority:
      kind: custom-field
      field-id: customfield_10031
      default: Medium
      options:
        Low: Low
        Medium: Medium
    size:
      kind: label
      namespace: \"size:\"
      default: M
      options: [S, M, L]
    estimate:
      kind: number
      min: 1
      max: 9
      default: 3
  issue-types:
    default: Task
    Task: Task"

new_case "$CONFIG_NUMBER"
printf '%s\n' "$CONFIG_JIRA" >"$CASE_DIR/draft.md"
run repo-config-write "$CASE_DIR/draft.md"
expect "repo-config-write: a Jira draft with valid jira: slots is written" 0 "Wrote "
check "$(cmp "$CASE_DIR/draft.md" "$CASE_DIR/repo/.issues/repo-config.md" && echo same)" same \
  "repo-config-write: the Jira file is the draft, byte for byte"

refuse_write "Jira status default outside the options" \
  "$(printf '%s\n' "$CONFIG_JIRA" | sed 's/default: Backlog$/default: Done/')" \
  "sets \`status\`'s \`default:\` to \`Done\`, which is not one of its options: \`Backlog, In Progress\`"
refuse_write "Jira custom-field default outside the options" \
  "$(printf '%s\n' "$CONFIG_JIRA" | sed 's/default: Medium$/default: High/')" \
  "sets \`priority\`'s \`default:\` to \`High\`, which is not one of its options: \`Low, Medium\`"
refuse_write "Jira label default outside the options" \
  "$(printf '%s\n' "$CONFIG_JIRA" | sed 's/default: M$/default: XL/')" \
  "sets \`size\`'s \`default:\` to \`XL\`, which is not one of its options: \`S, M, L\`"
refuse_write "Jira min above max" \
  "$(printf '%s\n' "$CONFIG_JIRA" | sed -e 's/min: 1$/min: 9/' -e 's/max: 9$/max: 1/')" \
  "sets \`estimate\`'s range to \`[9, 1]\`"

# ---------------------------------------------------------------------------
# Set-slot verbs.
# ---------------------------------------------------------------------------

new_case "$CONFIG_MAIN"
run issue-set-status 3 "in PROGRESS"
expect "issue-set-status: adds to board and sets canonical name" 0 \
  "Set status on issue #3 to In progress." "https://github.com/acme/widgets/issues/3"
check "$(state '.repos["acme/widgets"].issues["3"].projectItems[0].fields.PVTSSF_status.name')" "In progress" \
  "issue-set-status: value landed"
run issue-set-status 3 Nope
expect "issue-set-status: unknown option" 1 "value \`Nope\` is not in \`status\`'s options. Known options: \`Backlog, In progress, Done\`."

run issue-set-priority 3 low
expect "issue-set-priority issue-field: set" 0 "#3 priority set to Low."
run issue-set-priority 3 LOW
expect "issue-set-priority issue-field: no-op" 0 "#3 priority already set to Low."
run issue-set-priority 3 7
expect "issue-set-priority issue-field: number input is a kind mismatch" 1 \
  "was called with a number, but this repo's \`priority\` is configured as \`kind: issue-field\`"
run issue-set-priority 5 High
expect "issue-set-priority issue-field: viewerCanSetFields false" 1 "cannot set native issue field \`Priority\` on issue \`#5\`"

run issue-set-size 4 m
expect "issue-set-size label: converges to one label" 0 "#4 size set to M (via label \`size:M\`)."
check "$(state '.repos["acme/widgets"].issues["4"].labels | sort | join(",")')" "size:M" "issue-set-size label: extras removed"
run issue-set-size 4 M
expect "issue-set-size label: no-op" 0 "#4 size already set to M (via label \`size:M\`)."

new_case "$CONFIG_NUMBER"
run issue-set-priority 2 5
expect "issue-set-priority number: set" 0 "#2 priority set to 5."
check "$(state '.repos["acme/widgets"].issues["2"].projectItems[0].fields.PVTF_prio.number')" "5.0" "issue-set-priority number: landed"
run issue-set-priority 2 10
expect "issue-set-priority number: out of range" 1 "value \`10\` for \`priority\` is out of range. Expected an integer in \`[1, 9]\`."
run issue-set-priority 2 three
expect "issue-set-priority number: non-integer is out of range" 1 "value \`three\` for \`priority\`"
run issue-set-priority 3 2.5
expect "issue-set-priority number: a float is out of range" 1 \
  "value \`2.5\` for \`priority\` is out of range. Expected an integer in \`[1, 9]\`."
run issue-set-size 2 M
expect "issue-set-size: kind skip warns and exits zero" 0 \
  "\`/issue-set-size\` has nothing to do: this repo has no \`size\` slot configured."
run issue-set-status 2 Done
expect "issue-set-status: absent slot warns and exits zero" 0 "has no \`status\` slot configured"

new_case "$CONFIG_NO_BLOCK"
run issue-set-priority 2 High
expect "issue-set-priority: no block aborts" 1 "no \`github-project:\` block in \`repo-config.md\`; run \`/issues:repo-config\` to add it"

new_case "$(printf '%s\n' "$CONFIG_MAIN" | sed 's/PVTSSF_status/PVTSSF_gone/')"
run issue-set-status 2 Done
expect "issue-set-status: stale field ID" 1 "project field \`PVTSSF_gone\` no longer exists on project \`PVT_1\`"

new_case "$CONFIG_MAIN"
run issue-set-type 3 "tech debt"
expect "issue-set-type: set" 0 "#3 type set to Tech Debt."
run issue-set-type 3 "Tech Debt"
expect "issue-set-type: no-op" 0 "#3 type already set to Tech Debt."
run issue-set-type 3 Epic
expect "issue-set-type: unknown type" 1 "issue type \`Epic\` not in repo's \`github-project.issue-types\`. Known types: \`Bug, Feature, Tech Debt\`"

# ---------------------------------------------------------------------------
# Relationships.
# ---------------------------------------------------------------------------

new_case "$CONFIG_MAIN"
run issue-set-parent 5 4
expect "issue-set-parent: link" 0 "Linked issue #5 as a sub-issue of #4." "https://github.com/acme/widgets/issues/4"
check "$(gql_scope addSubIssue)" "owner=acme repo=widgets" \
  "issue-set-parent: the node-ID link names the current repository as owner and repo"
run issue-set-child 4 5
expect "issue-set-child: same edge is a no-op" 0 "Issue #5 is already a sub-issue of #4; no change."
run issue-set-parent 5 3
expect "issue-set-parent: single-parent conflict" 1 \
  "issue \`#5\` already has parent \`#4\`; remove it first with \`/issue-unset-parent #5\` before setting a new parent"
run issue-unset-child 3 5
expect "issue-unset-child: other parent is a no-op" 0 "Issue #5 is not a sub-issue of #3; no change."
run issue-unset-child 4 5
expect "issue-unset-child: remove" 0 "Removed issue #5 as a sub-issue of #4."
run issue-unset-parent 5
expect "issue-unset-parent: none is a no-op" 0 "Issue #5 has no parent; no change."
run issue-unset-parent 2
expect "issue-unset-parent: remove" 0 "Removed issue #2 as a sub-issue of #1." "https://github.com/acme/widgets/issues/2"
check "$(gql_scope removeSubIssue)" "owner=acme repo=widgets" "issue-unset-parent: the node-ID unlink names the parent's repository"

run issue-set-blocked-by 4 acme/other#3
expect "issue-set-blocked-by: cross-repo, a repo under the same owner prints as repo#N" 0 \
  "Marked issue #4 as blocked by other#3."
check "$(gql_scope addBlockedBy)" "owner=acme repo=widgets" \
  "issue-set-blocked-by: the node-ID edge names the blocked issue's repository"
run issue-set-blocks acme/other#3 4
expect "issue-set-blocks: same edge is a no-op" 0 "Issue other#3 already blocks #4; no change."
run issue-unset-blocks acme/other#3 4
expect "issue-unset-blocks: remove" 0 "Removed blocking relationship: issue other#3 no longer blocks #4."
run issue-unset-blocked-by 4 acme/other#3
expect "issue-unset-blocked-by: absent edge is a no-op" 0 "Issue #4 is not blocked by other#3; no change."
run issue-set-blocked-by 4 octo/lib#5
expect "issue-set-blocked-by: a repo under another owner prints as owner/repo#N" 0 \
  "Marked issue #4 as blocked by octo/lib#5."
run issue-set-blocked-by 4 acme/other#99
expect "issue-set-blocked-by: operand not found names its repo" 1 "issue \`#99\` not found in \`acme/other\`"

# A printed reference is accepted back as an operand, in each of its forms.
run issue-set-blocked-by 4 other#3
expect "issue-set-blocked-by: a printed repo#N operand" 0 "Marked issue #4 as blocked by other#3."
run issue-unset-blocks other#3 4
expect "issue-unset-blocks: a printed repo#N operand" 0 "issue other#3 no longer blocks #4."
printf 'New body.\n' >"$CASE_DIR/repo/new.md"
run issue-create ghe.example.com/corp/tools --title "Elsewhere" --body-file new.md
expect "issue-create: an issue on another host" 0 "Created issue ghe.example.com/corp/tools#1 \"Elsewhere\""
run issue-unset-blocked-by 4 ghe.example.com/corp/tools#1
expect "issue-unset-blocked-by: a printed host/owner/repo#N operand" 0 \
  "Issue #4 is not blocked by ghe.example.com/corp/tools#1; no change."
run issue-unset-blocks https://ghe.example.com/corp/tools#1 4
expect "issue-unset-blocks: a URL-form operand reaches its host" 0 "ghe.example.com/corp/tools#1"
run issue-set-blocked-by 4 'other#x'
expect "issue-set-blocked-by: a non-numeric issue part is a usage error" 2 \
  "\`other#x\` is not an issue reference (expected N, #N, repo#N, owner/repo#N, host/owner/repo#N or https://host/owner/repo/issues/N)"
run issue-set-blocked-by 4 'a/b/c/d#3'
expect "issue-set-blocked-by: a malformed repository part is a usage error" 2 "\`a/b/c/d\` is not a repository"
# A non-ASCII letter in an owner or a host is refused under a UTF-8 locale too,
# where a bracket range can match letters outside ASCII.
for repo in 'acmé/widgets' 'Àcme/widgets' 'ghé.example.com/corp/tools' 'ghe.exÀmple.com/corp/tools'; do
  new_case "$CONFIG_MAIN"
  LC_ALL=en_US.UTF-8 run issue-view "$repo#1"
  expect "issue-view: a non-ASCII letter in $repo is refused under a UTF-8 locale" 2 "\`$repo\` is not a repository"
  check "$(wc -l <"$CASE_DIR/gh.log" | tr -d ' ')" 0 "issue-view: a non-ASCII letter in $repo: no gh call"
done

# Every flag is a --long one, so an argument with a single leading - is an
# operand, and the parser accepts or refuses it.
new_case "$CONFIG_MAIN"
printf 'New body.\n' >"$CASE_DIR/repo/new.md"
for verb in issue-close issue-comment issue-update; do
  case "$verb" in
    issue-comment) set -- --body-file new.md ;;
    issue-update) set -- --title x ;;
    *) set -- ;;
  esac
  run "$verb" -7 "$@"
  expect "$verb: a single-dash operand reaches the parser" 2 "\`-7\` is not an issue reference"
  run "$verb" -a/b#7 "$@"
  expect "$verb: a single-dash repository part reaches the parser" 2 "\`-a/b\` is not a repository"
  run "$verb" 2 --bogus "$@"
  expect "$verb: an unknown --flag is a usage error" 2 "usage: $verb"
done
run issue-create -a/b --title x --body-file new.md
expect "issue-create: a single-dash repository reaches the parser" 2 "\`-a/b\` is not a repository"
run issue-create --bogus --title x --body-file new.md
expect "issue-create: an unknown --flag is a usage error" 2 "usage: issue-create"
run issue-field-options -a/b status
expect "issue-field-options: a single-dash repository reaches the parser" 2 "\`-a/b\` is not a repository"
run issue-field-options -a/b --all
expect "issue-field-options --all: a single-dash repository reaches the parser" 2 "\`-a/b\` is not a repository"
run issue-field-options --bogus
expect "issue-field-options: an unknown --flag is a usage error" 2 "usage: issue-field-options"

# ---------------------------------------------------------------------------
# Every verb takes an issue in another repository, in each operand form.
# ---------------------------------------------------------------------------

# set_repo <nwo> <jq-update>: change one fixture repo in the case's state.
set_repo() {
  jq --arg r "$1" ".repos[\$r] |= ($2)" "$CASE_DIR/state.json" >"$CASE_DIR/state.new" &&
    mv "$CASE_DIR/state.new" "$CASE_DIR/state.json"
}

new_case "$CONFIG_MAIN"
printf 'New body.\n' >"$CASE_DIR/repo/new.md"
run issue-view other#3
expect "issue-view repo#N: the issue under the current owner" 0 \
  "other#3 Other repo issue    (OPEN)" "https://github.com/acme/other/issues/3" "Type:       (none)"
expect_absent "issue-view repo#N: a repository with no repo-config prints no slot rows" "Status:"
run issue-view octo/lib#5
expect "issue-view owner/repo#N: the other repository's issue" 0 \
  "octo/lib#5 Library issue    (OPEN)" "https://github.com/octo/lib/issues/5"
run issue-view https://github.com/octo/lib/issues/5/
expect "issue-view https://host/owner/repo/issues/N: the same issue" 0 "octo/lib#5 Library issue    (OPEN)"
run issue-create ghe.example.com/corp/tools --title "On GHE" --body-file new.md
run issue-view ghe.example.com/corp/tools#1
expect "issue-view host/owner/repo#N: the issue on that host" 0 \
  "ghe.example.com/corp/tools#1 On GHE    (OPEN)" "https://ghe.example.com/corp/tools/issues/1"
run issue-view https://ghe.example.com/corp/tools/issues/1
expect "issue-view an issue URL: the issue on that host" 0 "ghe.example.com/corp/tools#1 On GHE    (OPEN)"
run issue-view https://github.com/acme/widgets/pull/2
expect "issue-view: a pull request's URL is refused as a pull request" 1 \
  "\`https://github.com/acme/widgets/pull/2\` is a pull request; the issue verbs take issues only"

run issue-sub-list octo/lib#5
expect "issue-sub-list owner/repo#N" 0 "Sub-issues of octo/lib#5 \"Library issue\":"
run issue-view-tree other#3
expect "issue-view-tree repo#N" 0 "other#3 Other repo issue  https://github.com/acme/other/issues/3"
run issue-update octo/lib#5 --add-assignees octocat
expect "issue-update owner/repo#N: add" 0 "Updated issue octo/lib#5:" "assignees added: octocat"
run issue-update octo/lib#5 --remove-assignees octocat
expect "issue-update owner/repo#N: remove" 0 "assignees removed: octocat"
check "$(state '.repos["octo/lib"].issues["5"].assignees | length')" 0 "issue-update owner/repo#N: the assignee is gone"
run issue-comment octo/lib#5 --body-file new.md
expect "issue-comment owner/repo#N" 0 "Commented on issue octo/lib#5 \"Library issue\"." \
  "https://github.com/octo/lib/issues/5#issuecomment-"
run issue-set-parent 4 octo/lib#5
expect "issue-set-parent: a parent in another repository" 0 "Linked issue #4 as a sub-issue of octo/lib#5."
check "$(state '.repos["acme/widgets"].issues["4"].parent')" I_octo_lib_5 "issue-set-parent: the cross-repo edge landed"
check "$(gql_scope addSubIssue)" "owner=octo repo=lib" \
  "issue-set-parent: a node-ID link to a parent in another repository names that repository, not the checkout's"
run issue-unset-child octo/lib#5 4
expect "issue-unset-child: a parent in another repository" 0 "Removed issue #4 as a sub-issue of octo/lib#5."
check "$(gql_scope removeSubIssue)" "owner=octo repo=lib" \
  "issue-unset-child: the node-ID unlink names the parent's repository"
run issue-create --title "Child" --body-file new.md --parent octo/lib#5
expect "issue-create --parent owner/repo#N" 0 "  parent:     octo/lib#5"
check "$(gql_scope addSubIssue)" "owner=octo repo=lib" "issue-create --parent owner/repo#N: the link names the parent's repository"
check "$(state '.repos["acme/widgets"].issues["210"].parent')" I_octo_lib_5 "issue-create --parent owner/repo#N: landed"
run issue-create other --title "Sibling child" --body-file new.md --parent 3
expect "issue-create <repo> --parent N: N is in the repo the issue is filed in" 0 "  parent:     other#3"
run issue-close octo/lib#5
expect "issue-close owner/repo#N" 0 "Closed issue octo/lib#5 \"Library issue\"."
check "$(state '.repos["octo/lib"].issues["5"].state')" CLOSED "issue-close owner/repo#N: closed"

# A board slot is written with the operand's repository's repo-config.
for call in "issue-set-status octo/lib#5 Done" "issue-set-priority octo/lib#5 low" "issue-set-size octo/lib#5 L" \
  "issue-set-type octo/lib#5 bug"; do
  run $call
  expect "${call%% *} owner/repo#N: a repository with no repo-config is refused by name" 1 \
    "\`octo/lib\` has no \`.issues/repo-config.md\`, and this verb reads its \`github-project:\` block"
done
set_repo octo/lib ".config = $(jq -Rs . <<<"$CONFIG_NO_BLOCK")"
run issue-set-status octo/lib#5 Done
expect "issue-set-status owner/repo#N: no github-project block, named" 1 \
  "target repo \`octo/lib\`: no \`github-project:\` block in \`repo-config.md\`"
set_repo octo/lib ".config = $(jq -Rs . <<<"$(printf '%s\n' "$CONFIG_MAIN" | sed 's/PVT_1/PVT_lib/')") | .validLabels = [\"size:L\"]"
run issue-set-status octo/lib#5 "done"
expect "issue-set-status owner/repo#N: the other repository's board" 0 "Set status on issue octo/lib#5 to Done."
check "$(state '.repos["octo/lib"].issues["5"].projectItems[0] | .project + " " + .fields.PVTSSF_status.name')" \
  "PVT_lib Done" "issue-set-status owner/repo#N: written on the board its repo-config names"
run issue-set-priority octo/lib#5 low
expect "issue-set-priority owner/repo#N" 0 "octo/lib#5 priority set to Low."
run issue-set-size octo/lib#5 L
expect "issue-set-size owner/repo#N" 0 "octo/lib#5 size set to L (via label \`size:L\`)."
run issue-set-type octo/lib#5 bug
expect "issue-set-type owner/repo#N" 0 "octo/lib#5 type set to Bug."
run issue-view octo/lib#5
expect "issue-view owner/repo#N: slot rows from that repository's repo-config" 0 \
  "Status:     Done" "Priority:   Low" "Size:       L"
check "$(grep -c '"repos/octo/lib/contents/.issues/repo-config.md"' "$CASE_DIR/gh.log")" 20 \
  "every verb on octo/lib#5 read that repository's repo-config"

# A pull request is refused by every verb, by name.
for call in "issue-view 50" "issue-view-tree 50" "issue-sub-list 50" "issue-close 50" "issue-comment 50 --body-file new.md" \
  "issue-update 50 --title x" "issue-set-status 50 Done" "issue-set-priority 50 Low" "issue-set-size 50 M" \
  "issue-set-type 50 Bug" "issue-set-parent 50 1" "issue-set-child 1 50" "issue-unset-parent 50" \
  "issue-unset-child 1 50" "issue-set-blocked-by 50 1" "issue-set-blocks 1 50" "issue-unset-blocked-by 50 1" \
  "issue-unset-blocks 1 50"; do
  run $call
  expect "${call%% *}: a pull request's number is refused" 1 "\`#50\` is a pull request; the issue verbs take issues only"
done
run issue-create --title "Under a PR" --body-file new.md --parent 50
expect "issue-create --parent: a pull request is refused" 1 "\`#50\` is a pull request"
check "$(state '.repos["acme/widgets"].issues | has("211")')" false "issue-create --parent: nothing created under a pull request"
check "$(jq -c 'select(.[0] == "issue" and .[1] != "create")' "$CASE_DIR/gh.log" | jq -r '.[2]' | grep -c '^50$')" 0 \
  "no gh issue call reached the pull request"

# An operand in a Jira-tracked repository gets the fixed Jira message.
new_case "$CONFIG_MAIN"
printf 'New body.\n' >"$CASE_DIR/repo/new.md"
for call in "issue-view jira#1" "issue-view-tree jira#1" "issue-sub-list jira#1" "issue-close jira#1" \
  "issue-comment jira#1 --body-file new.md" "issue-update jira#1 --title x" "issue-set-status jira#1 Done" \
  "issue-set-priority jira#1 Low" "issue-set-size jira#1 M" "issue-set-type jira#1 Bug" \
  "issue-set-parent 2 jira#1" "issue-set-child jira#1 2" "issue-unset-parent jira#1" "issue-unset-child 2 jira#1" \
  "issue-set-blocked-by 2 jira#1" "issue-set-blocks jira#1 2" "issue-unset-blocked-by 2 jira#1" \
  "issue-unset-blocks jira#1 2" "issue-create --title x --body-file new.md --parent jira#1"; do
  run $call
  expect "${call%% *}: an operand in a Jira repository exits non-zero" 1 \
    "\`issues: Jira\` is configured, and this script serves only the GitHub backend."
done
check "$(jq -c 'select(.[0] == "issue" or index("graphql") != null)' "$CASE_DIR/gh.log" | wc -l | tr -d ' ')" 0 \
  "an operand in a Jira repository: no issue read or write"

# Only the operand's repository's repo-config governs a verb on it: a checkout
# that is Jira-tracked, or has none, stops a verb on its own issues and not one
# on another repository's.
for checkout in jira none; do
  if [ "$checkout" = jira ]; then
    new_case "$(printf '%s\n' "$FRONT_MATTER" | sed 's/^issues: GitHub$/issues: Jira/')"
    local_refusal="\`issues: Jira\` is configured, and this script serves only the GitHub backend."
  else
    new_case none
    local_refusal="This repo has no \`.issues/repo-config.md\`. Run \`/repo-config\` to create one."
  fi
  set_repo octo/lib ".config = $(jq -Rs . <<<"$(printf '%s\n' "$CONFIG_MAIN" | sed 's/PVT_1/PVT_lib/')") | .validLabels = [\"size:L\"]"
  run issue-set-priority octo/lib#5 low
  expect "issue-set-priority owner/repo#N from a $checkout checkout: the operand's repo-config governs" 0 \
    "octo/lib#5 priority set to Low."
  check "$(gql_scope setIssueFieldValue)" "owner=octo repo=lib" \
    "issue-set-priority owner/repo#N from a $checkout checkout: the issue field write names the issue's repository"
  run issue-set-status octo/lib#5 Done
  expect "issue-set-status owner/repo#N from a $checkout checkout" 0 "Set status on issue octo/lib#5 to Done."
  check "$(gql_scope addProjectV2ItemById) / $(gql_scope updateProjectV2ItemFieldValue)" \
    "owner=octo repo=lib / owner=octo repo=lib" \
    "issue-set-status owner/repo#N from a $checkout checkout: the board add and field write name the issue's repository"
  run issue-view octo/lib#5
  expect "issue-view owner/repo#N from a $checkout checkout" 0 "Priority:   Low" "Status:     Done"
  run issue-set-blocked-by octo/lib#5 acme/other#3
  expect "issue-set-blocked-by across two other repositories from a $checkout checkout" 0 \
    "Marked issue octo/lib#5 as blocked by other#3."
  check "$(gql_scope addBlockedBy)" "owner=octo repo=lib" \
    "issue-set-blocked-by across two other repositories from a $checkout checkout: the edge names the blocked issue's repository"
  for call in "issue-set-priority 2 low" "issue-view acme/widgets#2" "issue-set-blocked-by octo/lib#5 2"; do
    run $call
    expect "${call%% *}: an operand in a $checkout checkout's own repository is still refused" 1 "$local_refusal"
  done
done

# A slot the operand's repository leaves unconfigured is reported against that
# repository.
new_case "$CONFIG_MAIN"
set_repo octo/lib ".config = $(jq -Rs . <<<"$CONFIG_NUMBER")"
run issue-set-size octo/lib#5 M
expect "issue-set-size owner/repo#N: an unconfigured slot names the repository" 0 \
  "\`/issue-set-size\` has nothing to do: \`octo/lib\` has no \`size\` slot configured. (Run \`/repo-config\` in \`octo/lib\` to add one.)"
run issue-set-status octo/lib#5 Done
expect "issue-set-status owner/repo#N: an unconfigured slot names the repository" 0 \
  "\`/issue-set-status\` has nothing to do: \`octo/lib\` has no \`status\` slot configured. (Run \`/repo-config\` in \`octo/lib\` to add one.)"

# ---------------------------------------------------------------------------
# Comment, close, update.
# ---------------------------------------------------------------------------

new_case "$CONFIG_MAIN"
printf '  \n\t\n' >"$CASE_DIR/repo/blank.md"
run issue-comment 2 --body-file blank.md
expect "issue-comment: whitespace-only body refused" 1 "is empty or whitespace-only"
check "$(grep -c '"comment"' "$CASE_DIR/gh.log")" 0 "issue-comment: nothing posted for a blank body"
printf 'Looks good.\n' >"$CASE_DIR/repo/body.md"
run issue-comment 2 --body-file body.md
expect "issue-comment: posted" 0 "Commented on issue #2 \"Widget issue 2\"." "#issuecomment-"

# --marker: posting the first marker comment, editing the most recent one
# whoever wrote it, and reading it back. Comment 500 is an older marker
# comment, 501 a newer one hubot wrote, 502 a comment on another issue
# carrying the marker, and 503 one whose marker line sits below its first.
new_case "$CONFIG_MAIN"
MARK='## Orchestrate readiness'
run issue-comment 3 --read --marker "$MARK"
check "$RC:$OUT" "0:" "issue-comment --read: no marker comment prints nothing"
printf '%s\nfirst\n' "$MARK" >"$CASE_DIR/repo/mark1.md"
run issue-comment 3 --body-file mark1.md --marker "$MARK"
expect "issue-comment --marker: no marker comment posts one" 0 "Commented on issue #3 \"Widget issue 3\"." "#issuecomment-"
check "$(state '[.comments[] | select(.number == 3)] | length')" 1 "issue-comment --marker: one comment posted"
run issue-comment 3 --read --marker "$MARK"
check "$RC:$OUT" "0:$MARK${ISS_NL}first" "issue-comment --read: prints the posted marker comment"
jq --arg m "$MARK" '.comments = {
  "500": {"repo": "acme/widgets", "number": 4, "body": ($m + "\nolder\n"), "user": "octocat"},
  "501": {"repo": "acme/widgets", "number": 4, "body": ($m + "\r\nnewer\r\n"), "user": "hubot"},
  "502": {"repo": "acme/widgets", "number": 5, "body": ($m + "\nelsewhere\n"), "user": "hubot"},
  "503": {"repo": "acme/widgets", "number": 4, "body": ("preamble\n" + $m + "\n"), "user": "hubot"}}' \
  "$CASE_DIR/state.json" >"$CASE_DIR/state.next" && mv "$CASE_DIR/state.next" "$CASE_DIR/state.json"
run issue-comment 4 --read --marker "$MARK"
check "$RC:$OUT" "0:$MARK${ISS_NL}newer" "issue-comment --read: the most recent marker comment, a CRLF first line matched"
printf '%s\nsecond\n' "$MARK" >"$CASE_DIR/repo/mark2.md"
run issue-comment 4 --body-file mark2.md --marker "$MARK"
expect "issue-comment --marker: edits the newest marker comment" 0 \
  "Updated the comment on issue #4 \"Widget issue 4\"." "https://github.com/acme/widgets/issues/4#issuecomment-501"
check "$(state '.comments["501"].body')" "$MARK${ISS_NL}second" "issue-comment --marker: hubot's comment edited"
check "$(state '.comments["501"].user')" hubot "issue-comment --marker: the comment keeps its author"
check "$(state '.comments["500"].body')" "$MARK${ISS_NL}older" "issue-comment --marker: the older marker comment untouched"
check "$(state '.comments["502"].body')" "$MARK${ISS_NL}elsewhere" "issue-comment --marker: another issue's comment untouched"
check "$(state '[.comments[] | select(.number == 4)] | length')" 3 "issue-comment --marker: an edit posts no comment"
printf 'other heading\n%s\n' "$MARK" >"$CASE_DIR/repo/nomark.md"
run issue-comment 4 --body-file nomark.md --marker "$MARK"
expect "issue-comment --marker: a body not opening with the marker refused" 1 "does not open with the marker line"
check "$(state '.comments["501"].body')" "$MARK${ISS_NL}second" "issue-comment --marker: nothing edited for a refused body"
run issue-comment 4 --read
expect "issue-comment --read without --marker: usage" 2 "usage: issue-comment"
run issue-comment 4 --read --marker "$MARK" --body-file mark2.md
expect "issue-comment --read with --body-file: usage" 2 "usage: issue-comment"
run issue-comment 4 --read --marker "$MARK" --body-file ""
expect "issue-comment --read with an empty --body-file: usage" 2 "usage: issue-comment"
run issue-comment 4 --body-file mark2.md --marker ""
expect "issue-comment --marker with an empty header: usage" 2 "usage: issue-comment"
run issue-comment 50 --read --marker "$MARK"
expect "issue-comment --read on a pull request refused" 1 "pull request"

run issue-close 2 --comment "Done here; fixes #7 and Resolves #8."
expect "issue-close: comment then close, closing-keyword note" 0 \
  "Closed issue #2 \"Widget issue 2\"." "comment: posted" "state:   CLOSED" \
  "note: your comment contained closing keyword(s) referencing #7, #8"
check "$(state '.repos["acme/widgets"].issues["2"].state')" CLOSED "issue-close: closed"

new_case "$CONFIG_MAIN"
run issue-update 3 --prepend "first" --append "last one"
expect "issue-update: prepend and append" 0 "body:            appended 1 line(s), prepended 1 line(s)"
check "$(state '.repos["acme/widgets"].issues["3"].body')" "first${ISS_NL}Body of 3.${ISS_NL}last one" "issue-update: body composed"
run issue-update 3 --body-file x --append y
expect "issue-update: --body-file with --append refused" 2 "cannot be combined"
run issue-update 3 --add-labels "docs,nosuch" --add-assignees "hubot,ghost"
expect "issue-update: mismatches reported and exit non-zero" 1 \
  "labels added:    docs" "labels requested but not added: nosuch (not a valid label on this repo)" \
  "assignees added: hubot" "assignees requested but not added: ghost"
run issue-update 3 --add-assignees @default-assignee
expect "issue-update: @default-assignee falls back to the gh user" 0 "assignees added: octocat"
mkdir -p "$CASE_DIR/repo/.issues"
printf -- '---\nschema-version: 1\ndefault-assignee: hubot\n---\n' >"$CASE_DIR/repo/.issues/user-config.md"
run issue-update 4 --add-assignees @default-assignee
expect "issue-update: @default-assignee from the repo-level user-config" 0 "assignees added: hubot"
printf -- '---\ndefault-assignee: hubot\n---\n' >"$CASE_DIR/repo/.issues/user-config.md"
run issue-update 4 --add-assignees @default-assignee
expect "issue-update: unversioned user-config aborts" 1 "predates user-config schema versioning"

# A body holding literal \u00XX escapes, which every gh read returns in caret
# notation: each body read below sees the text as stored.
ESCAPES='got "a\u0001b" for \u001f and \u007f'
new_case "$CONFIG_MAIN"
printf '%s\n' "$ESCAPES" >"$CASE_DIR/repo/escapes.md"
run issue-update 3 --body-file escapes.md
expect "issue-update --body-file: a body holding \\u00XX escapes lands" 0 "body:            replaced (1 lines)"
check "$(state '.repos["acme/widgets"].issues["3"].body')" "$ESCAPES" \
  "issue-update --body-file: the escapes are stored as written"
check "$(jq -r 'select(.[0] == "--curl") | .[-1]' "$CASE_DIR/gh.log" | sort -u)" \
  "https://api.github.com/repos/acme/widgets/issues/3" "issue-update --body-file: the re-read goes through curl"
run issue-view 3
expect "issue-view: a body holding \\u00XX escapes prints as stored" 0 "Body:${ISS_NL}$ESCAPES"
expect_absent "issue-view: the printed body carries no caret notation" '\^A'
run issue-update 3 --prepend "first" --append "last"
expect "issue-update --append/--prepend on a body holding \\u00XX escapes" 0 \
  "body:            appended 1 line(s), prepended 1 line(s)"
check "$(state '.repos["acme/widgets"].issues["3"].body')" "first${ISS_NL}$ESCAPES${ISS_NL}last" \
  "issue-update --append/--prepend: the existing escapes survive as stored"
FAKE_GH_DROP_WRITES=1 run issue-update 4 --body-file escapes.md
expect "issue-update --body-file: a body holding \\u00XX escapes that did not land exits non-zero" 1 \
  "body requested but not set: the re-read body differs from the one sent"

# ---------------------------------------------------------------------------
# Create.
# ---------------------------------------------------------------------------

new_case "$CONFIG_MAIN"
printf 'New body.\n' >"$CASE_DIR/repo/new.md"
run issue-create --title "Make it" --body-file new.md --type bug --priority low --status Done --labels docs --parent 1
expect "issue-create: fully configured" 0 \
  "Created issue #210 \"Make it\"" "  type:       Bug" "  priority:   Low" "  size:       M" \
  "  status:     Done" "  assignee:   octocat" "  parent:     #1" "https://github.com/acme/widgets/issues/210"
check "$(state '.repos["acme/widgets"].issues["210"] | [.issueType, .issueFields.IFSS_priority.name, (.labels|sort|join(",")), .projectItems[0].fields.PVTSSF_status.name, .parent] | join(" ")')" \
  "IT_bug Low docs,size:M Done I_acme_widgets_1" "issue-create: every write landed"
run issue-create --title "Bad" --body-file new.md --priority Extreme
expect "issue-create: invalid value refused before creating" 1 "value \`Extreme\` is not in \`priority\`'s options"
check "$(state '.repos["acme/widgets"].issues | has("211")')" false "issue-create: nothing created on a bad value"
run issue-create --title "Both" --body-file new.md --assignee hubot --no-assignee
expect "issue-create: --assignee with --no-assignee is a usage error" 2 \
  "\`--assignee\` cannot be combined with \`--no-assignee\`."
check "$(state '.repos["acme/widgets"].issues | has("211")')" false "issue-create: nothing created on --assignee with --no-assignee"
# An unversioned user-config makes the default-assignee lookup abort, so a run
# that succeeds with it in place never looked the default up.
mkdir -p "$CASE_DIR/repo/.issues"
printf -- '---\ndefault-assignee: hubot\n---\n' >"$CASE_DIR/repo/.issues/user-config.md"
run issue-create --title "Defaulted" --body-file new.md
expect "issue-create: the default-assignee lookup aborts on an unversioned user-config" 1 \
  "predates user-config schema versioning"
run issue-create --title "Unassigned" --body-file new.md --no-assignee
expect "issue-create --no-assignee: filed with no assignee" 0 \
  "Created issue #211 \"Unassigned\"" "  assignee:   none (--no-assignee)"
check "$(state '.repos["acme/widgets"].issues["211"].assignees | length')" 0 "issue-create --no-assignee: no assignee landed"
check "$(jq -c 'select(.[0] == "issue" and .[1] == "create" and index("Unassigned") != null and index("--assignee") != null)' "$CASE_DIR/gh.log" | wc -l | tr -d ' ')" 0 \
  "issue-create --no-assignee: no assignee sent"

# set_state <jq-update>: change the case's fake GitHub.
set_state() {
  jq "$1" "$CASE_DIR/state.json" >"$CASE_DIR/state.new" && mv "$CASE_DIR/state.new" "$CASE_DIR/state.json"
}

# A board's auto-add workflow adds the issue between the read and the add.
new_case "$CONFIG_MAIN"
printf 'New body.\n' >"$CASE_DIR/repo/new.md"
set_state '.autoAdd = {hiddenReads: 0}'
run issue-create --title "Raced" --body-file new.md --status Done
expect "issue-create: an issue the board added first is tolerated" 0 "Created issue #210 \"Raced\"" "  status:     Done"
check "$(state '.repos["acme/widgets"].issues["210"].projectItems | map(.fields.PVTSSF_status.name) | join(",")')" \
  Done "issue-create: the status landed on the board's own item"
check "$(tr '\n' ' ' <"$CASE_DIR/sleep.log")" "5 " "issue-create: one 5-second wait before the lookup that found the item"

new_case "$CONFIG_MAIN"
set_state '.autoAdd = {hiddenReads: 2}'
run issue-set-status 3 Done
expect "issue-set-status: an issue the board added first is tolerated" 0
check "$(state '.repos["acme/widgets"].issues["3"].projectItems | map(.fields.PVTSSF_status.name) | join(",")')" \
  Done "issue-set-status: the status landed on the board's own item"
check "$(tr '\n' ' ' <"$CASE_DIR/sleep.log")" "5 5 5 " "issue-set-status: a 5-second wait before each lookup"

new_case "$CONFIG_MAIN"
set_state '.autoAdd = {hiddenReads: 5}'
run issue-set-status 3 Done
expect "issue-set-status: an item that never shows aborts" 1 \
  "GitHub GraphQL call failed: gh: Content already exists in this project; issue \`#3\` is reported as already on the board, but its project item never became visible after 5 lookups"
check "$(tr '\n' ' ' <"$CASE_DIR/sleep.log")" "5 5 5 5 5 " "issue-set-status: at most 5 lookups, each after a 5-second wait"

new_case "$CONFIG_MAIN"
printf 'New body.\n' >"$CASE_DIR/repo/new.md"
set_state '.addError = "Something else went wrong"'
run issue-create --title "Refused" --body-file new.md
expect "issue-create: any other add failure aborts" 1 "GitHub GraphQL call failed: gh: Something else went wrong" \
  "the run stopped before finishing"
check "$(wc -l <"$CASE_DIR/sleep.log" | tr -d ' ')" 0 "issue-create: any other add failure is not retried"

# A body read whose response is not a JSON object fails the read rather than
# reading as an empty body.
for response in '' '[]' 'not json'; do
  new_case "$CONFIG_MAIN"
  set_state ".curlResponse = \"$response\""
  run issue-view 3
  expect "issue-view: a body read answering '$response' aborts" 1 \
    "could not read the body of issue \`#3\`: \`https://api.github.com/repos/acme/widgets/issues/3\` returned no JSON object"
  expect_absent "issue-view: a body read answering '$response' prints no issue" "Body:"
  run issue-update 3 --append "more"
  expect "issue-update --append: a body read answering '$response' aborts" 1 "returned no JSON object"
  check "$(state '.repos["acme/widgets"].issues["3"].body')" "Body of 3." \
    "issue-update --append: a body read answering '$response' writes nothing"
done

new_case "$CONFIG_NUMBER"
printf 'New body.\n' >"$CASE_DIR/repo/new.md"
run issue-create --title "Plain" --body-file new.md
expect "issue-create: skip and absent slots" 0 \
  "  type:       Bug" "  priority:   3" "  size:       skipped: slot kind: skip" "  status:     skipped: slot absent from fields:" \
  "warning: slot 'size' is kind: skip in repo-config.md; skipping --size." \
  "warning: slot 'status' is missing from fields: in repo-config.md; skipping --status."

new_case "$CONFIG_NO_BLOCK"
printf 'New body.\n' >"$CASE_DIR/repo/new.md"
run issue-create acme/widgets --title "Plain" --body-file new.md
expect "issue-create <repo>: target config used" 0 "  type:       Feature" "  priority:   Medium" "  status:     Backlog"
run issue-create acme/other --title "Elsewhere" --body-file new.md --labels bug
expect "issue-create <repo>: target without repo-config" 0 \
  "Created issue other#4 \"Elsewhere\"" "  type:       skipped: target repo has no repo-config" \
  "note: project fields skipped: \`acme/other\` has no \`.issues/repo-config.md\`." "https://github.com/acme/other/issues/4"
check "$(state '.repos["acme/other"].issues["4"].labels | join(",")')" bug "issue-create <repo>: labels applied"
run issue-create acme/stale --title "Stale" --body-file new.md
expect "issue-create <repo>: stale target schema aborts" 1 \
  "target repo \`acme/stale\`: This repo's \`.issues/repo-config.md\` is at schema-version \`5\`"
check "$(state '.repos["acme/stale"].issues | length')" 0 "issue-create <repo>: nothing created in a stale target"

run issue-create acme/jira --title "Tracked elsewhere" --body-file new.md
expect "issue-create <repo>: Jira target exits non-zero" 1 \
  "\`issues: Jira\` is configured, and this script serves only the GitHub backend."
check "$(state '.repos["acme/jira"].issues | length')" 0 "issue-create <repo>: nothing created in a Jira target"

new_case "$(printf '%s\n' "$FRONT_MATTER" | sed 's/^issues: GitHub$/issues: Jira/')"
printf 'New body.\n' >"$CASE_DIR/repo/new.md"
run issue-create acme/widgets --title "Elsewhere" --body-file new.md
expect "issue-create <repo>: the invoking repo's tracker is not read" 0 \
  "Created issue #210 \"Elsewhere\"" "  type:       Feature" "  status:     Backlog"

# The repository grammar: each form names its repository, and a printed
# reference takes the shortest form that names the issue back.
new_case "$CONFIG_NO_BLOCK"
printf 'New body.\n' >"$CASE_DIR/repo/new.md"
run issue-create other --title "Sibling" --body-file new.md
expect "issue-create repo: a repo under the current owner, on its host" 0 \
  "Created issue other#4 \"Sibling\"" "https://github.com/acme/other/issues/4"
run issue-create octo/lib --title "Elsewhere" --body-file new.md
expect "issue-create owner/repo: on the current host" 0 \
  "Created issue octo/lib#6 \"Elsewhere\"" "https://github.com/octo/lib/issues/6"
run issue-create ghe.example.com/corp/tools --title "Enterprise" --body-file new.md --labels bug
expect "issue-create host/owner/repo: on that host" 0 \
  "Created issue ghe.example.com/corp/tools#1 \"Enterprise\"" "https://ghe.example.com/corp/tools/issues/1"
check "$(state '.repos["corp/tools"].issues["1"].labels | join(",")')" bug "issue-create host/owner/repo: labels applied"
run issue-create https://ghe.example.com/corp/tools/ --title "By URL" --body-file new.md
expect "issue-create https://host/owner/repo/: the same repository" 0 \
  "Created issue ghe.example.com/corp/tools#2 \"By URL\""
check "$(jq -c 'select(.[0] == "issue" and .[1] == "create") | .[3]' "$CASE_DIR/gh.log" | tr '\n' ' ')" \
  '"github.com/acme/other" "github.com/octo/lib" "ghe.example.com/corp/tools" "ghe.example.com/corp/tools" ' \
  "issue-create: every gh issue create carries the target's host in --repo"
check "$(jq -c 'select(.[0] == "api") | .[2]' "$CASE_DIR/gh.log" | sort -u | tr '\n' ' ')" \
  '"ghe.example.com" "github.com" ' "issue-create: every gh api call carries --hostname"
run issue-create --repo acme/other --title x --body-file new.md
expect "issue-create --repo: a usage error naming the positional form" 2 \
  "\`--repo\` is not an issue-create flag; name the repository as the first argument: issue-create <repo>"
run issue-create acme/other acme/widgets --title x --body-file new.md
expect "issue-create: two repositories is a usage error" 2 "usage: issue-create [<repo>]"
run issue-create acme/x/y/z --title x --body-file new.md
expect "issue-create: a malformed repository is a usage error" 2 "\`acme/x/y/z\` is not a repository"

# Outside a git checkout there is no current repository.
new_case none
mkdir -p "$CASE_DIR/outside"
printf 'New body.\n' >"$CASE_DIR/outside/new.md"
run_in "$CASE_DIR/outside" issue-create other --title x --body-file "$CASE_DIR/outside/new.md"
expect "issue-create repo outside a checkout: a usage error" 2 "there is no current repository"
check "$(wc -l <"$CASE_DIR/gh.log" | tr -d ' ')" 0 "issue-create repo outside a checkout: no gh call"
run_in "$CASE_DIR/outside" issue-create acme/other --title "Default host" --body-file "$CASE_DIR/outside/new.md"
expect "issue-create owner/repo outside a checkout: filed on gh's default host" 0 \
  "Created issue acme/other#4 \"Default host\""
check "$(jq -c 'select(.[0] == "issue") | .[3]' "$CASE_DIR/gh.log")" '"acme/other"' \
  "issue-create owner/repo outside a checkout: --repo carries owner/repo"
check "$(jq -c 'select(.[0] == "api" and index("--hostname") != null)' "$CASE_DIR/gh.log" | wc -l | tr -d ' ')" 0 \
  "issue-create owner/repo outside a checkout: no gh api call carries --hostname"
check "$(jq -c 'select(.[0] == "repo")' "$CASE_DIR/gh.log" | wc -l | tr -d ' ')" 0 \
  "issue-create outside a checkout: no gh repo view"

# A checkout whose origin is on a GitHub Enterprise host: every gh api call
# carries that host as --hostname and every gh issue call carries it in
# --repo. The fake resolves nothing on github.com here, so a call that drops
# the host fails the verb as well as the log check.
new_case "$CONFIG_MAIN"
jq '.repos |= with_entries(.value.host = "ghe.example.com")' "$CASE_DIR/state.json" >"$CASE_DIR/state.new" &&
  mv "$CASE_DIR/state.new" "$CASE_DIR/state.json"
printf 'New body.\n' >"$CASE_DIR/repo/new.md"
run issue-view 2
expect "GHE: issue-view" 0 "#2 Widget issue 2    (OPEN)" "https://ghe.example.com/acme/widgets/issues/2" \
  "Blocked by:${ISS_NL}  - other#3 Other repo issue"
run issue-view acme/other#3
expect "GHE: issue-view owner/repo#N reads on the checkout's host" 0 "https://ghe.example.com/acme/other/issues/3"
run issue-view-tree 1
expect "GHE: issue-view-tree" 0 "  #2 Widget issue 2  https://ghe.example.com/acme/widgets/issues/2"
run issue-sub-list 1
expect "GHE: issue-sub-list" 0 "  - #2 Widget issue 2"
run issue-set-status 3 Done
expect "GHE: issue-set-status" 0 "Set status on issue #3 to Done."
run issue-set-priority 3 low
expect "GHE: issue-set-priority" 0 "#3 priority set to Low."
run issue-set-size 4 M
expect "GHE: issue-set-size, through gh issue edit" 0 "#4 size set to M (via label \`size:M\`)."
run issue-set-type 3 Bug
expect "GHE: issue-set-type" 0 "#3 type set to Bug."
run issue-set-parent 5 4
expect "GHE: issue-set-parent" 0 "Linked issue #5 as a sub-issue of #4."
run issue-unset-child 4 5
expect "GHE: issue-unset-child" 0 "Removed issue #5 as a sub-issue of #4."
run issue-unset-parent 2
expect "GHE: issue-unset-parent" 0 "Removed issue #2 as a sub-issue of #1."
run issue-set-blocked-by 4 acme/other#3
expect "GHE: issue-set-blocked-by, an operand in another repo on the same host" 0 "Marked issue #4 as blocked by other#3."
run issue-unset-blocks acme/other#3 4
expect "GHE: issue-unset-blocks" 0 "issue other#3 no longer blocks #4."
run issue-comment 3 --body-file new.md
expect "GHE: issue-comment" 0 "Commented on issue #3 \"Widget issue 3\"." "https://ghe.example.com/acme/widgets/issues/3#issuecomment-"
run issue-update 3 --title Renamed --add-labels docs --add-assignees @default-assignee
expect "GHE: issue-update" 0 "labels added:    docs" "assignees added: octocat"
run issue-close 3 --comment "Done."
expect "GHE: issue-close" 0 "Closed issue #3 \"Renamed\"." "comment: posted"
run issue-create --title "Here" --body-file new.md --parent 1 --labels docs
expect "GHE: issue-create in the current repository" 0 "Created issue #210 \"Here\"" "  parent:     #1" \
  "https://ghe.example.com/acme/widgets/issues/210"
run issue-create other --title "There" --body-file new.md
expect "GHE: issue-create repo, on the current host" 0 "Created issue other#4 \"There\""
run issue-field-options other --all
expect "GHE: issue-field-options repo, on the current host" 0 "No fields configured."
check "$(jq -c 'select(.[0] == "api" and .[1] != "--hostname")' "$CASE_DIR/gh.log" | wc -l | tr -d ' ')" 0 \
  "GHE: every gh api call names a host"
check "$(jq -r 'select(.[0] == "api") | .[2]' "$CASE_DIR/gh.log" | sort -u)" ghe.example.com \
  "GHE: that host is the checkout's"
check "$(jq -r 'select(.[0] == "issue") | .[index("--repo") + 1] | split("/")[0]' "$CASE_DIR/gh.log" | sort -u)" \
  ghe.example.com "GHE: every gh issue call carries the host in --repo"
check "$(jq -r 'select(.[0] == "--curl") | .[-1]' "$CASE_DIR/gh.log" | sort -u)" \
  "https://ghe.example.com/api/v3/repos/acme/other/issues/3${ISS_NL}https://ghe.example.com/api/v3/repos/acme/widgets/issues/2" \
  "GHE: every body read goes to the checkout's host's REST API"
check "$(jq -r 'select(.[0] == "auth") | .[3]' "$CASE_DIR/gh.log" | sort -u)" ghe.example.com \
  "GHE: the body read's token is the checkout's host's"
check "$(jq -c 'select(.[0] == "issue")' "$CASE_DIR/gh.log" | wc -l | tr -d ' ')" 8 \
  "GHE: the gh issue calls the run made (three edits, two comments, a close, two creates)"

new_case "$CONFIG_MAIN"
printf 'New body.\n' >"$CASE_DIR/repo/new.md"
run issue-create --title "Labelled" --body-file new.md --labels docs,nosuch
expect "issue-create: a dropped label exits non-zero" 1 \
  "  labels:     docs, size:M (requested docs,nosuch; nosuch did not land)" \
  "label(s) nosuch did not land on issue \`#210\`"
expect_absent "issue-create: a dropped label is not a partial run" "the run stopped before finishing"

# ---------------------------------------------------------------------------
# Close reasons.
# ---------------------------------------------------------------------------

# close_args <number>: the arguments after <number> of the case's
# `gh issue close` calls that name <number>, in any repository, one JSON array
# per line.
close_args() {
  jq -c --arg n "$1" 'select(.[0] == "issue" and .[1] == "close" and .[2] == $n) | .[3:]' "$CASE_DIR/gh.log"
}
# gh_calls <verb> <number>: how many `gh issue <verb>` calls named <number>.
gh_calls() {
  jq -c --arg v "$1" --arg n "$2" 'select(.[0] == "issue" and .[1] == $v and .[2] == $n)' "$CASE_DIR/gh.log" |
    wc -l | tr -d ' '
}
# reason_of <number>: acme/widgets issue <number>'s state, stateReason and
# duplicateOf node id, space-separated, with `-` for no duplicateOf.
reason_of() {
  state ".repos[\"acme/widgets\"].issues[\"$1\"] | [.state, .stateReason, (.duplicateOf // \"-\")] | join(\" \")"
}

new_case "$CONFIG_MAIN"
run issue-close 3 --reason completed
expect "issue-close --reason completed" 0 "Closed issue #3 \"Widget issue 3\"." "state:   CLOSED" "reason:  COMPLETED"
check "$(reason_of 3)" "CLOSED COMPLETED -" "issue-close --reason completed: landed"
check "$(close_args 3)" '["--repo","github.com/acme/widgets","--reason","completed"]' "issue-close --reason completed: passed to gh"
run issue-close 4 --reason NOT-Planned
expect "issue-close --reason not-planned, matched case-insensitively" 0 "reason:  NOT_PLANNED"
check "$(reason_of 4)" "CLOSED NOT_PLANNED -" "issue-close --reason not-planned: landed"
check "$(close_args 4)" '["--repo","github.com/acme/widgets","--reason","not planned"]' "issue-close --reason not-planned: passed to gh"
run issue-close 5 --reason duplicate-of 6
expect "issue-close --reason duplicate-of N" 0 "reason:  DUPLICATE of #6"
check "$(reason_of 5)" "CLOSED DUPLICATE I_acme_widgets_6" "issue-close --reason duplicate-of N: landed"
check "$(close_args 5)" \
  '["--repo","github.com/acme/widgets","--reason","duplicate","--duplicate-of","https://github.com/acme/widgets/issues/6"]' \
  "issue-close --reason duplicate-of N: gh gets the duplicate's URL"
run issue-close 7 --reason duplicate-of octo/lib#5
expect "issue-close --reason duplicate-of owner/repo#N" 0 "reason:  DUPLICATE of octo/lib#5"
check "$(reason_of 7)" "CLOSED DUPLICATE I_octo_lib_5" "issue-close --reason duplicate-of owner/repo#N: landed"
run issue-close 8 --reason Duplicate-Of https://github.com/acme/other/issues/3
expect "issue-close --reason duplicate-of URL" 0 "reason:  DUPLICATE of other#3"
check "$(reason_of 8)" "CLOSED DUPLICATE I_acme_other_3" "issue-close --reason duplicate-of URL: landed"
run issue-close 9
expect "issue-close with no --reason" 0 "Closed issue #9 \"Widget issue 9\"." "state:   CLOSED"
expect_absent "issue-close with no --reason prints no reason line" "reason:"
check "$(close_args 9)" '["--repo","github.com/acme/widgets"]' "issue-close with no --reason passes gh no reason"

# Each refusal, a usage error or a duplicate-of target that does not resolve to
# an issue, is raised before the comment: nothing posted, nothing closed.
new_case "$CONFIG_MAIN"
run issue-close 3 --comment "Summary." --reason duplicate
expect "issue-close --reason duplicate: a usage error" 2 \
  "\`--reason\` takes \`completed\`, \`not-planned\` or \`duplicate-of <issue>\`, not \`duplicate\`"
run issue-close 3 --comment "Summary." --reason wontfix
expect "issue-close --reason wontfix: a usage error" 2 "not \`wontfix\`"
run issue-close 3 --comment "Summary." --reason duplicate-of
expect "issue-close --reason duplicate-of with nothing after it: a usage error" 2 \
  "\`--reason duplicate-of\` needs the issue this one duplicates"
run issue-close 3 --reason duplicate-of --comment "Summary."
expect "issue-close --reason duplicate-of followed by a flag: a usage error" 2 \
  "\`--reason duplicate-of\` needs the issue this one duplicates"
run issue-close 3 --comment "Summary." --reason duplicate-of 999
expect "issue-close --reason duplicate-of: a reference that does not resolve" 1 "issue \`#999\` not found in \`acme/widgets\`"
run issue-close 3 --comment "Summary." --reason duplicate-of 50
expect "issue-close --reason duplicate-of: a pull request is refused" 1 "\`#50\` is a pull request"
run issue-close 3 --comment "Summary." --reason duplicate-of 3
expect "issue-close --reason duplicate-of: the issue itself" 2 "names \`#3\` itself"
run issue-close 3 --comment "Summary." --reason duplicate-of https://github.com/acme/widgets/issues/3
expect "issue-close --reason duplicate-of: the issue itself, by URL" 2 "names \`#3\` itself"
check "$(gh_calls comment 3) $(gh_calls close 3) $(reason_of 3)" "0 0 OPEN  -" \
  "issue-close --reason usage errors: no comment, no close"

# A malformed duplicate-of reference is refused before either issue is read, so
# a closing issue that does not exist cannot turn it into a lookup error.
new_case "$CONFIG_MAIN"
run issue-close 999 --reason duplicate-of 'not#a#ref'
expect "issue-close --reason duplicate-of: a malformed reference is a usage error" 2 \
  "\`not#a#ref\` is not an issue reference"
check "$(jq -c 'select(.[0] == "issue" or index("graphql") != null)' "$CASE_DIR/gh.log" | wc -l | tr -d ' ')" 0 \
  "issue-close --reason duplicate-of, a malformed reference: no issue read or write"

# Every verb that opens with iss_init refuses a malformed issue reference, in
# any operand position, before any gh call: a failing `gh repo view` cannot
# replace the usage error with its own.
for verb in $VERBS; do
  case "$verb" in issue-create | issue-field-options) continue ;; esac
  for i in 0 1; do
    args_for "$verb"
    case "${ARGS[$i]-}" in 2 | 3) ;; *) continue ;; esac
    ARGS[i]='not#a#ref'
    new_case "$CONFIG_MAIN"
    set_state '.repoViewError = "no git remotes found"'
    run "$verb" "${ARGS[@]}"
    expect "$verb: a malformed reference as operand $((i + 1)) is a usage error" 2 "\`not#a#ref\` is not an issue reference"
    check "$(wc -l <"$CASE_DIR/gh.log" | tr -d ' ')" 0 "$verb: a malformed reference as operand $((i + 1)): no gh call"
  done
done
new_case "$CONFIG_MAIN"
set_state '.repoViewError = "no git remotes found"'
run issue-close 3 --reason duplicate-of 'not#a#ref'
expect "issue-close --reason duplicate-of: a malformed reference while gh repo view fails" 2 \
  "\`not#a#ref\` is not an issue reference"
check "$(wc -l <"$CASE_DIR/gh.log" | tr -d ' ')" 0 "issue-close --reason duplicate-of, a malformed reference: no gh call"
run issue-close 3 --reason duplicate-of 'bad--owner/lib#5'
expect "issue-close --reason duplicate-of: a malformed repository part while gh repo view fails" 2 \
  "\`bad--owner/lib\` is not a repository"
check "$(wc -l <"$CASE_DIR/gh.log" | tr -d ' ')" 0 "issue-close --reason duplicate-of, a malformed repository part: no gh call"
run issue-close 3 --reason duplicate-of https://github.com/acme/widgets/pull/50
expect "issue-close --reason duplicate-of: a pull request URL while gh repo view fails" 1 "is a pull request"
check "$(wc -l <"$CASE_DIR/gh.log" | tr -d ' ')" 0 "issue-close --reason duplicate-of, a pull request URL: no gh call"
run issue-close 3 --reason duplicate-of 4
expect "issue-close --reason duplicate-of: a well-formed reference still meets the failing gh repo view" 1 \
  "could not resolve the current GitHub repository"

# issue-create does not open with iss_init, and refuses a malformed --parent
# before its first gh call all the same, with a target and without one.
new_case "$CONFIG_MAIN"
printf 'New body.\n' >"$CASE_DIR/repo/new.md"
set_state '.repoViewError = "no git remotes found"'
for parent in 'not#a#ref' 'bad--owner/lib#5'; do
  run issue-create --title "Child" --body-file new.md --parent "$parent"
  expect "issue-create --parent $parent: a usage error while gh repo view fails" 2 "is not a"
  check "$(wc -l <"$CASE_DIR/gh.log" | tr -d ' ')" 0 "issue-create --parent $parent: no gh call"
done
for parent in 'not#a#ref' 'not#a#5' 'bad--owner/lib#5'; do
  run issue-create other --title "Child" --body-file new.md --parent "$parent"
  expect "issue-create <repo> --parent $parent: a usage error while gh repo view fails" 2 "is not a"
  check "$(wc -l <"$CASE_DIR/gh.log" | tr -d ' ')" 0 "issue-create <repo> --parent $parent: no gh call"
done
run issue-create --title "Child" --body-file new.md --parent 1
expect "issue-create --parent: a well-formed reference still meets the failing gh repo view" 1 \
  "could not resolve the current GitHub repository"

# A checkout whose gh default repository is not origin's: a verb given no
# repository acts on origin's, so gh repo view is handed origin's URL.
new_case "$CONFIG_MAIN"
set_state '.defaultRepo = "octo/lib"'
run issue-view 2
expect "gh default repository not origin's: issue-view N reads origin's repository" 0 \
  "https://github.com/acme/widgets/issues/2"
check "$(jq -c 'select(.[0] == "repo")' "$CASE_DIR/gh.log")" \
  '["repo","view","https://github.com/acme/widgets","--json","url","--jq",".url"]' \
  "gh default repository not origin's: gh repo view is given origin's URL"

# An issue already closed: left alone when the reason and target match,
# reopened and closed again when either differs; the comment is posted in both.
new_case "$CONFIG_MAIN"
run issue-close 3 --reason duplicate-of 4
run issue-close 3 --comment "Still a duplicate." --reason duplicate-of 4
expect "issue-close --reason on an issue closed the same way" 0 \
  "Issue #3 \"Widget issue 3\" is already closed with that reason; no change." "comment: posted" "reason:  DUPLICATE of #4"
check "$(gh_calls comment 3) $(gh_calls reopen 3) $(gh_calls close 3)" "1 0 1" \
  "issue-close --reason on an issue closed the same way: commented, neither reopened nor closed"
run issue-close 3 --comment "A duplicate of another." --reason duplicate-of 5
expect "issue-close --reason on an issue closed as a duplicate of another" 0 \
  "Closed issue #3 \"Widget issue 3\"." "comment: posted" "reason:  DUPLICATE of #5"
check "$(gh_calls comment 3) $(gh_calls reopen 3) $(gh_calls close 3) $(reason_of 3)" \
  "2 1 2 CLOSED DUPLICATE I_acme_widgets_5" "issue-close --reason, another target: commented, reopened, closed"
run issue-close 3 --reason not-planned
expect "issue-close --reason on an issue closed with another reason" 0 "Closed issue #3" "reason:  NOT_PLANNED"
check "$(gh_calls reopen 3) $(reason_of 3)" "2 CLOSED NOT_PLANNED -" "issue-close --reason, another reason: reopened, closed"
run issue-close 3 --reason not-planned
expect "issue-close --reason not-planned on an issue closed as not planned" 0 \
  "is already closed with that reason; no change." "reason:  NOT_PLANNED"
run issue-close 3
expect "issue-close with no --reason on a closed issue" 0 "Closed issue #3"
expect_absent "issue-close with no --reason on a closed issue prints no reason line" "reason:"
check "$(gh_calls reopen 3) $(reason_of 3)" "2 CLOSED NOT_PLANNED -" \
  "issue-close with no --reason on a closed issue: not reopened"

# The re-read decides: a reason or duplicate target the close did not record
# exits non-zero after the report.
new_case "$CONFIG_MAIN"
set_state '.closeAs = {"stateReason": "COMPLETED"}'
run issue-close 3 --reason not-planned
expect "issue-close --reason: a reason that did not land" 1 "reason:  COMPLETED" \
  "the close reason on issue \`#3\` should read \`NOT_PLANNED\`, but a re-read shows \`COMPLETED\`"
set_state '.closeAs = {"stateReason": "DUPLICATE", "duplicateOf": null}'
run issue-close 4 --reason duplicate-of 5
expect "issue-close --reason duplicate-of: DUPLICATE with no target" 1 "reason:  DUPLICATE${ISS_NL}" \
  "the duplicate target on issue \`#4\` should read \`#5\`, but a re-read shows \`(none)\`"
set_state '.closeAs = {"stateReason": "DUPLICATE", "duplicateOf": "I_octo_lib_5"}'
run issue-close 6 --reason duplicate-of 5
expect "issue-close --reason duplicate-of: another target recorded" 1 "reason:  DUPLICATE of octo/lib#5" \
  "the duplicate target on issue \`#6\` should read \`#5\`, but a re-read shows \`octo/lib#5\`"

# ---------------------------------------------------------------------------
# Paging: every connection read runs to its end (see the fixture's #3, #12).
# ---------------------------------------------------------------------------

new_case "$CONFIG_MAIN"
run issue-view 12
expect "issue-view: labels, assignees and every slot read past page one" 0 \
  "lbl-118, size:L" "user-104, user-105" "Status:     In progress" "Priority:   High" "Size:       L"
check "$(printf '%s\n' "$OUT" | grep -c '^  - #')" 220 "issue-view: all 110 blocked-by and 110 blocking rows"
check "$(printf '%s\n' "$OUT" | grep -c '^  - #209 Child 209$')" 2 "issue-view: the last edge on each side"
run issue-view 3
check "$(printf '%s\n' "$OUT" | grep -c '^  - #')" 110 "issue-view: all 110 sub-issues"
run issue-view-tree 3
expect "issue-view-tree: walks every sub-issue" 0 "  #209 Child 209  "
check "$(printf '%s\n' "$OUT" | grep -c '^  #[0-9]* Child ')" 110 "issue-view-tree: 110 children walked"

run issue-set-size 12 L
expect "issue-set-size: a label past page one is already set" 0 "#12 size already set to L (via label \`size:L\`)."
run issue-set-priority 12 high
expect "issue-set-priority: a native field past page one is already set" 0 "#12 priority already set to High."
run issue-set-size 12 S
expect "issue-set-size: converges past page one" 0 "#12 size set to S (via label \`size:S\`)."
check "$(state '.repos["acme/widgets"].issues["12"].labels | map(select(startswith("size:"))) | join(",")')" "size:S" \
  "issue-set-size: the label past page one was removed"
run issue-set-status 12 Done
expect "issue-set-status: the board item past page one is written" 0 "Set status on issue #12 to Done."
check "$(state '.repos["acme/widgets"].issues["12"].projectItems | [length, (.[-1].fields.PVTSSF_status.name)] | map(tostring) | join(" ")')" \
  "106 Done" "issue-set-status: no second board item added"

run issue-update 12 --add-labels docs --remove-assignees user-105
expect "issue-update: a re-read past page one sees the change" 0 "labels added:    docs" "assignees removed: user-105"

run issue-unset-blocked-by 12 209
expect "issue-unset-blocked-by: an edge past page one is present" 0 "no longer blocked by #209"
check "$(state '.repos["acme/widgets"].issues["12"].blockedBy | length')" 109 "issue-unset-blocked-by: edge removed"
run issue-set-blocked-by 12 5
expect "issue-set-blocked-by: a write landing past page one is seen" 0 "Marked issue #12 as blocked by #5."
run issue-unset-blocks 12 209
expect "issue-unset-blocks: an edge past page one is present" 0 \
  "Removed blocking relationship: issue #12 no longer blocks #209."

# ---------------------------------------------------------------------------
# issues-discover: the interviews' live lookups, on the origin's host, with no
# repo-config needed.
# ---------------------------------------------------------------------------

DISC_PROJECTS='[{"number":1,"title":"Roadmap","id":"PVT_1"},{"number":2,"title":"Ops","id":"PVT_2"}]'
DISC_FIELDS='[{"id":"PVTSSF_status","name":"Status","dataType":"SINGLE_SELECT","options":[{"id":"OPT_backlog","name":"Backlog"},{"id":"OPT_done","name":"Done"}]},{"id":"PVTF_prio","name":"Priority","dataType":"NUMBER"}]'
DISC_ISSUE_FIELDS='[{"id":"IFSS_priority","name":"Priority","options":[{"id":"IFSSO_high","name":"High"},{"id":"IFSSO_low","name":"Low"}]},{"id":"IFSS_effort","name":"Effort","options":[{"id":"IFSSO_e_low","name":"Low"}]}]'
DISC_ISSUE_TYPES='[{"id":"IT_bug","name":"Bug"},{"id":"IT_feature","name":"Feature"}]'

# discover_all <host> <login>: every subcommand prints what the fixture holds,
# and every gh api call it made carries <host> as --hostname.
discover_all() {
  run issues-discover projects
  check "$RC $OUT" "0 $DISC_PROJECTS" "issues-discover on $1: projects"
  run issues-discover project 2
  check "$RC $OUT" '0 {"number":2,"title":"Ops","id":"PVT_2"}' "issues-discover on $1: project"
  run issues-discover fields 1
  check "$RC $OUT" "0 $DISC_FIELDS" "issues-discover on $1: fields, number and single-select only, past page one"
  run issues-discover issue-fields
  check "$RC $OUT" "0 $DISC_ISSUE_FIELDS" "issues-discover on $1: issue-fields, single-select nodes only"
  run issues-discover issue-types
  check "$RC $OUT" "0 $DISC_ISSUE_TYPES" "issues-discover on $1: issue-types, enabled only"
  run issues-discover viewer
  check "$RC $OUT" "0 {\"host\":\"$1\",\"owner\":\"acme\",\"repo\":\"widgets\",\"login\":\"$2\"}" \
    "issues-discover on $1: viewer"
  check "$(jq -c 'select(.[0] == "api") | .[1:3]' "$CASE_DIR/gh.log" | sort -u)" "[\"--hostname\",\"$1\"]" \
    "issues-discover on $1: every gh api call carries the origin's host"
  check "$(gql_scope projectsV2) / $(gql_scope ') { number title id }') / $(gql_scope 'fields(first')" \
    "owner=acme / owner=acme / owner=acme" "issues-discover on $1: an owner-level lookup carries owner and no repo"
  check "$(gql_scope issueFields) / $(gql_scope issueTypes)" "owner=acme repo=widgets / owner=acme repo=widgets" \
    "issues-discover on $1: a repository lookup carries its owner and repo once each"
}

new_case none
discover_all github.com octocat

# On a GitHub Enterprise origin the fake resolves nothing on github.com, and
# the user gh is authenticated as there is another one.
new_case none
jq '(.repos, .owners) |= with_entries(.value.host = "ghe.example.com") | .hostUsers = {"ghe.example.com": "ghe-octo"}' \
  "$CASE_DIR/state.json" >"$CASE_DIR/state.new" && mv "$CASE_DIR/state.new" "$CASE_DIR/state.json"
discover_all ghe.example.com ghe-octo

new_case none
run issues-discover project 9
expect "issues-discover: an unknown board" 1 "no project \`9\` under \`acme\` on \`github.com\`"
run issues-discover fields 9
expect "issues-discover: fields of an unknown board" 1 "no project \`9\` under \`acme\` on \`github.com\`"

# An owner the host does not resolve is a failure, not an owner with no boards.
new_case none
jq '.owners = {}' "$CASE_DIR/state.json" >"$CASE_DIR/state.new" && mv "$CASE_DIR/state.new" "$CASE_DIR/state.json"
run issues-discover projects
expect "issues-discover: projects of an owner the host does not resolve" 1 "no owner \`acme\` on \`github.com\`"

# issue-fields prints [] with a note when the repo has none to offer.
for variant in null '[]' '"absent"'; do
  new_case none
  jq --argjson v "$variant" '.repos["acme/widgets"].issueFields = $v' "$CASE_DIR/state.json" >"$CASE_DIR/state.new" &&
    mv "$CASE_DIR/state.new" "$CASE_DIR/state.json"
  run issues-discover issue-fields
  case "$variant" in
    '"absent"') expect "issues-discover: issue-fields absent from the schema" 0 "\`issueFields\` is not in the schema on \`github.com\`" ;;
    *) expect "issues-discover: issue-fields $variant" 0 "\`acme/widgets\` has no single-select native issue fields" ;;
  esac
  check "$(printf '%s\n' "$OUT" | tail -n 1)" '[]' "issues-discover: issue-fields $variant prints []"
done

# A null repository is a failure, not a repository with no fields or types.
new_case none
jq '.nullRepos = ["acme/widgets"]' "$CASE_DIR/state.json" >"$CASE_DIR/state.new" &&
  mv "$CASE_DIR/state.new" "$CASE_DIR/state.json"
for sub in issue-fields issue-types; do
  run issues-discover $sub
  expect "issues-discover: $sub of a null repository names it and the host" 1 \
    "repository \`acme/widgets\` not found on \`github.com\`"
done

new_case none
jq '.scopeless = ["ghe.example.com"] | (.repos, .owners) |= with_entries(.value.host = "ghe.example.com")' \
  "$CASE_DIR/state.json" >"$CASE_DIR/state.new" && mv "$CASE_DIR/state.new" "$CASE_DIR/state.json"
for sub in projects "project 1" "fields 1"; do
  read -r -a words <<<"$sub"
  run issues-discover "${words[@]}"
  expect "issues-discover: $sub without read:project names the scope and the host" 1 \
    "the gh token for \`ghe.example.com\` lacks the \`read:project\` scope this lookup needs"
done

new_case none
jq '.repos["acme/widgets"].issueTypes = "absent"' "$CASE_DIR/state.json" >"$CASE_DIR/state.new" &&
  mv "$CASE_DIR/state.new" "$CASE_DIR/state.json"
run issues-discover issue-types
expect "issues-discover: any other failure passes gh's error through" 1 \
  "GitHub GraphQL call failed: gh: Field 'issueTypes' doesn't exist on type 'Repository'"

new_case none
for call in "" "boards" "project" "project x" "fields 1 2" "projects 1" "viewer extra"; do
  # bash 3.2 under set -u calls an empty array unbound, so "" expands to no words this way.
  read -r -a words <<<"$call"
  run issues-discover ${words[@]+"${words[@]}"}
  expect "issues-discover: usage error for '$call'" 2 "usage: issues-discover projects | project <number>"
done
check "$(wc -l <"$CASE_DIR/gh.log" | tr -d ' ')" 0 "issues-discover: a usage error makes no gh call"

# ---------------------------------------------------------------------------
# issue-branch-prefix: the prefix mode from repo-config, the value from
# user-config, repo-level over user-global.
# ---------------------------------------------------------------------------

# branch_case <mode>: a new case whose repo-config names <mode>.
branch_case() {
  new_case "$(printf '%s\n' "$FRONT_MATTER" | sed "s/^issue-branch-naming-prefix: none\$/issue-branch-naming-prefix: $1/")"
}

# user_config <repo|global> <front-matter lines>: write that scope's user-config.
user_config() {
  local path=$CASE_DIR/repo/.issues/user-config.md
  [ "$1" = repo ] || {
    mkdir -p "$CASE_DIR/xdg/issues"
    path=$CASE_DIR/xdg/issues/user-config.md
  }
  printf -- '---\n%s\n---\n' "$2" >"$path"
}

new_case none
run issue-branch-prefix
expect "issue-branch-prefix: missing repo-config" 1 "This repo has no \`.issues/repo-config.md\`. Run \`/repo-config\` to create one."
new_case "---
schema-version: 5
source-control: GitHub
---"
run issue-branch-prefix
expect "issue-branch-prefix: stale schema-version" 1 "is at schema-version \`5\`; this skill requires \`6\`"
new_case "$(printf '%s\n' "$FRONT_MATTER" | sed '/^issue-branch-naming-prefix:/d')"
run issue-branch-prefix
expect "issue-branch-prefix: missing key" 1 "is missing the canonical field \`issue-branch-naming-prefix\`"

# Under none, an unversioned user-config in either scope would abort if read.
branch_case none
user_config repo 'branch-prefix-initials: ev'
user_config global 'branch-prefix-name: edwin'
run issue-branch-prefix
expect "issue-branch-prefix: none prints an empty prefix" 0 "mode: none${ISS_NL}prefix:"
check "$OUT" "mode: none${ISS_NL}prefix:" "issue-branch-prefix: none prints exactly two lines"
check "$(wc -l <"$CASE_DIR/gh.log" | tr -d ' ')" 0 "issue-branch-prefix: makes no gh call"

branch_case initials
user_config global $'schema-version: 1\nbranch-prefix-initials: ev'
run issue-branch-prefix
check "$OUT" "mode: initials${ISS_NL}prefix: ev/" "issue-branch-prefix: initials from the user-global user-config"
user_config repo $'schema-version: 1\nbranch-prefix-initials: jd'
run issue-branch-prefix
check "$OUT" "mode: initials${ISS_NL}prefix: jd/" "issue-branch-prefix: the repo-level value overrides the user-global one"
user_config repo $'schema-version: 1\nbranch-prefix-initials: ""'
run issue-branch-prefix
check "$OUT" "mode: initials${ISS_NL}prefix: ev/" "issue-branch-prefix: an empty repo-level value falls through to the user-global one"

branch_case name
user_config repo $'schema-version: 1\nbranch-prefix-name: edwin'
user_config global $'schema-version: 1\nbranch-prefix-name: someone'
run issue-branch-prefix
check "$OUT" "mode: name${ISS_NL}prefix: edwin/" "issue-branch-prefix: name from the repo-level user-config"
user_config repo $'schema-version: 1\nbranch-prefix-initials: ev'
user_config global $'schema-version: 1\nbranch-prefix-initials: ev'
run issue-branch-prefix
expect "issue-branch-prefix: unset key names it and both writers" 1 \
  "user-config key \`branch-prefix-name\` is unset" "\`/issues:user-config\`" "\`/issues:global-user-config\`"

branch_case initials
run issue-branch-prefix
expect "issue-branch-prefix: no user-config at all is the unset-key error" 1 "user-config key \`branch-prefix-initials\` is unset"
user_config repo $'schema-version: 1\nbranch-prefix-initials:'
user_config global $'schema-version: 1\nbranch-prefix-initials: ""'
run issue-branch-prefix
expect "issue-branch-prefix: an empty value is the unset-key error" 1 "user-config key \`branch-prefix-initials\` is unset"
user_config repo 'branch-prefix-initials: ev'
run issue-branch-prefix
expect "issue-branch-prefix: an unversioned user-config aborts" 1 "predates user-config schema versioning"
for bad in 'e/v' '"e v"' "\"e$(printf '\t')v\""; do
  user_config repo "schema-version: 1${ISS_NL}branch-prefix-initials: $bad"
  run issue-branch-prefix
  expect "issue-branch-prefix: value $bad names the key" 1 \
    "user-config key \`branch-prefix-initials\` resolves to" "contains \`/\` or whitespace"
done

branch_case Initials
run issue-branch-prefix
expect "issue-branch-prefix: an unknown mode quotes it" 1 \
  "sets \`issue-branch-naming-prefix\` to \`Initials\`, which is not one of" "\`/issues:repo-config\`"

# The prefix is not a tracker property: a Jira-tracked repo resolves it too.
new_case "$(printf '%s\n' "$FRONT_MATTER" | sed -e 's/^issues: GitHub$/issues: Jira/' \
  -e 's/^issue-branch-naming-prefix: none$/issue-branch-naming-prefix: initials/')"
user_config repo $'schema-version: 1\nbranch-prefix-initials: ev'
run issue-branch-prefix
check "$OUT" "mode: initials${ISS_NL}prefix: ev/" "issue-branch-prefix: a Jira-tracked repo is read, not refused"

run issue-branch-prefix extra
expect "issue-branch-prefix: takes no arguments" 2 "usage: issue-branch-prefix"

# ---------------------------------------------------------------------------
# Every write is re-read: with writes dropped, each write verb fails.
# ---------------------------------------------------------------------------

export FAKE_GH_DROP_WRITES=1
new_case "$CONFIG_MAIN"
printf 'Hi.\n' >"$CASE_DIR/repo/body.md"
for call in "issue-set-status 2 Done" "issue-set-priority 3 Low" "issue-set-size 3 L" "issue-set-type 3 Feature" \
  "issue-set-parent 5 4" "issue-set-child 4 5" "issue-unset-parent 2" "issue-unset-child 1 2" \
  "issue-set-blocked-by 5 4" "issue-set-blocks 4 5" "issue-unset-blocked-by 2 acme/other#3" \
  "issue-unset-blocks acme/other#3 2" "issue-close 3" "issue-close 4 --reason not-planned" \
  "issue-comment 3 --body-file body.md" \
  "issue-update 3 --title Renamed" "issue-create --title T --body-file body.md"; do
  run $call
  case "$call" in
    issue-update*) expect "${call%% *}: a dropped write exits non-zero" 1 "did not land" ;;
    issue-create*) expect "${call%% *}: a dropped write exits non-zero" 1 "the run stopped before finishing" ;;
    *) expect "${call%% *}: a dropped write exits non-zero" 1 "the write did not land" ;;
  esac
done
printf 'MARK\nnew\n' >"$CASE_DIR/repo/mark.md"
run issue-comment 3 --body-file mark.md --marker MARK
expect "issue-comment --marker: a dropped post exits non-zero" 1 "the write did not land"
jq '.comments = {"500": {"repo": "acme/widgets", "number": 3, "body": "MARK\nold\n", "user": "hubot"}}' \
  "$CASE_DIR/state.json" >"$CASE_DIR/state.next" && mv "$CASE_DIR/state.next" "$CASE_DIR/state.json"
run issue-comment 3 --body-file mark.md --marker MARK
expect "issue-comment --marker: a dropped edit exits non-zero" 1 "the write did not land"
unset FAKE_GH_DROP_WRITES

gql_audit
if [ "$GQL_CALLS" -gt 0 ] && [ "$GQL_BAD" -eq 0 ]; then
  pass "all $GQL_CALLS GraphQL calls carry owner= once and repo= at most once"
elif [ "$GQL_CALLS" -eq 0 ]; then
  OUT=
  failed "the GraphQL audit" "read no GraphQL call"
fi

echo
if [ "$FAILURES" -eq 0 ]; then
  echo "all cases passed"
  rm -rf "$SANDBOX"
  exit 0
fi
echo "$FAILURES failure(s); sandbox left at $SANDBOX"
exit 1
