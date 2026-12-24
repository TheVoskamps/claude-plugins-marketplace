# shellcheck shell=bash
#
# github-prs-common.sh -- sourced by every script in plugins/github-prs/bin/.
# It holds the error catalogue every verb reports through, the `gh`
# call wrapper every verb calls through, the body read every body a
# verb compares or rewrites goes through, and the github-ref call that
# parses the PR reference every PR verb takes, so one message and one
# exit status mean the same thing whichever verb printed it, and one
# reference names the same PR whichever verb received it. A verb reports
# a failure by calling a catalogue entry below and never spells a
# message of its own. Runs under the bash 3.2 macOS ships.
#
# Exit statuses, shared by every verb:
#   0    the verb did what it was asked, or the condition it reports holds
#   1    a generic failure: any command or bash error; stderr says what
#   2    a usage error; nothing was done
#   3    the verb's own negative outcome: a change that did not land on
#        the re-read, a PR that is not open, a merge state still UNKNOWN
#   4    .issues/repo-config.md is missing or lacks what the verb reads
#        from it; for pr-abandon, also a PR or a checkout it refuses
#   126  bash: a command the verb ran was not executable
#   127  bash: a command the verb ran was not found
#   128+N  killed by signal N
# 1 is the generic failure because bash itself exits 1 on a failure no
# trap can intercept, such as an unbound variable under `set -u`; every
# other non-zero status a verb reports sits from 2 up, below 126.
#
# Exit 1 covers a failure the verb does not handle as well as one it
# does: the ERR trap below, which `set -E` passes to every function,
# command substitution and pipeline element, turns any failed command
# into gp_err_command's catalogue line and exit 1, so no verb exits with
# a wrapped tool's own status -- a command that was not found or not
# executable included, so 126 and 127 reach a caller only from where
# the trap cannot see. Under bash 3.2 the trap cannot see a failure in
# these, so no verb uses them:
#   - a command substitution anywhere but as the whole right-hand side
#     of a plain `name=$(...)` assignment -- not in an argument, a test,
#     a `for` or `case` word, a here-document, or `local name=$(...)`;
#   - a `( ... )` subshell, or a `<( ... )` process substitution;
#   - a function called as a condition (`if f`, `f ||`, `! f`), unless
#     every command in it handles its own failure;
#   - `|| exit $?` after an external command, which hands the verb that
#     command's own status as a condition the trap never sees fail.
# Inside a command substitution the trap runs in the substitution's own
# shell, and prints there. A substitution whose failure the verb handles
# -- a fallback, or an `if` -- therefore ends in `|| exit` inside it, so
# its command fails as a condition and the trap stays quiet; one that
# calls a function ends in `|| exit $?` outside it, so the status the
# function's catalogue entry chose is the verb's.

GP_PROGRAM=${0##*/}

set -E
trap 'gp_err_command "$BASH_COMMAND" "$?"' ERR

# gp_fail <status> <message> -- print <message>, prefixed with the
# verb's name, and exit with <status>.
gp_fail() {
  printf '%s: %s\n' "$GP_PROGRAM" "$2" >&2
  exit "$1"
}

# gp_usage_error <message> -- the exit-2 failure. When the verb defines
# a `usage` function, its synopsis follows the message on stderr.
gp_usage_error() {
  printf '%s: %s\n' "$GP_PROGRAM" "$1" >&2
  if command -v usage >/dev/null 2>&1; then
    usage >&2
  fi
  exit 2
}

# gp_not_landed <what> <why> -- the exit-3 failure for a mutation whose
# re-read does not show it: "PR <pr>: <what> did not land: <why>". <pr>,
# here and in every catalogue entry below that names the PR, is the PR
# as GP_PR_NAME spells it.
gp_not_landed() {
  gp_fail 3 "PR $GP_PR_NAME: $1 did not land: $2"
}

# gp_try_gh <gh args...> -- run gh, passing its stdout through and
# returning its status, for a caller that reads an answer out of a failed
# call. Call it as a condition, `gp_try_gh ... || rc=$?`.
#
# A `gh api` call goes to gh's default host whatever host the checkout's
# remote is on, so an `api` call here carries --hostname "$GP_HOST",
# which a verb sets with gp_resolve_repo before its first one. Every
# `gh pr` call carries --repo naming the repository gp_resolve_repo
# resolved, so that gh never picks one by its own choice of remote.
gp_try_gh() {
  if [ "$1" = api ]; then
    shift
    gh api --hostname "$GP_HOST" "$@"
  else
    gh "$@"
  fi
}

# gp_gh <gh args...> -- gp_try_gh, for a call whose failure is the
# verb's. gh's stderr has already reached ours; add the catalogue line
# naming the call and exit 1. Call it as `out=$(gp_gh ...) || exit $?`,
# since an exit inside a command substitution leaves only its subshell.
gp_gh() {
  local rc=0
  gp_try_gh "$@" || rc=$?
  if [ "$rc" -ne 0 ]; then
    gp_err_gh "$1 $2" "$rc"
  fi
}

# gp_github_ref <github-ref args...> -- run github-ref, which the
# github-tools plugin puts on PATH, passing its line through. Exits 1
# with gp_err_github_ref's line on any status but 0, 2 and 3, which it
# returns for the caller to branch on: call it as
# `line=$(gp_github_ref ... || exit) || rc=$?`, and exit with any rc
# but those three, whose catalogue line is already printed.
gp_github_ref() {
  local rc=0
  github-ref "$@" || rc=$?
  case "$rc" in
    0 | 2 | 3) return "$rc" ;;
  esac
  gp_err_github_ref "$1" "$rc"
}

# gp_issues <script> <args...> -- run a script the issues plugin puts on
# PATH, passing its stdout through. On failure its stderr has already
# reached ours, and may point at its stdout, so that goes to stderr too;
# then add the catalogue line naming the script and exit 1.
gp_issues() {
  local out rc=0
  out=$("$@" || exit) || rc=$?
  if [ "$rc" -ne 0 ]; then
    [ -z "$out" ] || printf '%s\n' "$out" >&2
    gp_err_issues "$1" "$rc"
  fi
  printf '%s\n' "$out"
}

# gp_current_repo -- set GP_CUR_HOST, GP_CUR_OWNER and GP_CUR_REPO to
# the current repository, the one the checkout's `origin` remote names,
# as `github-ref origin` resolves it. Exits 1 when it cannot. Runs
# github-ref at most once per run.
GP_CUR_HOST=
gp_current_repo() {
  local line rc=0
  [ -z "$GP_CUR_HOST" ] || return 0
  line=$(gp_github_ref origin || exit) || rc=$?
  case "$rc" in
    0) ;;
    2 | 3) gp_err_no_current_repo "$rc" ;;
    *) exit "$rc" ;;
  esac
  IFS='|' read -r GP_CUR_HOST GP_CUR_OWNER GP_CUR_REPO <<<"$line"
}

# gp_resolve_repo -- set GP_HOST, GP_OWNER, GP_REPO and GP_REPO_ARG
# (host/owner/repo) to the PR's repository: already set when gp_parse_pr
# resolved a reference naming a repository, the current repository
# otherwise. A verb calls it in its own shell once its arguments are
# checked, so that a usage error makes no gh call and the lookup is kept.
GP_HOST=
GP_OWNER=
GP_REPO=
GP_REPO_ARG=
gp_resolve_repo() {
  [ -z "$GP_REPO_ARG" ] || return 0
  gp_current_repo
  GP_HOST=$GP_CUR_HOST
  GP_OWNER=$GP_CUR_OWNER
  GP_REPO=$GP_CUR_REPO
  GP_REPO_ARG="$GP_HOST/$GP_OWNER/$GP_REPO"
}

# The two context repositories gp_parse_pr and gp_closing_issues hand
# github-ref, so that a reference is parsed and checked before any gh
# call. A part the reference names comes back the same under both; one
# it leaves out comes back as each context's own, and the two differ in
# every part.
# No GitHub host sits under the reserved `.invalid` top-level domain.
GP_CONTEXT_A=context-a.invalid/github-ref-context-a/github-ref-context-a
GP_CONTEXT_B=context-b.invalid/github-ref-context-b/github-ref-context-b

# gp_parse_pr <ref> -- parse a PR reference, in any form `github-ref item
# --type pr` takes. Sets
#   GP_PR        the PR number
#   GP_PR_NAME   the PR as a message names it: #N, or host/owner/repo#N
#                when the reference named a repository
#   GP_HOST, GP_OWNER, GP_REPO and GP_REPO_ARG when the reference named
#                a repository; left empty for gp_resolve_repo otherwise
# A reference that names a repository without its host, or without its
# owner and host, takes what it omits from the current repository. A
# malformed reference is a usage error before any gh call.
gp_parse_pr() {
  local ref=$1 line rc=0 host owner repo n other_host other_owner other_repo
  line=$(gp_github_ref item --type pr --in "$GP_CONTEXT_A" -- "$ref" || exit) || rc=$?
  case "$rc" in
    0) ;;
    2) gp_err_not_pr_ref "$ref" ;;
    3) gp_err_github_ref item "$rc" ;;
    *) exit "$rc" ;;
  esac
  IFS='|' read -r host owner repo n _ <<<"$line"
  # The second parse differs from the first only in its context, which a
  # reference github-ref accepted under the first never reaches as a
  # refusal; a 2 or a 3 here is still reported through the catalogue.
  line=$(gp_github_ref item --type pr --in "$GP_CONTEXT_B" -- "$ref" || exit) || rc=$?
  case "$rc" in
    0) ;;
    2) gp_err_not_pr_ref "$ref" ;;
    3) gp_err_github_ref item "$rc" ;;
    *) exit "$rc" ;;
  esac
  IFS='|' read -r other_host other_owner other_repo _ <<<"$line"
  GP_PR=$n
  if [ "$repo" != "$other_repo" ]; then
    GP_PR_NAME="#$n"
    return 0
  fi
  if [ "$host" != "$other_host" ]; then
    gp_current_repo
    host=$GP_CUR_HOST
    if [ "$owner" != "$other_owner" ]; then
      owner=$GP_CUR_OWNER
    fi
  fi
  GP_HOST=$host
  GP_OWNER=$owner
  GP_REPO=$repo
  GP_REPO_ARG="$GP_HOST/$GP_OWNER/$GP_REPO"
  GP_PR_NAME="$GP_REPO_ARG#$n"
}

# gp_lc <string> -- <string> lowercased. GitHub matches host, owner and
# repository names without regard to case, so a comparison or a name
# built from them lowercases them first.
gp_lc() { printf '%s' "$1" | tr '[:upper:]' '[:lower:]'; }

# gp_other_repo -- print `yes` when the PR's repository is not the
# current one, compared through gp_lc, and nothing otherwise; a PR whose
# repository is still unresolved is the current repository's, since
# gp_parse_pr resolves every one a reference names. Call it as
# `x=$(gp_other_repo) || exit $?`: it
# prints rather than returning a status because a function called as a
# condition runs outside the ERR trap.
gp_other_repo() {
  local named current
  [ -n "$GP_REPO_ARG" ] || return 0
  gp_current_repo
  named=$(gp_lc "$GP_REPO_ARG") || exit $?
  current=$(gp_lc "$GP_CUR_HOST/$GP_CUR_OWNER/$GP_CUR_REPO") || exit $?
  if [ "$named" != "$current" ]; then
    echo yes
  fi
}

# gp_pr <subcommand> <args...> -- `gh pr <subcommand> <PR> <args...>`
# through gp_gh, with --repo naming the PR's repository, which
# gp_resolve_repo resolves.
gp_pr() {
  local sub=$1
  shift
  gp_resolve_repo
  gp_gh pr "$sub" "$GP_PR" "$@" --repo "$GP_REPO_ARG"
}

# gp_issue_number <arg> -- the issue number with any leading `#`
# stripped, or a usage error when what is left is not all digits.
gp_issue_number() {
  local n=${1#\#}
  case "$n" in
    '' | *[!0-9]*) gp_err_not_issue_number "$1" ;;
  esac
  printf '%s\n' "$n"
}

# gp_joined <list> -- the words of <list>, separated by any whitespace,
# as one comma-separated list.
gp_joined() {
  printf '%s\n' "$1" |
    awk '{ for (i = 1; i <= NF; i++) printf "%s%s", (n++ ? ", " : ""), $i }'
}

# gp_closing_issues <body> -- the one closing-line recognizer: print the
# issues <body> closes in the PR's repository, one per line, ascending,
# without duplicates. An issue counts only when a closing keyword
# (close, closes, closed, fix, fixes, fixed, resolve, resolves,
# resolved, any case), as a whole word and optionally followed by a
# colon, is followed by whitespace and then immediately by a reference
# to it that ends where a word would: an issue reference `github-ref item
# --type issue` accepts, other than a bare N, naming the PR's repository.
# The reference is the shortest such start of the text after the
# whitespace. Each reference needs its own keyword; any other text counts
# as not closed. N prints without leading zeros, and #0 closes nothing.
# A reference is parsed under the two placeholder contexts first, so one
# that leaves its whole repository out, as #N does, needs no lookup; the
# PR's repository is the one gp_resolve_repo resolves, looked up, when it
# is not yet resolved, only when a reference names a repository. That
# lookup runs in a pipeline subshell, so a failed one
# prints its catalogue line there and fails the pipeline -- only under
# the pipefail every verb sets, without which sort's 0 masks it. The
# pipeline's `|| exit 1` keeps the trap from printing a second line
# for it, and exits its substitution's shell with the generic failure
# whichever element failed: call it as
# `out=$(gp_closing_issues ...) || exit $?`.
gp_closing_issues() {
  local rest want='' token after i ref line rc n repo other_repo found
  local word=abcdefghijklmnopqrstuvwxyz0123456789_
  local kw='close|closes|closed|fix|fixes|fixed|resolve|resolves|resolved'
  local re="(^|[^$word])($kw):?[[:space:]]+([^[:space:]]+)"
  rest=$(gp_lc "$1") || exit $?
  # A match ends at the end of a run of non-whitespace, so its first
  # occurrence is where it matched. Scanning resumes after the reference
  # found, or at the run when it holds none.
  while [[ $rest =~ $re ]]; do
    token=${BASH_REMATCH[3]}
    after=${rest#*"${BASH_REMATCH[0]}"}
    rest=$token$after
    found=
    i=1
    while [ -z "$found" ] && [ "$i" -le "${#token}" ]; do
      ref=${token:0:$i}
      case "${token:$i:1}" in
        '' | [!$word]) ;;
        *) ref= ;;
      esac
      case "$ref" in
        '' | *[!0123456789]*) ;;
        *) ref= ;;
      esac
      i=$((i + 1))
      [ -n "$ref" ] || continue
      rc=0
      line=$(gp_github_ref item --type issue --in "$GP_CONTEXT_A" -- "$ref" || exit) || rc=$?
      case "$rc" in
        0) ;;
        2) continue ;;
        3) gp_err_github_ref item "$rc" ;;
        *) exit "$rc" ;;
      esac
      IFS='|' read -r _ _ repo n _ <<<"$line"
      line=$(gp_github_ref item --type issue --in "$GP_CONTEXT_B" -- "$ref" || exit) || rc=$?
      case "$rc" in
        0) ;;
        2) continue ;;
        3) gp_err_github_ref item "$rc" ;;
        *) exit "$rc" ;;
      esac
      IFS='|' read -r _ _ other_repo _ <<<"$line"
      found=yes
      rest=${token:$((i - 1))}$after
      if [ "$repo" = "$other_repo" ]; then
        if [ -z "$want" ]; then
          gp_resolve_repo
          want=$(gp_lc "$GP_REPO_ARG") || exit $?
        fi
        line=$(gp_github_ref item --type issue --in "$want" -- "$ref" || exit) || rc=$?
        case "$rc" in
          0) ;;
          2) continue ;;
          3) gp_err_github_ref item "$rc" ;;
          *) exit "$rc" ;;
        esac
        line=${line%|*|*}
        [ "${line//|//}" = "$want" ] || continue
      fi
      n=${n#"${n%%[!0]*}"}
      [ -z "$n" ] || printf '%s\n' "$n"
    done
  done | sort -nu || exit 1
}

# gp_number_kind <N> -- print what number N names in the PR's repository:
# `Issue`, `PullRequest`, or nothing when it names neither. gh exits
# non-zero for a number that names nothing, with GitHub's NOT_FOUND on
# stdout; any other failure is the verb's. A number past GraphQL's 32-bit
# Int names nothing, and is not sent. Call it after gp_resolve_repo.
gp_number_kind() {
  local out rc=0 missing
  if [ "${#1}" -gt 10 ] || [ "$1" -gt 2147483647 ]; then
    return 0
  fi
  out=$(gp_try_gh api graphql -f owner="$GP_OWNER" -f repo="$GP_REPO" -F number="$1" \
    -f query="query(\$owner: String!, \$repo: String!, \$number: Int!) {
      repository(owner: \$owner, name: \$repo) {
        issueOrPullRequest(number: \$number) { __typename }
      }
    }" || exit) || rc=$?
  if [ "$rc" -ne 0 ]; then
    missing=$(printf '%s\n' "$out" | jq -r 'any(.errors[]?;
      .type == "NOT_FOUND" and .path == ["repository", "issueOrPullRequest"])' 2>/dev/null || true)
    [ "$missing" = true ] || gp_err_gh "api graphql" "$rc"
    return 0
  fi
  printf '%s\n' "$out" | jq -r '.data.repository.issueOrPullRequest.__typename // ""'
}

# gp_repo_path <suffix> -- a REST path under the PR's repository, which
# gp_resolve_repo resolves. The host is gp_try_gh's --hostname.
gp_repo_path() {
  gp_resolve_repo
  printf 'repos/%s/%s/%s\n' "$GP_OWNER" "$GP_REPO" "$1"
}

# gp_read_body <suffix> -- print the stored `body` of the REST object at
# repos/<owner>/<repo>/<suffix> in the PR's repository, empty for a null
# body, followed by a newline. Every gh read path rewrites a JSON \u00XX
# control escape into caret notation, a literal `\u0001` in the text
# included, so the read goes through curl to GP_HOST's REST API with the
# token `gh auth token` prints for that host, run with the repository in
# GH_REPO, which gh itself ignores there and a gh wrapper that picks a
# credential per repository reads. The token reaches curl on
# stdin, never as an argument. A failed token read exits 1 with gp_gh's
# catalogue line, a failed curl exits 1 with gp_err_curl's, after
# curl's own error, and a response that is not a JSON object exits 1
# with gp_err_not_object's. Call it as `x=$(gp_read_body ...) || exit $?`,
# after gp_resolve_repo in the verb's own shell: the gp_resolve_repo inside
# runs in the substitution's shell and keeps nothing, so without the earlier
# call every read looks the current repository up again.
gp_read_body() {
  local api url token json
  gp_resolve_repo
  url="repos/$GP_OWNER/$GP_REPO/$1"
  api=$(gp_lc "$GP_HOST") || exit $?
  case "$api" in
    github.com) api=https://api.github.com ;;
    *.ghe.com) api="https://api.$api" ;;
    *) api="https://$GP_HOST/api/v3" ;;
  esac
  url="$api/$url"
  token=$(GH_REPO="$GP_HOST/$GP_OWNER/$GP_REPO" gp_gh auth token --hostname "$GP_HOST") || exit $?
  json=$(curl --silent --show-error --fail -H @- \
    -H 'Accept: application/vnd.github+json' "$url" \
    <<<"Authorization: Bearer $token" || exit) || gp_err_curl "$url" "$?"
  if ! printf '%s\n' "$json" | jq -e 'type == "object"' >/dev/null 2>&1; then
    gp_err_not_object "$url"
  fi
  printf '%s\n' "$json" | jq -r '.body // ""'
}

# --- The catalogue --------------------------------------------------------
# One entry per message, grouped by exit status. Each prints its line
# and exits.

# Exit 2: usage errors.
gp_err_no_pr() { gp_usage_error "No PR was supplied."; }
gp_err_one_pr() { gp_usage_error "Pass exactly one PR."; }
gp_err_pr_and_body_file() { gp_usage_error "Pass a PR and \`--body-file <path>\`."; }
gp_err_pr_and_issues() { gp_usage_error "Pass a PR and at least one issue number."; }
gp_err_not_pr_ref() {
  gp_usage_error "\`$1\` is not a PR. Pass N, #N, repo#N, owner/repo#N, host/owner/repo#N, or https://host/owner/repo/pull/N."
}
gp_err_not_issue_number() { gp_usage_error "\`$1\` is not an issue number."; }
gp_err_unknown_arg() { gp_usage_error "\`$1\` is not an argument $GP_PROGRAM takes."; }
# gp_err_needs_value <flag> <what the value is, with its article>
gp_err_needs_value() { gp_usage_error "\`$1\` needs $2."; }
# gp_err_missing <what was not supplied>
gp_err_missing() { gp_usage_error "No $1 was supplied."; }
gp_err_unreadable() { gp_usage_error "\`$1\` is not a readable file."; }
gp_err_bad_state() { gp_usage_error "\`$1\` is not a state. Pass open, closed, merged, or all."; }
gp_err_jq_needs_json() {
  gp_usage_error "\`--jq\` filters the \`--json\` fields, so it needs \`--json\` too."
}
gp_err_ref_alone() {
  gp_usage_error "\`--ref\` prints the PR's reference alone, so it takes no \`--json\`."
}
gp_err_no_verdict() {
  gp_usage_error "No \`--verdict\` was supplied. Pass exactly one of \`approve\`, \`request_changes\`, or \`comment\`."
}
# gp_err_verdict_twice <first value> <second value>
gp_err_verdict_twice() {
  gp_usage_error "\`--verdict\` was supplied more than once, as \`$1\` and \`$2\`. Pass exactly one of \`approve\`, \`request_changes\`, or \`comment\`."
}
gp_err_bad_verdict() {
  gp_usage_error "\`$1\` is not a verdict. Pass \`approve\`, \`request_changes\`, or \`comment\`."
}
gp_err_both_bodies() {
  gp_usage_error "Both an inline \`<body>\` and \`--body-file <path>\` were supplied. Pass exactly one."
}
gp_err_no_body() {
  gp_usage_error "No review body was supplied. Pass either an inline \`<body>\` or \`--body-file <path>\`."
}
gp_err_many_bodies() { gp_usage_error "More than one review body was supplied. Pass exactly one."; }

# Exit 3: the verb's own negative outcomes.
# gp_err_not_open <state>
gp_err_not_open() {
  gp_fail 3 "PR $GP_PR_NAME is $1, not open. Merge readiness is only computed for an open PR."
}
# gp_err_still_unknown <reads made>
gp_err_still_unknown() {
  gp_fail 3 "PR $GP_PR_NAME: mergeable is still UNKNOWN after $1 reads. GitHub has not finished computing the merge state."
}
# gp_err_no_pr_in_url <what gh printed> -- gh pr create succeeded but
# named no PR number, so there is nothing to re-read.
gp_err_no_pr_in_url() {
  gp_fail 3 "gh pr create reported \`$1\`, which names no PR number"
}
# gp_err_flip_not_landed <ready|draft> <isDraft read back>
gp_err_flip_not_landed() {
  gp_not_landed "the $1 flip" "the re-read still reports isDraft $2"
}
# gp_err_draft_pr_not_landed <read back> <wanted>, each spelled
# "<isDraft> <base> <head>".
gp_err_draft_pr_not_landed() {
  gp_not_landed "the draft PR" \
    "the re-read reports isDraft, base and head as \`$1\`, not \`$2\`"
}
# gp_err_body_not_landed <what was written into the body>
gp_err_body_not_landed() {
  gp_not_landed "$1" "the re-read body is not the body written"
}
# gp_err_body_file_not_landed <body file>
gp_err_body_file_not_landed() {
  gp_not_landed "the body edit" "the re-read body differs from $1"
}
# gp_err_comment_no_id <what gh printed>
gp_err_comment_no_id() {
  gp_not_landed "the comment" "gh reported \`$1\`, which names no comment id"
}
# gp_err_comment_not_landed <comment id> <body file>
gp_err_comment_not_landed() {
  gp_not_landed "the comment" "comment $1's body differs from $2"
}
gp_err_review_missing() {
  gp_not_landed "the review" "no new review is on the PR"
}
# gp_err_review_state <review id> <state read back> <state wanted>
gp_err_review_state() {
  gp_not_landed "the review" "review $1 has state $2, not $3"
}
# gp_err_review_body <review id>
gp_err_review_body() {
  gp_not_landed "the review" "review $1's body is not the body written"
}
# gp_err_close_not_landed <state read back>
gp_err_close_not_landed() {
  gp_not_landed "the close" "the re-read still reports state $1"
}
# gp_err_branch_not_deleted <branch> <owner/repo>
gp_err_branch_not_deleted() {
  gp_not_landed "the branch deletion" "branch $1 is still on $2"
}

# Exit 1: a command the verb ran failed.
# gp_err_command <command> <its exit status> -- the ERR trap's entry,
# for a failure the verb did not handle.
gp_err_command() { gp_fail 1 "\`$1\` failed (exit $2)"; }
# gp_err_gh <gh subcommand> <gh's exit status>
gp_err_gh() { gp_fail 1 "gh $1 failed (exit $2)"; }
# gp_err_github_ref <github-ref subcommand> <its exit status> -- github-ref
# exited with a status the caller has no use for: one its contract does not
# name, such as bash's 127 when it is not on PATH, or a 3 from a call whose
# --in leaves no checkout lookup to fail.
gp_err_github_ref() { gp_fail 1 "github-ref $1 failed (exit $2); github-prs needs the github-tools plugin enabled"; }
# gp_err_issues <issues script> <its exit status>
gp_err_issues() {
  if [ "$2" -eq 127 ]; then
    gp_fail 1 "$1 is not on PATH; github-prs needs the issues plugin enabled"
  fi
  gp_fail 1 "$1 failed (exit $2)"
}
# gp_err_branch_left <branch> <owner/repo> <status> -- pr-abandon's last
# step, the remote deletion, failed with <status> after printing its own
# catalogue line; exit with that status, 1 or 3.
gp_err_branch_left() {
  gp_fail "$3" "PR $GP_PR_NAME is closed; the remote branch $1 on $2 is all that is left to delete"
}
# gp_err_no_current_repo <github-ref origin's exit status>
gp_err_no_current_repo() {
  gp_fail 1 "could not resolve the current repository from the checkout's \`origin\` remote (github-ref origin exit $1)"
}
# gp_err_curl <URL> <curl's exit status>
gp_err_curl() { gp_fail 1 "curl $1 failed (exit $2)"; }
# gp_err_not_object <URL> -- curl succeeded with a response that is not
# a JSON object, such as an empty one.
gp_err_not_object() { gp_fail 1 "curl $1 returned no JSON object"; }
# gp_err_git <the git call, as the message names it>
gp_err_git() { gp_fail 1 "$1 failed"; }
# gp_err_operation <operation> <default branch> <worktree> -- pr-abandon's
# stand-in for git switch's own refusal, so it exits as that one does.
gp_err_operation() {
  gp_fail 1 "The worktree at $3 cannot switch to $2 while a $1 is in progress there. Finish or abort it first."
}
gp_err_not_a_repo() { gp_fail 1 "not inside a git repository"; }
# gp_err_cannot_read <file or directory> -- one the verb found, rather
# than was given, and cannot read.
gp_err_cannot_read() { gp_fail 1 "reading $1 failed"; }
# gp_err_merge_no_conflict <the base, as the report names it>
gp_err_merge_no_conflict() {
  gp_fail 1 "the trial merge of $1 failed without leaving a conflicted file"
}

# Exit 4: repo-config.
gp_err_no_config() {
  gp_fail 4 "This repo has no \`.issues/repo-config.md\`. Run \`/repo-config\` to create one."
}
# gp_err_config_key <key>
gp_err_config_key() {
  gp_fail 4 "\`.issues/repo-config.md\` has no \`$1\` in its front matter."
}

gp_err_no_status_slot() {
  gp_fail 4 "\`.issues/repo-config.md\` configures no \`status\` slot. Run \`/repo-config\` to add one."
}
gp_err_no_backlog() {
  gp_fail 4 "The \`status\` slot in \`.issues/repo-config.md\` has no \`Backlog\` option. Run \`/repo-config\` to reconfigure it."
}

# Exit 4: pr-abandon's refusals.
gp_err_merged() {
  gp_fail 4 "PR $GP_PR_NAME is merged; a merged pull request is not abandoned."
}
gp_err_closed() {
  gp_fail 4 "PR $GP_PR_NAME is already closed; only an open pull request is abandoned."
}
# gp_err_fork <the fork's owner/repo, empty when it was deleted>
gp_err_fork() {
  local fork="a fork that was deleted"
  [ -z "$1" ] || fork="the fork $1"
  gp_fail 4 "PR $GP_PR_NAME is from $fork; a pull request from a fork is not abandoned."
}
gp_err_other_repo() {
  gp_fail 4 "PR $GP_PR_NAME is not in the current repository; only a pull request of the repository $GP_PROGRAM runs in is abandoned."
}
# gp_err_default_branch <branch>
gp_err_default_branch() {
  gp_fail 4 "PR $GP_PR_NAME has the default branch $1 as its head; abandoning it would delete that branch."
}
# gp_err_config_changed <checkout> <default branch>
gp_err_config_changed() {
  gp_fail 4 "\`.issues/repo-config.md\` has an uncommitted change in the checkout at $1, so switching to $2 may not leave the one $2 has. Commit the change or undo it first."
}
# gp_err_config_excluded <checkout> <default branch>
gp_err_config_excluded() {
  gp_fail 4 "The sparse checkout at $1 leaves out \`.issues/repo-config.md\`, so switching to $2 does not leave the one $2 has. Add \`.issues\` to the sparse checkout first."
}
# gp_err_default_held <head branch> <default branch> <worktree, as
# pr-abandon's worktree_name names it>
gp_err_default_held() {
  gp_fail 4 "This checkout is on $1 and cannot switch to $2, which $3 has checked out. Run $GP_PROGRAM from there."
}
# gp_err_no_default_branch <head branch> <default branch>
gp_err_no_default_branch() {
  gp_fail 4 "This checkout is on $1 and cannot switch to $2, which is neither a local branch nor on origin as last fetched. Run \`git fetch origin $2:$2\` first."
}
# gp_err_unfinished <rebase|bisect> <branch> <worktree, as
# pr-abandon's worktree_name names it>
gp_err_unfinished() {
  gp_fail 4 "A $1 of $2 is unfinished in $3. Finish or abort it first."
}
# gp_err_not_an_issue <N> <gp_number_kind's answer>
gp_err_not_an_issue() {
  local what="names nothing in the PR's repository"
  [ "$2" != PullRequest ] || what="is a pull request"
  gp_fail 4 "PR $GP_PR_NAME has a closing line for #$1, which $what, not an issue. Take the line out of the PR's body first."
}
