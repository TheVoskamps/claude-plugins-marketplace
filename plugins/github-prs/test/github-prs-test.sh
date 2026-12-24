#!/usr/bin/env bash
#
# github-prs-test.sh -- drive every script in plugins/github-prs/bin/,
# under the bash 3.2 macOS ships, against a stub `gh` on PATH. The stub
# records each call's argv, keeps the PR's state in files so a mutating
# verb's re-read sees what the mutation left, and applies a call's
# `--jq` expression with the real `jq`, so the scripts' own filters run.
# It resolves an `api` call only on the host the case gives the checkout
# or the reference names, so a call that drops `--hostname` fails its
# verb, and pages a GraphQL query only under `--paginate` over a query
# that takes `$endCursor`, so pr-files is shown to walk every page of a
# PR with more files than one page holds.
# As the real gh does, every stub gh read returns a \u00XX control
# escape in caret notation; a stub `curl` beside it serves the REST reads
# of the same state as stored, which every body a verb compares or
# rewrites is read through. The stub curl answers only on the case's
# host and only with the token the stub gh prints for that host, so a
# body read that went through gh or reached another host fails its case.
# A case that touches `noop` makes every stub gh mutation but a branch
# deletion report success without landing as asked -- a create opens a PR
# that is not a draft, a comment carries other text, and every other one
# changes nothing -- which is how a change that did not land is staged.
# `delete-noop` does the same for a branch deletion alone.
# The ERR-trap fixture sources the common helper and fails a command at
# top level, inside a function, inside a command substitution, and inside
# a function called from one; each must exit 1 with the catalogue line
# and run nothing after the failure. A git that fails under
# pr-merge-conflicts checks that an unhandled git step exits 1 with the
# catalogue line and still removes the worktree, and a sort that fails
# under pr-closing-issues, that its pipeline exits 1 whatever sort's
# status. A case for another repository's PR under
# pr-merge-conflicts reaches a bare repository standing in for it through
# git's `insteadOf`.
#
# Needs jq and git on PATH, and plugins/github-tools/bin/github-ref and
# plugins/issues/bin/issue-field-options in the same checkout. Reaches no network.
#
# Usage: github-prs-test.sh    (exit 0 when every case passes)

set -uo pipefail

TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BIN="$TEST_DIR/../bin"
SANDBOX="$(mktemp -d "${TMPDIR:-/tmp}/github-prs-test.XXXXXX")"
trap 'rm -rf "$SANDBOX"' EXIT
FAILURES=0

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

mkdir -p "$SANDBOX/bin"
cat >"$SANDBOX/bin/gh" <<'STUB'
#!/usr/bin/env bash
S=$STUB_DIR
printf '%s\n' "$*" >>"$S/calls"

jq_expr=
prev=
body_file=
query=
paginate=
for a in "$@"; do
  [ "$prev" = --jq ] && jq_expr=$a
  [ "$prev" = --body-file ] && body_file=$a
  case "$prev $a" in
    "-f query="*) query=${a#query=} ;;
  esac
  [ "$a" = --paginate ] && paginate=yes
  prev=$a
done
if [ "$body_file" = - ]; then
  cat >"$S/stdin"
  body_file="$S/stdin"
fi

# A case's `fail` holds the first two arguments of the call the stub
# refuses, and its `fail-left`, when present, limits the refusal to that
# many calls, so a retried call can succeed.
if [ -f "$S/fail" ] && [ "$1 $2" = "$(cat "$S/fail")" ]; then
  left=$(cat "$S/fail-left" 2>/dev/null || echo refuse)
  if [ "$left" = refuse ] || [ "$left" -gt 0 ]; then
    [ "$left" = refuse ] || echo $((left - 1)) >"$S/fail-left"
    echo "stub gh: $1 $2 refused" >&2
    exit 1
  fi
fi

# As gh does on every read path, a \u00XX control escape in the text
# comes back in caret notation: a literal `\u0001` reads as `\^A`.
caret() {
  jq -Rr 'gsub("\\\\u00(?<h>[01][0-9a-fA-F])";
    "\\^" + ([(.h | ascii_downcase | explode | map(if . >= 97 then . - 87 else . - 48 end) | .[0] * 16 + .[1]) + 64] | implode))'
}
out() { if [ -n "$jq_expr" ]; then jq -r "$jq_expr"; else cat; fi | caret; }
landed() { [ ! -f "$S/noop" ]; }
val() { if [ -f "$S/$1" ]; then cat "$S/$1"; else printf '%s' "$2"; fi; }

# The checkout's repo lives on a case's `host`, github.com by default,
# and the PR on its `api-host`, the checkout's host unless the case names
# another. As gh does, an api call reaches the host its --hostname names
# and github.com without one, and finds nothing on any other host.
if [ "$1" = api ]; then
  api_host=github.com
  if [ "$2" = --hostname ]; then
    api_host=$3
    shift 3
    set -- api "$@"
  fi
  if [ "$api_host" != "$(val api-host "$(val host github.com)")" ]; then
    echo "stub gh: HTTP 404: Not Found (https://$api_host/api/v3/$2)" >&2
    exit 1
  fi
fi

pr_json() {
  views=$(($(val views 0) + 1))
  echo "$views" >"$S/views"
  mergeable=$(sed -n "${views}p" "$S/mergeable-seq" 2>/dev/null)
  [ -n "$mergeable" ] || mergeable=$(tail -n 1 "$S/mergeable-seq" 2>/dev/null)
  [ -n "$mergeable" ] || mergeable=MERGEABLE
  # gh spells a bot author `app/<slug>` where REST spells it `<slug>[bot]`.
  author=$(val author someone)
  case "$author" in
    *'[bot]') author="app/${author%\[bot\]}" ;;
  esac
  jq -n \
    --arg body "$(val body '')" \
    --argjson draft "$(val draft true)" \
    --arg author "$author" \
    --arg state "$(val state OPEN)" \
    --arg head "$(val head feature)" \
    --arg base "$(val base main)" \
    --arg mergeable "$mergeable" \
    --arg mss "$(val merge-state CLEAN)" \
    --arg review "$(val review-decision '')" \
    --argjson rollup "$(val rollup '[]')" \
    --arg url "$(val pr-url https://github.com/o/r/pull/7)" \
    --arg head_repo "$(val head-repo o/r)" \
    '{number: 7, title: "A title", state: $state, isDraft: $draft,
      author: {login: $author}, headRefName: $head, baseRefName: $base,
      headRepository: {nameWithOwner: $head_repo},
      url: $url, body: $body,
      mergeable: $mergeable, mergeStateStatus: $mss,
      reviewDecision: $review, statusCheckRollup: $rollup}'
}

case "$1 $2" in
  "auth token") printf 'token-for-%s\n' "$4" ;;
  "repo view")
    # A case's `resolve-url` makes the stub answer as gh does when the
    # checkout's gh default repository, `cur-repo`, is not origin's: a URL
    # argument resolves to itself, and only a bare call reaches the default.
    url="https://$(val host github.com)/$(val cur-repo o/r)"
    case "$3" in https://*) [ ! -f "$S/resolve-url" ] || url=$3 ;; esac
    jq -n --arg url "$url" '{url: $url}' | out
    ;;
  "pr view") pr_json | out ;;
  "pr diff") echo "diff --git a/x b/x" ;;
  "pr list") val list.json '[]' | out ;;
  "pr ready")
    if landed; then
      if [ "${4:-}" = --undo ]; then echo true >"$S/draft"; else echo false >"$S/draft"; fi
    fi
    ;;
  "pr edit")
    if landed; then cat "$body_file" >"$S/body"; fi
    ;;
  "pr create")
    # Positional: pr-create passes `--draft --base <base> --head <head>`
    # first. A case's `base-override` or `body-override` stands in for
    # the base or the body GitHub kept, and its `create-url` for what gh
    # printed.
    printf '%s\n' "$(val base-override "$5")" >"$S/base"
    printf '%s\n' "$7" >"$S/head"
    if landed; then echo true >"$S/draft"; else echo false >"$S/draft"; fi
    if [ -f "$S/body-override" ]; then cat "$S/body-override" >"$S/body"; else cat "$body_file" >"$S/body"; fi
    printf '%s\n' "$(val create-url "https://github.com/o/r/pull/7")"
    ;;
  "pr comment")
    # A case's `comment-url` stands in for what gh printed.
    if landed; then cat "$body_file" >"$S/comment-555"; else echo other >"$S/comment-555"; fi
    printf '%s\n' "$(val comment-url "https://github.com/o/r/pull/7#issuecomment-555")"
    ;;
  "pr review")
    me=$(val me me)
    # GitHub's refusal of a verdict on the author's own PR, as gh prints it.
    if [ "$me" = "$(val author someone)" ]; then
      case "$4" in
        --approve)
          echo "GraphQL: Review Can not approve your own pull request (addPullRequestReview)" >&2
          exit 1
          ;;
        --request-changes)
          echo "GraphQL: Review Can not request changes on your own pull request (addPullRequestReview)" >&2
          exit 1
          ;;
      esac
    fi
    case "$4" in
      --approve) state=APPROVED ;;
      --request-changes) state=CHANGES_REQUESTED ;;
      *) state=COMMENTED ;;
    esac
    # A case's `review-state` or `review-body` stands in for the state or
    # the body GitHub recorded, instead of the ones posted.
    state=$(val review-state "$state")
    if landed; then
      reviews=$(val reviews.json '[]')
      printf '%s\n' "$reviews" | jq --arg me "$me" --arg state "$state" \
        --arg body "$(val review-body "$(cat "$body_file")")" \
        '. + [{id: (length + 100), user: {login: $me}, state: $state, body: $body}]' \
        >"$S/reviews.json"
    fi
    ;;
  "api --paginate") val reviews.json '[]' | out ;;
  "api graphql")
    # What a number names: an issue, unless the case's `kind-<N>` holds
    # another type name, `missing` for a number that names nothing, or
    # `error` for a read GitHub fails, each answered as GitHub and gh do.
    if [[ $query == *issueOrPullRequest* ]]; then
      for a in "$@"; do
        case "$a" in number=*) n=${a#number=} ;; esac
      done
      kind=$(val "kind-$n" Issue)
      if [ "$kind" = error ]; then
        echo '{"data":{"repository":{"issueOrPullRequest":null}},"errors":[{"type":"INTERNAL","path":["repository","issueOrPullRequest"]}]}'
        echo "gh: Something went wrong" >&2
        exit 1
      fi
      if [ "$kind" = missing ]; then
        echo '{"data":{"repository":{"issueOrPullRequest":null}},"errors":[{"type":"NOT_FOUND","path":["repository","issueOrPullRequest"]}]}'
        echo "gh: Could not resolve to an issue or pull request with the number of $n." >&2
        exit 1
      fi
      jq -n --arg kind "$kind" '{data: {repository: {issueOrPullRequest: {__typename: $kind}}}}'
      exit 0
    fi
    # A PR's files connection, a case's `files-count` files long and
    # served 100 to a page, the file at index i being `dir/f<i>.txt`.
    # As gh does, only --paginate over a query that pages on $endCursor
    # and asks for pageInfo reaches past the first page, and --jq
    # applies to every page.
    case "$query" in
      *'after: $endCursor'*'pageInfo { hasNextPage endCursor }'*) ;;
      *) paginate= ;;
    esac
    total=$(val files-count 0)
    start=0
    while :; do
      end=$((start + 100))
      [ "$end" -le "$total" ] || end=$total
      next=false
      [ "$end" -lt "$total" ] && next=true
      jq -n --argjson s "$start" --argjson e "$end" --argjson next "$next" \
        '{data: {repository: {pullRequest: {files: {
           nodes: [range($s; $e) | {path: "dir/f\(.).txt", additions: ., deletions: 1, changeType: "MODIFIED"}],
           pageInfo: {hasNextPage: $next, endCursor: "c\($e)"}}}}}}' | out
      [ -n "$paginate" ] && [ "$next" = true ] || break
      start=$end
    done
    ;;
  "api repos/"*"/issues/comments/555")
    jq -n --arg body "$(cat "$S/comment-555")" '{body: $body}' | out
    ;;
  "api repos/"*"/pulls/7/reviews/"*)
    id=${2##*/}
    val reviews.json '[]' | jq ".[] | select(.id == $id)" | out
    ;;
  "pr close")
    if landed; then echo CLOSED >"$S/state"; fi
    ;;
  "api repos/"*"/pulls/7")
    # The REST view of the same PR, in the repository the path names. A
    # case's `head-repo` of `null` is a head fork GitHub no longer has.
    repo=${2#repos/}
    repo=${repo%/pulls/7}
    jq -n --arg state "$(val state OPEN)" --arg head "$(val head feature)" \
      --arg head_repo "$(val head-repo o/r)" \
      --arg repo "$repo" --arg default "$(val default-branch main)" \
      '{number: 7, state: (if $state == "OPEN" then "open" else "closed" end),
        merged: ($state == "MERGED"),
        head: {ref: $head,
               repo: (if $head_repo == "null" then null else {full_name: $head_repo} end)},
        base: {repo: {full_name: $repo, name: ($repo | sub(".*/"; "")), default_branch: $default}}}' | out
    ;;
  "api repos/"*"/git/matching-refs/heads/"*)
    # A case's `branches` holds the branches on the remote, one per line.
    prefix=${2#*/git/matching-refs/heads/}
    val branches '' | while IFS= read -r b; do
      case "$b" in "$prefix"*) printf 'refs/heads/%s\n' "$b" ;; esac
    done | jq -R . | jq -s 'map({ref: .})' | out
    ;;
  "api repos/"*"/git/refs/heads/"*)
    # A case's `delete-fail` refuses the deletion, and its `delete-noop`
    # reports success and deletes nothing.
    if [ -f "$S/delete-fail" ]; then
      echo "stub gh: the deletion is refused" >&2
      exit 1
    fi
    if [ ! -f "$S/delete-noop" ]; then
      val branches '' | grep -vxF "${2#*/git/refs/heads/}" >"$S/branches.new"
      mv "$S/branches.new" "$S/branches"
    fi
    ;;
  *)
    echo "stub gh: unexpected call: $*" >&2
    exit 1
    ;;
esac
STUB
chmod +x "$SANDBOX/bin/gh"

# The stub curl serves the REST reads of the state the stub gh keeps, as
# stored: no caret rewrite. It records `curl <URL>` in the same call log,
# answers only on the API of the case's `api-host`, or of its `host` when
# it has none, and only with the token the stub gh prints for that host
# on stdin, as `-H @-` sends it; a case's `curl-fail` makes every call
# fail as --fail does on an HTTP error, and its `curl-empty` makes every
# call on that host with that token succeed with an empty response.
cat >"$SANDBOX/bin/curl" <<'STUB'
#!/usr/bin/env bash
S=$STUB_DIR
url=
for a in "$@"; do
  case "$a" in https://*) url=$a ;; esac
done
printf 'curl %s\n' "$url" >>"$S/calls"
headers=$(cat)
val() { if [ -f "$S/$1" ]; then cat "$S/$1"; else printf '%s' "$2"; fi; }

host=$(val api-host "$(val host github.com)")
case "$host" in
  github.com) api=https://api.github.com ;;
  *) api="https://$host/api/v3" ;;
esac
if [ -f "$S/curl-fail" ] || [ "${url#"$api"/}" = "$url" ] ||
  [ "$headers" != "Authorization: Bearer token-for-$host" ]; then
  echo "curl: (22) The requested URL returned error: 404" >&2
  exit 22
fi
[ ! -f "$S/curl-empty" ] || exit 0
case "${url#"$api"/}" in
  repos/*/pulls/7) jq -n --arg body "$(val body '')" '{number: 7, body: $body}' ;;
  repos/*/issues/comments/555) jq -n --arg body "$(cat "$S/comment-555")" '{id: 555, body: $body}' ;;
  repos/*/pulls/7/reviews/*)
    id=${url##*/}
    val reviews.json '[]' | jq ".[] | select(.id == $id)"
    ;;
  *)
    echo "curl: (22) The requested URL returned error: 404" >&2
    exit 22
    ;;
esac
STUB
chmod +x "$SANDBOX/bin/curl"

# `sleep` is stubbed so the merge-readiness retry schedule costs nothing;
# the waits it was asked for are recorded instead.
cat >"$SANDBOX/bin/sleep" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$1" >>"$STUB_DIR/sleeps"
STUB
chmod +x "$SANDBOX/bin/sleep"

REPO="$SANDBOX/repo"
mkdir -p "$REPO/.issues"
git -C "$REPO" init -q
# Unless a case sets `resolve-url`, the stub answers `gh repo view` with
# the case's repository whatever URL it is given; github-ref only needs an
# origin to hand it.
git -C "$REPO" remote add origin https://github.com/o/r
# github-ref, which the github-tools plugin puts on PATH beside this one.
GITHUB_TOOLS_BIN="$(cd "$TEST_DIR/../../github-tools/bin" && pwd)"
REPO_VIEW="repo view https://github.com/o/r --json url --jq .url"
cat >"$REPO/.issues/repo-config.md" <<'CONFIG'
---
schema-version: 7
default-pr-target-branch: integ
issue-link-prefix: "#"
---
CONFIG

# new_case <name> -- a fresh stub state directory.
new_case() {
  CASE="$SANDBOX/case-$1"
  mkdir -p "$CASE"
}

# run <verb> <args...> -- run one script from $RUN_DIR, or from $REPO when
# it is empty, with a case's own bin/ ahead of the stubs when it has one;
# leaves OUT, ERR, RC.
RUN_DIR=
run() {
  local verb=$1
  shift
  OUT=$(cd "${RUN_DIR:-$REPO}" && PATH="$CASE/bin:$SANDBOX/bin:$GITHUB_TOOLS_BIN:$PATH" STUB_DIR="$CASE" \
    /bin/bash "$BIN/$verb" "$@" 2>"$CASE/stderr")
  RC=$?
  ERR=$(cat "$CASE/stderr")
}

calls() { cat "$CASE/calls" 2>/dev/null; }
call_line() { sed -n "${1}p" "$CASE/calls"; }

# --- every script is executable -----------------------------------------
for script in "$BIN"/pr-*; do
  name=${script##*/}
  check "$([ -x "$script" ] && echo yes)" "yes" "$name is executable"
done

# --- pr-view -------------------------------------------------------------
new_case view-dump
echo "the body" >"$CASE/body"
run pr-view '#7'
check "$RC" "0" "pr-view: exit 0"
check "$(call_line 1)" "$REPO_VIEW" "pr-view: #N resolves origin's repository first"
check_contains "$(call_line 2)" \
  "pr view 7 --json number,title,state,isDraft,author,headRefName,baseRefName,url,body --jq" \
  "pr-view: the default dump asks gh for the fixed field list, with the leading # stripped"
check_contains "$(calls)" "        .body --repo github.com/o/r" "pr-view: the dump names origin's repository"
check "$(printf '%s\n' "$OUT" | head -n 1)" "github.com/o/r#7 A title (OPEN, draft)" \
  "pr-view: the dump opens with the canonical reference, title, state and draft"
check "$(printf '%s\n' "$OUT" | tail -n 1)" "the body" "pr-view: the dump ends with the body"

new_case view-ref
run pr-view 7 --ref
check "$RC" "0" "pr-view --ref: exit 0"
check "$(calls)" "$REPO_VIEW
pr view 7 --json number,url --jq ((.url | ltrimstr(\"https://\") | sub(\"/pull/[0-9]+/?\$\"; \"\")) + \"#\\(.number)\") --repo github.com/o/r" \
  "pr-view --ref: reads the number and URL alone"
check "$OUT" "github.com/o/r#7" "pr-view --ref: prints <host>/<owner>/<repo>#<N>"

new_case view-ref-fork
echo https://ghe.example.com/base-o/base-r/pull/7 >"$CASE/pr-url"
echo fork-o/base-r >"$CASE/head-repo"
echo ghe.example.com >"$CASE/host"
run pr-view 7 --ref
check "$OUT" "ghe.example.com/base-o/base-r#7" "pr-view --ref: a fork PR prints its base repository, on its host"

new_case view-ref-json
run pr-view 7 --ref --json body
check "$RC" "2" "pr-view: --ref with --json is a usage error"
check "$(calls)" "" "pr-view: --ref with --json calls no gh"

# --- PR references -------------------------------------------------------
# Each form is driven through pr-diff, whose `pr diff` call shows where
# the reference sent it; the api host is pr-comment's below.

new_case ref-hash
run pr-diff '#7'
check "$(calls)" "$REPO_VIEW
pr diff 7 --repo github.com/o/r" "reference #N: the current repository's PR, named by --repo"

# A checkout whose gh default repository is not origin's: a verb given a
# bare number, or no reference, acts on origin's.
new_case ref-hash-origin-not-default
echo up/stream >"$CASE/cur-repo"
touch "$CASE/resolve-url"
run pr-diff '#7'
check "$(calls)" "$REPO_VIEW
pr diff 7 --repo github.com/o/r" "reference #N: origin's PR when gh's default repository is another"
new_case list-origin-not-default
echo up/stream >"$CASE/cur-repo"
touch "$CASE/resolve-url"
run pr-list --head b
check "$(calls)" "$REPO_VIEW
pr list --head b --state open --repo github.com/o/r --json number,title,state,headRefName,baseRefName,mergedAt,closedAt,url" \
  "pr-list: lists origin's PRs when gh's default repository is another"

# An owner spelled like a context placeholder's, in part or in whole, is
# the owner the reference names.
new_case ref-placeholder-owner
echo ghe.example.com >"$CASE/host"
run pr-diff 'github-ref-context/r2#7'
check "$(calls)" "$REPO_VIEW
pr diff 7 --repo ghe.example.com/github-ref-context/r2" "reference owner/repo#N: an owner named github-ref-context is the one named"
for owner in github-ref-context-a github-ref-context-b; do
  new_case "ref-context-$owner"
  run pr-diff "$owner/$owner#7"
  check "$(calls)" "$REPO_VIEW
pr diff 7 --repo github.com/$owner/$owner" "reference owner/repo#N: $owner/$owner names that repository"
done

# The second parse, under the other placeholder context, exiting 2 or 3:
# the verb still reports through the catalogue, with one line.
for case in "2|pr-diff: \`#7\` is not a PR. Pass N, #N, repo#N, owner/repo#N, host/owner/repo#N, or https://host/owner/repo/pull/N." \
  "3|pr-diff: github-ref item failed (exit 3); github-prs needs the github-tools plugin enabled"; do
  new_case "ref-second-parse-${case%%|*}"
  mkdir -p "$CASE/bin"
  printf '#!/bin/sh\ncase "$*" in *context-b.invalid*) exit %s ;; esac\nexec "%s/github-ref" "$@"\n' \
    "${case%%|*}" "$GITHUB_TOOLS_BIN" >"$CASE/bin/github-ref"
  chmod +x "$CASE/bin/github-ref"
  run pr-diff '#7'
  check "$RC|$(printf '%s\n' "$ERR" | head -n 1)" "$([ "${case%%|*}" = 2 ] && echo 2 || echo 1)|${case#*|}" \
    "reference: a second parse exiting ${case%%|*} is reported through the catalogue"
  check "$(calls)" "" "reference: a second parse exiting ${case%%|*} makes no gh call"
done

new_case ref-repo
echo acme/r >"$CASE/cur-repo"
echo ghe.example.com >"$CASE/host"
run pr-diff 'r2#7'
check "$RC" "0" "reference repo#N: exit 0"
check "$(calls)" "$REPO_VIEW
pr diff 7 --repo ghe.example.com/acme/r2" "reference repo#N: under the current repository's owner, on its host"

new_case ref-owner-repo
echo ghe.example.com >"$CASE/host"
run pr-diff 'o2/r2#7'
check "$(calls)" "$REPO_VIEW
pr diff 7 --repo ghe.example.com/o2/r2" "reference owner/repo#N: that repository, on the current repository's host"

new_case ref-origin-not-default
echo up/stream >"$CASE/cur-repo"
touch "$CASE/resolve-url"
run pr-diff 'r2#7'
check "$(calls)" "$REPO_VIEW
pr diff 7 --repo github.com/o/r2" "reference repo#N: under origin's owner when gh's default repository is another"

new_case ref-host-owner-repo
run pr-diff 'ghe.example.com/o2/r2#7'
check "$(calls)" "pr diff 7 --repo ghe.example.com/o2/r2" "reference host/owner/repo#N: that repository on that host, with no lookup"

new_case ref-url
run pr-diff 'https://ghe.example.com/o2/r2/pull/7'
check "$(calls)" "pr diff 7 --repo ghe.example.com/o2/r2" "reference PR URL: the same as host/owner/repo#N"

new_case ref-url-slash
run pr-diff 'https://ghe.example.com/o2/r2/pull/7/'
check "$(calls)" "pr diff 7 --repo ghe.example.com/o2/r2" "reference PR URL: a trailing / is ignored"

# At most one / between a repository and its #, the URL form's own trailing
# / counting as that one.
for ref in 'ghe.example.com/o2/r2/#7' 'https://ghe.example.com/o2/r2/#7'; do
  new_case "ref-slash-$(printf '%s' "$ref" | tr -c 'A-Za-z0-9' '_')"
  run pr-diff "$ref"
  check "$(calls)" "pr diff 7 --repo ghe.example.com/o2/r2" "reference \`$ref\`: one / before the # is ignored"
done
for bad in 'ghe.example.com/o2/r2//#7' 'https://ghe.example.com/o2/r2//#7' 'https://ghe.example.com/o2/r2/pull/7//' \
  'o2/r2//#7'; do
  new_case "ref-slashes-$(printf '%s' "$bad" | tr -c 'A-Za-z0-9' '_')"
  run pr-diff "$bad"
  check "$RC:$(calls)" "2:" "reference \`$bad\`: two / are a usage error that calls no gh"
done

new_case ref-issue-url
run pr-diff 'https://ghe.example.com/o2/r2/issues/7'
check "$RC" "2" "reference issue URL: a usage error"
check_contains "$ERR" "pr-diff: \`https://ghe.example.com/o2/r2/issues/7\` is not a PR. Pass N, #N, repo#N, owner/repo#N, host/owner/repo#N, or https://host/owner/repo/pull/N." \
  "reference issue URL: the usage error names the accepted forms"
check "$(calls)" "" "reference issue URL: calls no gh"

new_case ref-dash-repo
run pr-diff 'ghe.example.com/o2/-r#7'
check "$(calls)" "pr diff 7 --repo ghe.example.com/o2/-r" "reference: a repository name may start with -"

new_case ref-dash-lone-repo
echo acme/r >"$CASE/cur-repo"
echo ghe.example.com >"$CASE/host"
run pr-diff '-r#7'
check "$(calls)" "$REPO_VIEW
pr diff 7 --repo ghe.example.com/acme/-r" "reference: a lone repository name may start with -"

new_case ref-long-parts
run pr-diff 'h-1.hhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhh.com/ooooooooooooooooooooooooooooooooooooooo/rrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrr#7'
check "$(calls)" "pr diff 7 --repo h-1.hhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhh.com/ooooooooooooooooooooooooooooooooooooooo/rrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrr" "reference: a 63-character host label, a 39-character owner and a 100-character repository name"

for bad in 'h/o/r/x#7' 'o/r#' '-o/r#7' '-h/o/r#7' 'h-/o/r#7' 'h..x/o/r#7' 'h_x/o/r#7' 'o--p/r#7' 'o_p_q/r#7' 'o-_p/r#7' 'o/..#7' 'o.p/r#7' 'oooooooooooooooooooooooooooooooooooooooo/r#7' 'o/rrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrr#7' 'hhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhh.x/o/r#7' 'o/r+s#7' 'https://-h/o/r/pull/7' 'https://h/-o/r/pull/7' 'o//r#7' '/r#7' 'o r#7' 'o/r#7x' '##7' 'http://h/o/r/pull/7' 'https://h/o/pull/7'; do
  new_case "ref-malformed-$(printf '%s' "$bad" | tr -c 'A-Za-z0-9' '_')"
  run pr-diff "$bad"
  check "$RC:$(calls)" "2:" "reference \`$bad\`: a usage error that calls no gh"
done

new_case view-json
run pr-view 7 --json reviews --jq '.reviews | length'
check "$(calls)" "$REPO_VIEW
pr view 7 --json reviews --jq .reviews | length --repo github.com/o/r" "pr-view: --json and --jq pass through to gh"

new_case view-json-only
run pr-view 7 --json headRefName
check "$(calls)" "$REPO_VIEW
pr view 7 --json headRefName --repo github.com/o/r" "pr-view: --json alone passes through with no --jq"

new_case view-jq-alone
run pr-view 7 --jq .body
check "$RC" "2" "pr-view: --jq without --json is a usage error"
check "$(calls)" "" "pr-view: a usage error calls no gh"

new_case view-bad-pr
run pr-view seven
check "$RC" "2" "pr-view: a non-numeric PR is a usage error"
check_contains "$ERR" "pr-view: \`seven\` is not a PR." "pr-view: the usage error names the bad value"

new_case view-gh-fails
echo "pr view" >"$CASE/fail"
run pr-view 7
check "$RC" "1" "pr-view: a failed gh call exits 1"
check_contains "$ERR" "stub gh: pr view refused" "pr-view: gh's own stderr passes through"
check_contains "$ERR" "pr-view: gh pr view failed (exit 1)" "pr-view: the catalogue line names the failed call"

# --- pr-list -------------------------------------------------------------
new_case list
run pr-list --head issue-9-x --state merged
check "$RC" "0" "pr-list: exit 0"
check "$(calls)" "$REPO_VIEW
pr list --head issue-9-x --state merged --repo github.com/o/r --json number,title,state,headRefName,baseRefName,mergedAt,closedAt,url" \
  "pr-list: lists by head and state with the fixed field list, in origin's repository"
check "$OUT" "[]" "pr-list: prints gh's JSON array"

new_case list-default
run pr-list --head b
check "$(calls)" "$REPO_VIEW
pr list --head b --state open --repo github.com/o/r --json number,title,state,headRefName,baseRefName,mergedAt,closedAt,url" \
  "pr-list: the state defaults to open"

new_case list-bad-state
run pr-list --head b --state gone
check "$RC" "2" "pr-list: an unknown state is a usage error"

new_case list-no-head
run pr-list
check "$RC" "2" "pr-list: a missing --head is a usage error"

# --- pr-diff -------------------------------------------------------------
new_case diff
run pr-diff 7
check "$(calls)" "$REPO_VIEW
pr diff 7 --repo github.com/o/r" "pr-diff: calls gh pr diff"
check "$OUT" "diff --git a/x b/x" "pr-diff: prints the diff verbatim"

new_case diff-fails
echo "pr diff" >"$CASE/fail"
run pr-diff 7
check "$RC" "1" "pr-diff: a failed gh call exits 1"
check_contains "$ERR" "stub gh: pr diff refused" "pr-diff: gh's error passes through verbatim"

# --- pr-files ------------------------------------------------------------
new_case files
echo 250 >"$CASE/files-count"
run pr-files 7
check "$RC" "0" "pr-files: exit 0"
check_contains "$(calls)" "api --hostname github.com graphql --paginate -f owner=o -f repo=r -F pr=7 -f query=" \
  "pr-files: pages the GraphQL files connection of the current repository's PR, on its host"
check "$(printf '%s\n' "$OUT" | wc -l | tr -d ' ')" "250" "pr-files: prints every file of a PR with more than 100"
check "$(printf '%s\n' "$OUT" | head -n 1)" "$(printf 'MODIFIED\t0\t1\tdir/f0.txt')" \
  "pr-files: one changeType, additions, deletions and path line per file, tab-separated"
check "$(printf '%s\n' "$OUT" | tail -n 1)" "$(printf 'MODIFIED\t249\t1\tdir/f249.txt')" \
  "pr-files: the last page's last file is there"

new_case files-other-repo
echo 3 >"$CASE/files-count"
echo ghe.example.com >"$CASE/api-host"
run pr-files 'ghe.example.com/o2/r2#7'
check "$RC" "0" "pr-files: exit 0 for a PR in another repository"
check_contains "$(calls)" "api --hostname ghe.example.com graphql --paginate -f owner=o2 -f repo=r2 -F pr=7" \
  "pr-files: asks the host, owner and repository the reference names"
check "$(printf '%s\n' "$OUT" | wc -l | tr -d ' ')" "3" "pr-files: prints that PR's files"

new_case files-fails
echo "api --hostname" >"$CASE/fail"
run pr-files 7
check "$RC" "1" "pr-files: a failed gh call exits 1"
check_contains "$ERR" "pr-files: gh api graphql failed (exit 1)" "pr-files: the catalogue line names the failed call"

new_case files-two-prs
run pr-files 7 8
check "$RC:$(calls)" "2:" "pr-files: more than one PR is a usage error that calls no gh"

# --- the ERR trap ---------------------------------------------------------
# A command a verb does not handle exits 1 with the catalogue line naming
# it, never with the command's own status -- wherever it fails.
cat >"$SANDBOX/trap-fixture" <<FIXTURE
#!/usr/bin/env bash
set -euo pipefail
. "$BIN/lib/github-prs-common.sh"
fails() { sh -c 'exit 7'; echo "the function went on"; }
case "\$1" in
  top) sh -c 'exit 7' ;;
  function) fails ;;
  substitution) out=\$(echo before; sh -c 'exit 7'; echo after) ;;
  function-in-substitution) out=\$(fails) || exit \$? ;;
esac
echo "the script went on"
FIXTURE
for where in top function substitution function-in-substitution; do
  new_case "trap-$where"
  OUT=$(/bin/bash "$SANDBOX/trap-fixture" "$where" 2>"$CASE/stderr")
  RC=$?
  ERR=$(cat "$CASE/stderr")
  check "$RC" "1" "ERR trap, failure $where: exits 1, not the command's 7"
  check_contains "$ERR" "trap-fixture: \`sh -c 'exit 7'\` failed (exit 7)" \
    "ERR trap, failure $where: the catalogue line names the failed command and its status"
  check "$OUT" "" "ERR trap, failure $where: nothing after the failure runs"
done

# --- pr-closing-issues ---------------------------------------------------
new_case closing
printf 'Summary\n\nCloses #3\n' >"$CASE/body"
run pr-closing-issues 7
check "$RC" "0" "pr-closing-issues: exit 0"
check "$(calls)" "$REPO_VIEW
auth token --hostname github.com
curl https://api.github.com/repos/o/r/pulls/7" \
  "pr-closing-issues: reads the body of origin's PR, looking the repository up once"
check "$OUT" "PR #7 closes issues 3" "pr-closing-issues: reports the set"

# closing_case <name> <body> <expected stdout> -- run pr-closing-issues
# on PR 7 of the checkout's repository, github.com/o/r, with <body>.
closing_case() {
  new_case "closing-$1"
  printf '%s\n' "$2" >"$CASE/body"
  run pr-closing-issues 7
  check "$OUT" "$3" "pr-closing-issues: $1"
}

closing_case "#N" 'Closes #3' "PR #7 closes issues 3"
closing_case "repo#N" 'Fixes r#4' "PR #7 closes issues 4"
closing_case "owner/repo#N" 'Resolves o/r#5' "PR #7 closes issues 5"
closing_case "host/owner/repo#N" 'closed github.com/o/r#6' "PR #7 closes issues 6"
closing_case "an issue URL" 'Closes https://github.com/o/r/issues/8' "PR #7 closes issues 8"
closing_case "any case, a colon, one keyword per reference" \
  "$(printf 'FIXES: #9\nresolve O/R#10 and Closed #11\nCloses #12, #13')" "PR #7 closes issues 9, 10, 11, 12"
closing_case "an issue closed twice is reported once, in ascending order" \
  "$(printf 'Closes #21\nCloses #3\nCloses #21')" "PR #7 closes issues 3, 21"
closing_case "a bare N closes nothing" 'Closes 14' "PR #7 closes no issues"
closing_case "GH-N closes nothing" 'Closes GH-15' "PR #7 closes no issues"
closing_case "a word between keyword and reference closes nothing" \
  'Closes Dependabot alert #16' "PR #7 closes no issues"
closing_case "a reference naming another repository closes nothing" \
  "$(printf 'Closes x/r#17\nCloses https://github.com/o/x/issues/18\nCloses ghe.example.com/o/r#19')" \
  "PR #7 closes no issues"
closing_case "a keyword inside a word, or with no space before the reference, closes nothing" \
  "$(printf 'prefix #20\nfix_bug.py\ncloses:#22\nReferences: #23')" "PR #7 closes no issues"
closing_case "a reference running into a word closes nothing" 'Closes #24abc' "PR #7 closes no issues"
closing_case "a reference ends where a word would" \
  "$(printf 'Closes #25.\nFixes o/r#26, then\nResolves https://github.com/o/r/issues/27/x\n(closes #28)')" \
  "PR #7 closes issues 25, 26, 27, 28"
closing_case "every issue form github-ref takes counts" \
  "$(printf 'Closes o/r/#29\nCloses https://github.com/o/r#30\nCloses https://github.com/o/r/issues/31/')" \
  "PR #7 closes issues 29, 30, 31"
closing_case "a reference github-ref refuses closes nothing" \
  "$(printf 'Closes o/r//#32\nCloses https://github.com/o/r/pull/33\nCloses o/r+s#34\nCloses -o/r#35')" \
  "PR #7 closes no issues"

new_case closing-other-repo
printf 'Closes #3\nCloses o2/r2#4\nCloses o/r#5\n' >"$CASE/body"
run pr-closing-issues 'o2/r2#7'
check "$OUT" "PR github.com/o2/r2#7 closes issues 3, 4" \
  "pr-closing-issues: a PR in another repository closes that repository's issues"

new_case closing-lookup-fails
printf 'Closes o/r#5\n' >"$CASE/body"
echo "repo view" >"$CASE/fail"
run pr-closing-issues 7
check "$RC" "1" "pr-closing-issues: a failed repository lookup exits 1"
check "$(printf '%s\n' "$ERR" | grep -c '^pr-closing-issues: ')" "1" \
  "pr-closing-issues: a failed repository lookup leaves exactly one catalogue line"
check "$ERR" "stub gh: repo view refused
pr-closing-issues: could not resolve the current repository from the checkout's \`origin\` remote (github-ref origin exit 3)" \
  "pr-closing-issues: a failed repository lookup leaves gh's error above the line naming the lookup"

# A sort that fails with a status of its own: the verb exits with the
# generic failure, not sort's 7.
new_case closing-sort-fails
printf 'Closes #3\n' >"$CASE/body"
mkdir -p "$CASE/bin"
cat >"$CASE/bin/sort" <<'STUB'
#!/usr/bin/env bash
cat >/dev/null
echo "stub sort: refused" >&2
exit 7
STUB
chmod +x "$CASE/bin/sort"
run pr-closing-issues 7
check "$RC" "1" "pr-closing-issues: a failed sort exits 1, not sort's 7"

# --- pr-ready / pr-draft -------------------------------------------------
new_case ready
echo true >"$CASE/draft"
run pr-ready 7
check "$RC" "0" "pr-ready: exit 0 when the flip lands"
check "$(call_line 2)" "pr ready 7 --repo github.com/o/r" "pr-ready: calls gh pr ready"
check "$(call_line 3)" "pr view 7 --json isDraft --jq .isDraft --repo github.com/o/r" "pr-ready: re-reads isDraft"
check "$OUT" "PR #7 is ready for review" "pr-ready: reports the flip"

new_case ready-noop
echo true >"$CASE/draft"
touch "$CASE/noop"
run pr-ready 7
check "$RC" "3" "pr-ready: exit 3 when the re-read is still a draft"
check "$ERR" "pr-ready: PR #7: the ready flip did not land: the re-read still reports isDraft true" \
  "pr-ready: the not-landed message"

new_case ready-other-repo
echo true >"$CASE/draft"
run pr-ready 'o2/r2#7'
check "$RC" "0" "pr-ready: exit 0 for a PR in another repository"
check "$(call_line 2)" "pr ready 7 --repo github.com/o2/r2" "pr-ready: flips the PR in the repository the reference names"
check "$(call_line 3)" "pr view 7 --json isDraft --jq .isDraft --repo github.com/o2/r2" "pr-ready: re-reads it there"
check "$OUT" "PR github.com/o2/r2#7 is ready for review" "pr-ready: names the PR by its reference"

new_case draft
echo false >"$CASE/draft"
run pr-draft 7
check "$RC" "0" "pr-draft: exit 0 when the flip lands"
check "$(call_line 2)" "pr ready 7 --undo --repo github.com/o/r" "pr-draft: calls gh pr ready --undo"
check "$(call_line 3)" "pr view 7 --json isDraft --jq .isDraft --repo github.com/o/r" "pr-draft: re-reads isDraft"
check "$OUT" "PR #7 is now a draft" "pr-draft: reports the flip"
check "$([ -f "$CASE/sleeps" ] && echo waited)" "" "pr-draft: a flip that lands at once waits for nothing"

new_case draft-retry-flip
echo false >"$CASE/draft"
echo "pr ready" >"$CASE/fail"
echo 1 >"$CASE/fail-left"
run pr-draft 7
check "$RC" "0" "pr-draft: exit 0 when a failed flip lands on its retry"
check "$(tr '\n' ' ' <"$CASE/sleeps")" "10 " "pr-draft: waits 10 s before the retry"
check "$(calls | grep -c '^pr ready')" "2" "pr-draft: flips twice"
check "$OUT" "PR #7 is now a draft" "pr-draft: one stdout line after a retry"
check "$ERR" "" "pr-draft: a failure a retry recovered from prints nothing"

new_case draft-retry-read
echo false >"$CASE/draft"
echo "pr view" >"$CASE/fail"
echo 2 >"$CASE/fail-left"
run pr-draft 7
check "$RC" "0" "pr-draft: exit 0 when the re-read succeeds on the third attempt"
check "$(tr '\n' ' ' <"$CASE/sleeps")" "10 30 " "pr-draft: waits 10 s, then 30 s"
check "$OUT" "PR #7 is now a draft" "pr-draft: one stdout line after two retries"

new_case draft-noop
echo false >"$CASE/draft"
touch "$CASE/noop"
run pr-draft 7
check "$RC" "3" "pr-draft: exit 3 when the re-read is not a draft after every retry"
check "$(tr '\n' ' ' <"$CASE/sleeps")" "10 30 " "pr-draft: a flip that never lands waits 10 s, then 30 s"
check "$(calls | grep -c '^pr ready')" "3" "pr-draft: gives up after three flips"
check "$ERR" "pr-draft: PR #7: the draft flip did not land: the re-read still reports isDraft false" \
  "pr-draft: the not-landed message, once"
check "$OUT" "" "pr-draft: no stdout when the flip never lands"

new_case draft-fail
echo false >"$CASE/draft"
echo "pr ready" >"$CASE/fail"
run pr-draft 7
check "$RC" "1" "pr-draft: exit 1 when the gh call fails on every attempt"
check "$(tr '\n' ' ' <"$CASE/sleeps")" "10 30 " "pr-draft: a failing gh call waits 10 s, then 30 s"
check "$ERR" "stub gh: pr ready refused
pr-draft: gh pr ready failed (exit 1)" "pr-draft: the last failure's message, once"

# --- pr-update -----------------------------------------------------------
printf '%s\n' "New body with \`ticks\` and \$dollar" >"$SANDBOX/new-body.md"
new_case update
echo "old" >"$CASE/body"
run pr-update 7 --body-file "$SANDBOX/new-body.md"
check "$RC" "0" "pr-update: exit 0 when the body lands"
check "$(call_line 2)" "pr edit 7 --body-file $SANDBOX/new-body.md --repo github.com/o/r" "pr-update: edits the body by path"
check "$(call_line 3)" "auth token --hostname github.com" "pr-update: takes the token for the repository's host"
check "$(call_line 4)" "curl https://api.github.com/repos/o/r/pulls/7" \
  "pr-update: re-reads the body through curl, from the repository's REST API"
check "$(calls | grep -c '^pr view')" "0" "pr-update: no body read goes through gh"

new_case update-noop
echo "old" >"$CASE/body"
touch "$CASE/noop"
run pr-update 7 --body-file "$SANDBOX/new-body.md"
check "$RC" "3" "pr-update: exit 3 when the body did not change"
check "$ERR" "pr-update: PR #7: the body edit did not land: the re-read body differs from $SANDBOX/new-body.md" \
  "pr-update: the not-landed message"

# A body holding literal \u00XX escapes, which every gh read rewrites:
# each verb below must compare against the stored text, read through curl.
printf '%s\n' 'got "a\u0001b" for \u001f and \u007f' >"$SANDBOX/escape-body.md"
new_case gh-caret-rewrite
cp "$SANDBOX/escape-body.md" "$CASE/body"
run pr-view 7 --json body --jq .body
check "$OUT" 'got "a\^Ab" for \^_ and \u007f' \
  "stub gh: a read through gh comes back with its \\u00XX escapes in caret notation"

new_case update-escapes
echo "old" >"$CASE/body"
run pr-update 7 --body-file "$SANDBOX/escape-body.md"
check "$RC" "0" "pr-update: exit 0 when a body holding \\u00XX escapes lands"
check "$(cat "$CASE/body")" "$(cat "$SANDBOX/escape-body.md")" "pr-update: the escapes are stored as written"

new_case update-curl-fails
touch "$CASE/curl-fail"
run pr-update 7 --body-file "$SANDBOX/new-body.md"
check "$RC" "1" "pr-update: a failed curl read exits 1"
check "$ERR" "$(printf '%s\n%s' "curl: (22) The requested URL returned error: 404" \
  "pr-update: curl https://api.github.com/repos/o/r/pulls/7 failed (exit 22)")" \
  "pr-update: curl's own error, then the catalogue line naming the URL"

new_case update-curl-empty
touch "$CASE/curl-empty"
run pr-update 7 --body-file "$SANDBOX/new-body.md"
check "$RC" "1" "pr-update: an empty curl response exits 1"
check "$ERR" "pr-update: curl https://api.github.com/repos/o/r/pulls/7 returned no JSON object" \
  "pr-update: an empty curl response is a failed read, not a body that did not land"

new_case comment-curl-empty
touch "$CASE/curl-empty"
printf '' >"$SANDBOX/empty-body.md"
run pr-comment 7 --body-file "$SANDBOX/empty-body.md"
check "$RC" "1" "pr-comment: an empty curl response fails the read even for an empty body"

new_case update-missing-file
run pr-update 7 --body-file "$SANDBOX/absent.md"
check "$RC" "2" "pr-update: a missing body file is a usage error"
check "$(calls)" "" "pr-update: a usage error calls no gh"

# --- pr-comment ----------------------------------------------------------
new_case comment
run pr-comment 7 --body-file "$SANDBOX/new-body.md"
check "$RC" "0" "pr-comment: exit 0 when the comment lands"
check "$(call_line 1)" "$REPO_VIEW" "pr-comment: resolves the repository's host first"
check "$(call_line 2)" "pr comment 7 --body-file $SANDBOX/new-body.md --repo github.com/o/r" "pr-comment: posts by path"
check "$(call_line 3)" "auth token --hostname github.com" "pr-comment: takes the token for the repository's host"
check "$(call_line 4)" "curl https://api.github.com/repos/o/r/issues/comments/555" \
  "pr-comment: re-reads the comment by the id gh reported, through curl, on the repository's host"
check "$(calls | grep -c '^api')" "0" "pr-comment: no body read goes through gh"
check "$OUT" "https://github.com/o/r/pull/7#issuecomment-555" "pr-comment: prints the comment URL"

new_case comment-ghe
echo ghe.example.com >"$CASE/host"
run pr-comment 7 --body-file "$SANDBOX/new-body.md"
check "$RC" "0" "pr-comment: exit 0 in a GitHub Enterprise checkout"
check "$(call_line 3)" "auth token --hostname ghe.example.com" "pr-comment: takes the token for the checkout's host"
check "$(call_line 4)" "curl https://ghe.example.com/api/v3/repos/o/r/issues/comments/555" \
  "pr-comment: the re-read goes to the checkout's host's REST API"

new_case comment-other-host
echo ghe.example.com >"$CASE/api-host"
run pr-comment 'ghe.example.com/o2/r2#7' --body-file "$SANDBOX/new-body.md"
check "$RC" "0" "pr-comment: exit 0 for a PR on another host"
check "$(call_line 1)" "pr comment 7 --body-file $SANDBOX/new-body.md --repo ghe.example.com/o2/r2" \
  "pr-comment: posts to the repository the reference names"
check "$(call_line 2)" "auth token --hostname ghe.example.com" "pr-comment: takes the token for the reference's host"
check "$(call_line 3)" "curl https://ghe.example.com/api/v3/repos/o2/r2/issues/comments/555" \
  "pr-comment: the re-read goes to the reference's host and repository, not the checkout's"
check "$(calls | grep -c '^repo view')" "0" "pr-comment: a reference with a host needs no repository lookup"

new_case comment-noop
touch "$CASE/noop"
run pr-comment 7 --body-file "$SANDBOX/new-body.md"
check "$RC" "3" "pr-comment: exit 3 when the posted body differs"
check "$ERR" "pr-comment: PR #7: the comment did not land: comment 555's body differs from $SANDBOX/new-body.md" \
  "pr-comment: the not-landed message"

new_case comment-escapes
run pr-comment 7 --body-file "$SANDBOX/escape-body.md"
check "$RC" "0" "pr-comment: exit 0 when a comment holding \\u00XX escapes lands"

new_case comment-escapes-noop
touch "$CASE/noop"
run pr-comment 7 --body-file "$SANDBOX/escape-body.md"
check "$RC" "3" "pr-comment: exit 3 when a comment holding \\u00XX escapes lands as other text"

new_case comment-no-id
echo "https://github.com/o/r/pull/7" >"$CASE/comment-url"
run pr-comment 7 --body-file "$SANDBOX/new-body.md"
check "$RC" "3" "pr-comment: exit 3 when gh's URL names no comment id"
check "$ERR" "pr-comment: PR #7: the comment did not land: gh reported \`https://github.com/o/r/pull/7\`, which names no comment id" \
  "pr-comment: the no-comment-id message"
check "$(calls | grep -c '^api')" "0" "pr-comment: a URL with no comment id is not re-read"

# --- pr-link-issue -------------------------------------------------------
new_case link
printf 'Summary\n\nCloses #3\n' >"$CASE/body"
run pr-link-issue 7 '#4' 5
check "$RC" "0" "pr-link-issue: exit 0 when the lines land"
check "$(call_line 3)" "curl https://api.github.com/repos/o/r/pulls/7" \
  "pr-link-issue: reads the existing body through curl"
check "$(call_line 4)" "pr edit 7 --body-file - --repo github.com/o/r" "pr-link-issue: writes the body through stdin"
check "$(cat "$CASE/stdin")" "$(printf 'Summary\n\nCloses #3\n\nCloses #4\nCloses #5')" \
  "pr-link-issue: keeps the body and appends one line per issue after a blank line"
check "$(call_line 6)" "curl https://api.github.com/repos/o/r/pulls/7" "pr-link-issue: re-reads the body through curl"
check "$(calls | grep -c '^pr view')" "0" "pr-link-issue: no body read goes through gh"
check "$OUT" "PR #7: appended Closes #4, Closes #5" "pr-link-issue: reports what it appended"

new_case link-empty
run pr-link-issue 7 4
check "$(cat "$CASE/stdin")" "Closes #4" "pr-link-issue: an empty body gets the lines alone"

new_case link-all-linked
printf 'Summary\n\nCloses #3\nFixes o/r#4\n' >"$CASE/body"
run pr-link-issue 7 4 3
check "$RC" "0" "pr-link-issue: exit 0 when the body already closes every issue"
check "$(calls | grep -c '^pr edit')" "0" "pr-link-issue: a body already closing every issue is not written"
check "$OUT" "PR #7 already closes 4, 3" "pr-link-issue: reports the issues already closed"

new_case link-some-linked
printf 'Summary\n\nCloses #3\n' >"$CASE/body"
run pr-link-issue 7 3 4 4
check "$RC" "0" "pr-link-issue: exit 0 when the missing lines land"
check "$(cat "$CASE/stdin")" "$(printf 'Summary\n\nCloses #3\n\nCloses #4')" \
  "pr-link-issue: appends only the issues the body does not close, once each"
check "$OUT" "PR #7 already closes 3; appended Closes #4" \
  "pr-link-issue: names both the issues already closed and the lines appended"

new_case link-twice
echo "Summary" >"$CASE/body"
run pr-link-issue 7 3 4
run pr-link-issue 7 3 4
check "$(calls | grep -c '^pr edit')" "1" "pr-link-issue: a second run writes nothing"
check "$(cat "$CASE/body")" "$(printf 'Summary\n\nCloses #3\nCloses #4')" \
  "pr-link-issue: two runs leave one closing line per issue"
check "$OUT" "PR #7 already closes 3, 4" "pr-link-issue: the second run reports the issues already closed"

new_case link-escapes
cp "$SANDBOX/escape-body.md" "$CASE/body"
run pr-link-issue 7 4
check "$RC" "0" "pr-link-issue: exit 0 when the lines land on a body holding \\u00XX escapes"
check "$(cat "$CASE/body")" "$(printf '%s\n\nCloses #4' "$(cat "$SANDBOX/escape-body.md")")" \
  "pr-link-issue: the existing body's escapes survive the rewrite as stored"

new_case link-noop
echo "Summary" >"$CASE/body"
touch "$CASE/noop"
run pr-link-issue 7 4
check "$RC" "3" "pr-link-issue: exit 3 when the body did not change"
check "$ERR" "pr-link-issue: PR #7: the closing lines did not land: the re-read body is not the body written" \
  "pr-link-issue: the not-landed message"

# --- pr-create -----------------------------------------------------------
printf 'Summary of the change\n' >"$SANDBOX/summary.md"
new_case create
run pr-create --head issue-3-4-x --title "Add a thing" --body-file "$SANDBOX/summary.md" 3 '#4'
check "$RC" "0" "pr-create: exit 0 when the draft lands"
check "$(call_line 1)" "$REPO_VIEW" "pr-create: resolves origin's repository first"
check "$(call_line 2)" "pr create --draft --base integ --head issue-3-4-x --title Add a thing --body-file - --repo github.com/o/r" \
  "pr-create: opens a draft against the configured base, in origin's repository"
check "$(cat "$CASE/stdin")" "$(printf 'Summary of the change\n\nCloses #3\nCloses #4')" \
  "pr-create: the body ends with one closing line per issue, using the configured prefix"
check "$(call_line 3)" "pr view 7 --json isDraft,baseRefName,headRefName --jq \"\\(.isDraft) \\(.baseRefName) \\(.headRefName)\" --repo github.com/o/r" \
  "pr-create: re-reads draft, base and head"
check "$(call_line 5)" "curl https://api.github.com/repos/o/r/pulls/7" "pr-create: re-reads the body through curl"
check "$(calls | grep -c '^pr view 7 --json body')" "0" "pr-create: no body read goes through gh"
check "$OUT" "https://github.com/o/r/pull/7" "pr-create: prints the PR URL"

new_case create-mismatch
echo main >"$CASE/base-override"
run pr-create --head issue-3-4-x --title T --body-file "$SANDBOX/summary.md" 3
check "$RC" "3" "pr-create: exit 3 when the PR is not on the configured base"
check "$ERR" "pr-create: PR #7: the draft PR did not land: the re-read reports isDraft, base and head as \`true main issue-3-4-x\`, not \`true integ issue-3-4-x\`" \
  "pr-create: the wrong-base message"

new_case create-not-draft
touch "$CASE/noop"
run pr-create --head b --title T --body-file "$SANDBOX/summary.md" 3
check "$RC" "3" "pr-create: exit 3 when the PR is not a draft"
check "$ERR" "pr-create: PR #7: the draft PR did not land: the re-read reports isDraft, base and head as \`false integ b\`, not \`true integ b\`" \
  "pr-create: the not-draft message"

new_case create-wrong-body
echo "Other text" >"$CASE/body-override"
run pr-create --head b --title T --body-file "$SANDBOX/summary.md" 3
check "$RC" "3" "pr-create: exit 3 when the PR carries another body"
check "$ERR" "pr-create: PR #7: the PR body did not land: the re-read body is not the body written" \
  "pr-create: the wrong-body message"

new_case create-escapes
run pr-create --head b --title T --body-file "$SANDBOX/escape-body.md" 3
check "$RC" "0" "pr-create: exit 0 when a body holding \\u00XX escapes lands"

new_case create-escapes-wrong-body
printf '%s\n' 'got "a\u0001c"' >"$CASE/body-override"
run pr-create --head b --title T --body-file "$SANDBOX/escape-body.md" 3
check "$RC" "3" "pr-create: exit 3 when a body holding \\u00XX escapes lands as other text"

new_case create-no-pr-in-url
echo "https://github.com/o/r/pulls" >"$CASE/create-url"
run pr-create --head b --title T --body-file "$SANDBOX/summary.md" 3
check "$RC" "3" "pr-create: exit 3 when gh's URL names no PR number"
check "$ERR" "pr-create: gh pr create reported \`https://github.com/o/r/pulls\`, which names no PR number" \
  "pr-create: the no-PR-number message"
check "$(calls | grep -c '^pr view')" "0" "pr-create: a URL with no PR number is not re-read"

new_case create-no-issue
run pr-create --head b --title T --body-file "$SANDBOX/summary.md"
check "$RC" "2" "pr-create: no issue number is a usage error"

new_case create-comma-list
run pr-create --head b --title T --body-file "$SANDBOX/summary.md" 3, 4
check "$RC" "2" "pr-create: a comma-separated issue list is a usage error"
check_contains "$ERR" "\`3,\` is not an issue number" "pr-create: the comma-carrying token is named"
check "$(calls | grep -c '^pr create')" "0" "pr-create: a comma-separated list creates nothing"

new_case link-comma-list
run pr-link-issue 7 3, 4
check "$RC" "2" "pr-link-issue: a comma-separated issue list is a usage error"
check_contains "$ERR" "\`3,\` is not an issue number" "pr-link-issue: the comma-carrying token is named"
check "$(calls | grep -c '^pr edit')" "0" "pr-link-issue: a comma-separated list writes nothing"

new_case create-no-config
mv "$REPO/.issues/repo-config.md" "$SANDBOX/repo-config.md"
run pr-create --head b --title T --body-file "$SANDBOX/summary.md" 3
mv "$SANDBOX/repo-config.md" "$REPO/.issues/repo-config.md"
check "$RC" "4" "pr-create: a missing repo-config exits 4"
check "$ERR" "pr-create: This repo has no \`.issues/repo-config.md\`. Run \`/repo-config\` to create one." \
  "pr-create: the missing-config message"
check "$(calls)" "" "pr-create: a missing repo-config opens no PR"

new_case create-blank-lead
mv "$REPO/.issues/repo-config.md" "$SANDBOX/repo-config.md"
{
  printf '\n  \n'
  cat "$SANDBOX/repo-config.md"
} >"$REPO/.issues/repo-config.md"
run pr-create --head b --title T --body-file "$SANDBOX/summary.md" 3
mv "$SANDBOX/repo-config.md" "$REPO/.issues/repo-config.md"
check "$RC" "0" "pr-create: blank lines before the opening --- still open the front matter"
check "$(call_line 2)" "pr create --draft --base integ --head b --title T --body-file - --repo github.com/o/r" \
  "pr-create: reads the base from front matter behind blank lines"

new_case create-no-front-matter
mv "$REPO/.issues/repo-config.md" "$SANDBOX/repo-config.md"
{
  printf 'Preamble\n'
  cat "$SANDBOX/repo-config.md"
} >"$REPO/.issues/repo-config.md"
run pr-create --head b --title T --body-file "$SANDBOX/summary.md" 3
mv "$SANDBOX/repo-config.md" "$REPO/.issues/repo-config.md"
check "$RC" "4" "pr-create: a first non-blank line other than --- leaves no front matter"
check "$(calls)" "" "pr-create: a repo-config with no front matter opens no PR"

# --- pr-review-submit ----------------------------------------------------
new_case review-approve
run pr-review-submit 7 --verdict approve "Looks good"
check "$RC" "0" "pr-review-submit: exit 0 when the review lands"
check "$(call_line 3)" "pr review 7 --approve --body-file - --repo github.com/o/r" "pr-review-submit: approve posts with --approve"
check "$(grep -c '^pr review' "$CASE/calls")" "1" "pr-review-submit: a review GitHub accepts posts once"
check "$(cat "$CASE/stdin")" "$(printf 'APPROVED\n\nLooks good')" "pr-review-submit: the body opens with the verdict word"
check "$OUT" "PR #7: verdict approve, review state approved, body inline" \
  "pr-review-submit: reports the state created and the body form"
check "$(grep '^api' "$CASE/calls" | grep -vc '^api --hostname github.com ')" "0" \
  "pr-review-submit: every api call carries the repository's host as --hostname"

new_case review-ghe
echo ghe.example.com >"$CASE/host"
run pr-review-submit 7 --verdict approve "Looks good"
check "$RC" "0" "pr-review-submit: exit 0 in a GitHub Enterprise checkout"
check "$(grep -c '^api --hostname ghe.example.com ' "$CASE/calls")" "3" \
  "pr-review-submit: its three api reads carry the checkout's host as --hostname"
check "$(grep '^api' "$CASE/calls" | grep -vc '^api --hostname ghe.example.com ')" "0" \
  "pr-review-submit: no api call goes to another host"

new_case review-other-repo
echo ghe.example.com >"$CASE/api-host"
run pr-review-submit 'https://ghe.example.com/o2/r2/pull/7' --verdict approve "Looks good"
check "$RC" "0" "pr-review-submit: exit 0 for a PR in another repository"
check "$(call_line 2)" "pr review 7 --approve --body-file - --repo ghe.example.com/o2/r2" \
  "pr-review-submit: the review posts to the repository the reference names"
check "$(grep -c '^api --hostname ghe.example.com .*repos/o2/r2/pulls/7/reviews' "$CASE/calls")" "3" \
  "pr-review-submit: its api reads go to the reference's host and repository"
check "$OUT" "PR ghe.example.com/o2/r2#7: verdict approve, review state approved, body inline" \
  "pr-review-submit: the report names the PR by its reference"

new_case review-self
echo me >"$CASE/author"
printf '%s\n' "Finding with \`ticks\` and \$HOME" >"$SANDBOX/review.md"
run pr-review-submit 7 --verdict request_changes --body-file "$SANDBOX/review.md"
check "$RC" "0" "pr-review-submit: a self-review exits 0"
check "$(call_line 3)" "pr review 7 --request-changes --body-file - --repo github.com/o/r" "pr-review-submit: a self-review first posts its verdict"
check "$(call_line 4)" "pr review 7 --comment --body-file - --repo github.com/o/r" "pr-review-submit: GitHub's refusal reposts with --comment"
check "$ERR" "" "pr-review-submit: the refusal it handled is not reported"
check "$(cat "$CASE/stdin")" "$(printf 'CHANGES_REQUESTED\n\n%s' "Finding with \`ticks\` and \$HOME")" \
  "pr-review-submit: a downgraded review keeps its verdict line, and the file's bytes reach gh"
check "$(cat "$SANDBOX/review.md")" "Finding with \`ticks\` and \$HOME" "pr-review-submit: the caller's file is untouched"
check "$OUT" "PR #7: verdict request_changes, review state commented, body file" \
  "pr-review-submit: a downgraded review reports commented"

new_case review-self-approve
echo me >"$CASE/author"
run pr-review-submit 7 --verdict approve "Looks good"
check "$RC" "0" "pr-review-submit: a self-approval exits 0"
check "$(call_line 4)" "pr review 7 --comment --body-file - --repo github.com/o/r" "pr-review-submit: a refused approval reposts with --comment"
check "$OUT" "PR #7: verdict approve, review state commented, body inline" \
  "pr-review-submit: a refused approval reports commented"

new_case review-post-fails
echo "pr review" >"$CASE/fail"
run pr-review-submit 7 --verdict approve "Looks good"
check "$RC" "1" "pr-review-submit: any other gh failure exits 1"
check "$ERR" "$(printf '%s\n%s' "stub gh: pr review refused" "pr-review-submit: gh pr review failed (exit 1)")" \
  "pr-review-submit: gh's own error, then the catalogue line"
check "$(grep -c '^pr review' "$CASE/calls")" "1" "pr-review-submit: any other gh failure posts no comment"

new_case review-noop
touch "$CASE/noop"
run pr-review-submit 7 --verdict comment "Note"
check "$RC" "3" "pr-review-submit: exit 3 when no new review appears"
check "$ERR" "pr-review-submit: PR #7: the review did not land: no new review is on the PR" \
  "pr-review-submit: the not-landed message"

new_case review-noop-identical
touch "$CASE/noop"
printf '%s\n' '[{"id": 90, "user": {"login": "me"}, "state": "COMMENTED", "body": "COMMENTED\n\nNote"}]' >"$CASE/reviews.json"
run pr-review-submit 7 --verdict comment "Note"
check "$RC" "3" "pr-review-submit: an earlier review with the same body does not pass for the new one"

new_case review-wrong-state
echo APPROVED >"$CASE/review-state"
run pr-review-submit 7 --verdict comment "Note"
check "$RC" "3" "pr-review-submit: exit 3 when the new review carries another state"
check "$ERR" "pr-review-submit: PR #7: the review did not land: review 100 has state APPROVED, not COMMENTED" \
  "pr-review-submit: the wrong-state message"

new_case review-wrong-body
echo "Other text" >"$CASE/review-body"
run pr-review-submit 7 --verdict comment "Note"
check "$RC" "3" "pr-review-submit: exit 3 when the new review carries another body"
check "$ERR" "pr-review-submit: PR #7: the review did not land: review 100's body is not the body written" \
  "pr-review-submit: the wrong-body message"

new_case review-escapes
run pr-review-submit 7 --verdict comment --body-file "$SANDBOX/escape-body.md"
check "$RC" "0" "pr-review-submit: exit 0 when a review body holding \\u00XX escapes lands"
check "$(grep -c '^curl https://api.github.com/repos/o/r/pulls/7/reviews/100$' "$CASE/calls")" "1" \
  "pr-review-submit: the review body is re-read through curl"

new_case review-escapes-wrong-body
printf '%s\n' 'got "a\u0001c"' >"$CASE/review-body"
run pr-review-submit 7 --verdict comment --body-file "$SANDBOX/escape-body.md"
check "$RC" "3" "pr-review-submit: exit 3 when a review body holding \\u00XX escapes lands as other text"

new_case review-no-verdict
run pr-review-submit 7 "body"
check "$RC" "2" "pr-review-submit: no verdict is a usage error"
check_contains "$ERR" "No \`--verdict\` was supplied. Pass exactly one of \`approve\`, \`request_changes\`, or \`comment\`." \
  "pr-review-submit: the no-verdict message"

new_case review-two-verdicts
run pr-review-submit 7 --verdict approve --verdict comment "body"
check "$RC" "2" "pr-review-submit: two verdicts are a usage error"
check_contains "$ERR" "\`--verdict\` was supplied more than once, as \`approve\` and \`comment\`." \
  "pr-review-submit: the two-verdicts message"

new_case review-bad-verdict
run pr-review-submit 7 --verdict lgtm "body"
check_contains "$ERR" "\`lgtm\` is not a verdict. Pass \`approve\`, \`request_changes\`, or \`comment\`." \
  "pr-review-submit: the bad-verdict message"

new_case review-both-bodies
run pr-review-submit 7 --verdict comment "body" --body-file "$SANDBOX/review.md"
check_contains "$ERR" "Both an inline \`<body>\` and \`--body-file <path>\` were supplied. Pass exactly one." \
  "pr-review-submit: the both-bodies message"

new_case review-no-body
run pr-review-submit 7 --verdict comment
check_contains "$ERR" "No review body was supplied. Pass either an inline \`<body>\` or \`--body-file <path>\`." \
  "pr-review-submit: the no-body message"
check "$(calls)" "" "pr-review-submit: a usage error calls no gh"

# --- pr-abandon ----------------------------------------------------------
# Stubs of the issues plugin's scripts, recording each call beside the
# stub gh's. They keep each issue's status and assignees in files, print
# the assignees in the row the real issue-view does, and refuse the
# script a case's `issues-fail` names, with a line on each stream. The
# issue's title and body hold decoy rows. issue-field-options is the real
# one, which reads the checkout's repo-config and calls no gh.
ISSUES_BIN="$(cd "$TEST_DIR/../../issues/bin" && pwd)"
export ISSUES_BIN
cat >"$SANDBOX/bin/issue-view" <<'STUB'
#!/usr/bin/env bash
S=$STUB_DIR
name=${0##*/}
printf '%s %s\n' "$name" "$*" >>"$S/calls"
if [ "$(cat "$S/issues-fail" 2>/dev/null)" = "$name" ]; then
  echo "stub $name: details"
  echo "stub $name: refused" >&2
  exit 5
fi
n=${1#\#}
case "$name" in
  issue-field-options) exec /bin/bash "$ISSUES_BIN/issue-field-options" "$@" ;;
  issue-view)
    printf 'Assignees: a title    (OPEN)\nhttps://github.com/o/r/issues/%s\n\nLabels:     bug\n' "$n"
    printf 'Assignees:  %s\nType:       Bug\n' "$(cat "$S/assignees-$n" 2>/dev/null || echo '(none)')"
    printf '\nParent:     (none)\n\nBody:\nAssignees: decoy\n'
    ;;
  issue-set-status) echo "$2" >"$S/status-$n" ;;
  issue-update) rm "$S/assignees-$n" ;;
esac
STUB
chmod +x "$SANDBOX/bin/issue-view"
for script in issue-field-options issue-set-status issue-update; do
  cp "$SANDBOX/bin/issue-view" "$SANDBOX/bin/$script"
done

# repo_config <options> -- a repo-config whose status slot has <options>,
# a YAML flow list, or that has no status slot when <options> is empty.
repo_config() {
  cat <<'CONFIG'
---
schema-version: 7
source-control: GitHub
issues: GitHub
issue-link-prefix: "#"
default-issue-source-branch: main
default-pr-target-branch: main
issue-branch-naming-prefix: none
---

github-project:
  project-id: PVT_x
  fields:
CONFIG
  if [ -n "$1" ]; then
    printf '    status:\n      kind: single-select\n      id: F\n      options: %s\n' "$1"
  else
    printf '    size:\n      kind: number\n      id: F\n'
  fi
}
# commit_config <options> -- commit repo_config's file, or its removal
# when <options> is `none`, on the branch $RUN_DIR is on.
commit_config() {
  mkdir -p "$RUN_DIR/.issues"
  if [ "$1" = none ]; then
    rm "$RUN_DIR/.issues/repo-config.md"
  else
    repo_config "$1" >"$RUN_DIR/.issues/repo-config.md"
  fi
  git -C "$RUN_DIR" add -A
  git -C "$RUN_DIR" -c user.name=t -c user.email=t@t commit -q -m config
}

# abandon_case <name> [<options>] -- a fresh case, run from a checkout of
# its own on main. The checkout and the remote both hold the PR's head
# branch, `feature`, beside one it prefixes and the default branch. The PR
# closes issues 12 and 34. The committed repo-config is commit_config's.
abandon_case() {
  new_case "abandon-$1"
  printf 'feature\nfeature-two\nmain\n' >"$CASE/branches"
  printf 'Closes #34\nCloses #12\n' >"$CASE/body"
  echo 'In progress' >"$CASE/status-12"
  echo 'In review' >"$CASE/status-34"
  echo 'alice, bob' >"$CASE/assignees-12"
  mkdir "$CASE/repo"
  RUN_DIR=$(cd "$CASE/repo" && pwd -P)
  git -C "$RUN_DIR" init -q -b main
  git -C "$RUN_DIR" remote add origin https://github.com/o/r
  commit_config "${2-[Backlog, In progress, Done]}"
  git -C "$RUN_DIR" branch feature
  git -C "$RUN_DIR" branch feature-two
}
local_branches() { git -C "$RUN_DIR" for-each-ref --format='%(refname:short)' refs/heads | tr '\n' ' '; }

ISSUE_LINES="Reset issue #12: status Backlog, assignees removed
Reset issue #34: status Backlog, assignees removed"

# kind_call <N> -- the call that asks GitHub what number N names.
kind_call() {
  printf '%s\n' "api --hostname github.com graphql -f owner=o -f repo=r -F number=$1 -f query=query(\$owner: String!, \$repo: String!, \$number: Int!) {
      repository(owner: \$owner, name: \$repo) {
        issueOrPullRequest(number: \$number) { __typename }
      }
    }"
}

abandon_case open
run pr-abandon 7
check "$RC" "0" "pr-abandon: exit 0 when every step lands"
# The exact log also shows that no other open PR on the branch is looked
# for, so none keeps it.
check "$(calls)" "$REPO_VIEW
api --hostname github.com repos/o/r/pulls/7 --jq .state, .merged, .head.ref,
  (.head.repo.full_name // \"\"), .base.repo.full_name, .base.repo.default_branch
issue-field-options status
auth token --hostname github.com
curl https://api.github.com/repos/o/r/pulls/7
$(kind_call 12)
$(kind_call 34)
issue-set-status #12 Backlog
issue-view #12
issue-update #12 --remove-assignees alice, bob
issue-set-status #34 Backlog
issue-view #34
pr close 7 --repo github.com/o/r
pr view 7 --json state --jq .state --repo github.com/o/r
api --hostname github.com repos/o/r/git/matching-refs/heads/feature --jq .[].ref
api --hostname github.com repos/o/r/git/refs/heads/feature -X DELETE
api --hostname github.com repos/o/r/git/matching-refs/heads/feature --jq .[].ref" \
  "pr-abandon: reads the PR and its body, resets the issues, closes the PR, then deletes the remote branch"
check "$OUT" "Deleted local branch feature
$ISSUE_LINES
PR #7 is now closed
Deleted branch feature on o/r" "pr-abandon: reports the steps in the order they run"
check "$(cat "$CASE/branches")" "$(printf 'feature-two\nmain')" \
  "pr-abandon: deletes the remote head branch alone, not one its name prefixes"
check "$(local_branches)" "feature-two main " "pr-abandon: deletes the local head branch alone"
check "$(cat "$CASE/status-12" "$CASE/status-34")" "$(printf 'Backlog\nBacklog')" "pr-abandon: sets each issue to Backlog"
check "$([ -f "$CASE/assignees-12" ] && echo assigned)" "" "pr-abandon: removes the assignees"

run pr-abandon 7
check "$RC" "4" "pr-abandon: a second run after the close is refused"
check "$ERR" "pr-abandon: PR #7 is already closed; only an open pull request is abandoned." \
  "pr-abandon: the closed refusal"

# --- the local branch's holders
abandon_case checked-out
git -C "$RUN_DIR" switch -q feature
run pr-abandon 7
check "$RC" "0" "pr-abandon: exit 0 from a checkout of the head branch"
check "$OUT" "Switched $RUN_DIR to main
Deleted local branch feature
$ISSUE_LINES
PR #7 is now closed
Deleted branch feature on o/r" "pr-abandon: switches its own checkout to the default branch first"
check "$(git -C "$RUN_DIR" symbolic-ref HEAD)" "refs/heads/main" "pr-abandon: its own checkout is on the default branch"

abandon_case worktrees
git -C "$RUN_DIR" worktree add -q "$RUN_DIR/held" feature
git -C "$RUN_DIR" worktree add -q --force "$RUN_DIR/lost" feature
git -C "$RUN_DIR" worktree add -q "$RUN_DIR/other" feature-two
echo work >"$RUN_DIR/held/uncommitted"
rm -rf "$RUN_DIR/lost"
run pr-abandon 7
check "$RC" "0" "pr-abandon: exit 0 when other worktrees hold the branch"
check "$OUT" "Detached $RUN_DIR/held from feature
Detached $RUN_DIR/lost from feature
Deleted local branch feature
$ISSUE_LINES
PR #7 is now closed
Deleted branch feature on o/r" "pr-abandon: detaches every worktree holding the branch, one whose directory is gone included"
check "$(git -C "$RUN_DIR/held" symbolic-ref -q HEAD || echo detached)" "detached" "pr-abandon: the holder's HEAD is detached"
check "$(cat "$RUN_DIR/held/uncommitted")" "work" "pr-abandon: the holder's files stay"
check "$(git -C "$RUN_DIR/other" symbolic-ref HEAD)" "refs/heads/feature-two" "pr-abandon: a worktree on another branch keeps it"
check "$(git -C "$RUN_DIR" symbolic-ref HEAD)" "refs/heads/main" "pr-abandon: its own checkout on main stays there"

abandon_case main-holds
git -C "$RUN_DIR" switch -q feature
git -C "$RUN_DIR" worktree add -q "$CASE/linked" feature-two
main_tree=$RUN_DIR
RUN_DIR="$CASE/linked"
run pr-abandon 7
check "$RC" "0" "pr-abandon: exit 0 from a linked worktree when the main one holds the branch"
check_contains "$OUT" "Detached $main_tree from feature
Deleted local branch feature
" "pr-abandon: detaches the main worktree"

# The bare repository's own HEAD names the default branch, which holds
# nothing: the linked worktree can still switch to it.
abandon_case bare-hub
commit_config '[Backlog, Done]'
git clone -q --bare "$RUN_DIR" "$CASE/hub.git"
git -C "$CASE/hub.git" remote set-url origin https://github.com/o/r
git -C "$CASE/hub.git" worktree add -q "$CASE/linked" feature
RUN_DIR=$(cd "$CASE/linked" && pwd -P)
run pr-abandon 7
check "$RC" "0" "pr-abandon: exit 0 from a linked worktree of a bare repository"
check_contains "$OUT" "Switched $RUN_DIR to main
Deleted local branch feature
" "pr-abandon: a bare repository's HEAD holds no branch"

abandon_case relative-paths
git -C "$RUN_DIR" worktree add -q "$RUN_DIR/held" feature
printf '%s\n' ../../../held/.git >"$RUN_DIR/.git/worktrees/held/gitdir"
run pr-abandon 7
check "$RC" "0" "pr-abandon: exit 0 when a holder is registered by a relative path"
check_contains "$OUT" "Detached $RUN_DIR/held from feature
" "pr-abandon: names a relatively registered worktree by its absolute path"

# A worktree whose administrative directory lost its HEAD file, which git
# cannot read.
abandon_case head-unreadable
git -C "$RUN_DIR" worktree add -q "$RUN_DIR/held" feature
rm "$RUN_DIR/.git/worktrees/held/HEAD"
run pr-abandon 7
check "$RC" "1" "pr-abandon: exit 1 when a worktree's HEAD cannot be read"
check_contains "$ERR" "pr-abandon: git symbolic-ref HEAD in $RUN_DIR/.git/worktrees/held failed" \
  "pr-abandon: an unreadable HEAD is not taken for a detached one"
check "$OUT:$(calls | grep -cE '^(pr close|issue-set|issue-update)|DELETE')" ":0" "pr-abandon: an unreadable HEAD changes nothing"
check "$(local_branches)" "feature feature-two main " "pr-abandon: an unreadable HEAD keeps the local branch"

# unreadable <what> <read> -- run the case, whose repository cannot be read
# in full, and check that it exits 1 saying <read> failed, changing nothing.
# The caller sets HEAD_BEFORE to the ref the checkout's HEAD names.
unreadable() {
  run pr-abandon 7
  check "$RC" "1" "pr-abandon: exit 1 on $1"
  check_contains "$ERR" "pr-abandon: $2 failed" "pr-abandon: $1 is not taken for an absent one"
  check "$OUT:$(calls | grep -cE '^(pr close|issue-set|issue-update)|DELETE')" ":0" "pr-abandon: $1 changes nothing"
  check "$(git -C "$RUN_DIR" symbolic-ref HEAD)" "$HEAD_BEFORE" "pr-abandon: $1 leaves the checkout on its branch"
}
# drop_object <revision> -- delete the loose object <revision> names.
drop_object() {
  local id
  id=$(git -C "$RUN_DIR" rev-parse "$1")
  rm -f "$RUN_DIR/.git/objects/${id:0:2}/${id:2}"
}

HEAD_BEFORE=refs/heads/main
abandon_case head-branch-broken
echo garbage >"$RUN_DIR/.git/refs/heads/feature"
unreadable "a broken head branch ref" "git symbolic-ref refs/heads/feature"

HEAD_BEFORE=refs/heads/feature
abandon_case default-ref-broken
git -C "$RUN_DIR" switch -q feature
echo garbage >"$RUN_DIR/.git/refs/heads/main"
unreadable "a broken default branch ref" "git symbolic-ref refs/heads/main"

abandon_case default-commit-missing
git -C "$RUN_DIR" switch -q feature
commit_config '[Backlog, Done]'
drop_object main
unreadable "a default branch whose commit is missing" "git rev-parse refs/heads/main"

abandon_case default-remote-ref-broken
git -C "$RUN_DIR" switch -q feature
git -C "$RUN_DIR" branch -q -D main
mkdir -p "$RUN_DIR/.git/refs/remotes/origin"
echo garbage >"$RUN_DIR/.git/refs/remotes/origin/main"
unreadable "a broken remote-tracking ref of the default branch" "git symbolic-ref refs/remotes/origin/main"

abandon_case head-tree-missing
git -C "$RUN_DIR" switch -q feature
commit_config '[Backlog, Done]'
tip=$(git -C "$RUN_DIR" rev-parse feature)
drop_object feature:.issues
unreadable "a head branch whose repo-config tree is missing" "git ls-tree $tip .issues/repo-config.md"

abandon_case default-tree-missing
git -C "$RUN_DIR" switch -q feature
commit_config '[Backlog, Done]'
tip=$(git -C "$RUN_DIR" rev-parse main)
drop_object main:.issues
unreadable "a default branch whose repo-config tree is missing" "git ls-tree $tip .issues/repo-config.md"

# With no local default branch the switch creates it from origin's.
abandon_case default-remote-only
git -C "$RUN_DIR" switch -q feature
git -C "$RUN_DIR" update-ref refs/remotes/origin/main main
git -C "$RUN_DIR" config remote.origin.fetch '+refs/heads/*:refs/remotes/origin/*'
git -C "$RUN_DIR" branch -q -D main
run pr-abandon 7
check "$RC:$ERR" "0:" "pr-abandon: an absent local default branch is no failure"
check_contains "$OUT" "Switched $RUN_DIR to main
" "pr-abandon: switches to the default branch origin holds"
check "$(git -C "$RUN_DIR" rev-parse --symbolic-full-name 'main@{upstream}')" "refs/remotes/origin/main" \
  "pr-abandon: a default branch it creates tracks origin's"

# The default branch comes from origin's, whatever another remote's holds,
# and whether or not a fetch refspec names it.
abandon_case default-second-remote
git -C "$RUN_DIR" switch -q feature
commit_config '[Todo, Done]'
git -C "$RUN_DIR" remote add fork https://github.com/o/fork
git -C "$RUN_DIR" update-ref refs/remotes/fork/main feature
git -C "$RUN_DIR" update-ref refs/remotes/origin/main main
default_commit=$(git -C "$RUN_DIR" rev-parse main)
git -C "$RUN_DIR" config --unset-all remote.origin.fetch
git -C "$RUN_DIR" branch -q -D main
run pr-abandon 7
check "$RC:$ERR" "0:" "pr-abandon: exit 0 with a second remote that has the default branch"
check "$(git -C "$RUN_DIR" rev-parse main)" "$default_commit" \
  "pr-abandon: creates the default branch from origin's, not the second remote's"

# A default branch git cannot create, since a branch below its name exists.
abandon_case default-uncreatable
git -C "$RUN_DIR" switch -q feature
echo x >"$RUN_DIR/file"
git -C "$RUN_DIR" add file
git -C "$RUN_DIR" -c user.name=t -c user.email=t@t commit -q -m file
git -C "$RUN_DIR" update-ref refs/remotes/origin/main main
git -C "$RUN_DIR" branch -q -D main
git -C "$RUN_DIR" branch main/sub
run pr-abandon 7
check "$RC" "1" "pr-abandon: exit 1 when the default branch cannot be created"
check_contains "$ERR" "pr-abandon: git branch main failed" "pr-abandon: the failed-creation message"
check "$OUT:$(git -C "$RUN_DIR" symbolic-ref HEAD):$(git -C "$RUN_DIR" status --porcelain)" ":refs/heads/feature:" \
  "pr-abandon: a default branch that cannot be created leaves the checkout as it was"
git -C "$RUN_DIR" branch -q -D main/sub
run pr-abandon 7
check "$RC:$ERR" "0:" "pr-abandon: a second run once the default branch can be created exits 0"

# A hook that fails after the switch.
abandon_case switch-hook-fails
git -C "$RUN_DIR" switch -q feature
mkdir -p "$RUN_DIR/.git/hooks"
printf '#!/bin/sh\nexit 1\n' >"$RUN_DIR/.git/hooks/post-checkout"
chmod +x "$RUN_DIR/.git/hooks/post-checkout"
run pr-abandon 7
check "$RC" "1" "pr-abandon: exit 1 when the switch's hook fails"
run pr-abandon 7
check "$RC:$ERR" "0:" "pr-abandon: a second run after a failed hook exits 0"

# An alias of switch, which a git that has the command never runs.
abandon_case switch-alias
git -C "$RUN_DIR" switch -q feature
git -C "$RUN_DIR" config alias.switch '!false'
run pr-abandon 7
check "$RC:$ERR" "0:" "pr-abandon: exit 0 when switch is also an alias"

# old_git -- put a git ahead of the case's that refuses what older gits
# lack: the options `show-ref --exists`, `rev-parse --path-format` and
# `--list-cmds`, with the status 129 of an unknown option, and the command
# `switch`, with the status 1 of an unknown command. As such a git does, it
# runs a configured alias of `switch`, prints the option `rev-parse
# --absolute-git-dir` back, and answers `rev-parse --git-common-dir` below
# the top as it does at the top.
old_git() {
  mkdir "$CASE/bin"
  cat >"$CASE/bin/git" <<STUB
#!/usr/bin/env bash
if [ "\$1" = switch ]; then
  if name=\$("$(command -v git)" config alias.switch); then
    shift
    exec "$(command -v git)" "\$name" "\$@"
  fi
  echo "git: 'switch' is not a git command. See 'git --help'." >&2
  exit 1
fi
for a in "\$@"; do
  case "\$a" in
    --exists | --path-format=* | --list-cmds=*)
      echo "error: unknown option \\\`\${a#--}'" >&2
      exit 129
      ;;
    --absolute-git-dir)
      echo "\$a"
      exit 0
      ;;
    --git-common-dir)
      answer=\$("$(command -v git)" "\$@") || exit
      case "\$answer" in
        ../*) answer=.git ;;
      esac
      echo "\$answer"
      exit 0
      ;;
  esac
done
exec "$(command -v git)" "\$@"
STUB
  chmod +x "$CASE/bin/git"
}

# A present head branch, an absent local default branch and a present
# remote-tracking one, read from a directory below the top.
abandon_case old-git
git -C "$RUN_DIR" switch -q feature
git -C "$RUN_DIR" update-ref refs/remotes/origin/main main
git -C "$RUN_DIR" config remote.origin.fetch '+refs/heads/*:refs/remotes/origin/*'
git -C "$RUN_DIR" branch -q -D main
git -C "$RUN_DIR" worktree add -q --force "$RUN_DIR/held" feature
# A tag of the default branch's name, which is not switched to.
git -C "$RUN_DIR" tag main feature
old_git
top=$RUN_DIR
RUN_DIR="$top/.issues"
run pr-abandon 7
RUN_DIR=$top
check "$RC:$ERR" "0:" "pr-abandon: exit 0 with an older git"
check_contains "$OUT" "Switched $RUN_DIR to main
Detached $RUN_DIR/held from feature
Deleted local branch feature
" "pr-abandon: an older git releases and deletes the local branch"
check "$(git -C "$RUN_DIR" symbolic-ref HEAD)" "refs/heads/main" \
  "pr-abandon: an older git creates the default branch from origin's"

abandon_case old-git-checked-out
git -C "$RUN_DIR" switch -q feature
old_git
run pr-abandon 7
check "$RC:$ERR" "0:" "pr-abandon: exit 0 from a checkout of the head branch with an older git"
check "$OUT" "Switched $RUN_DIR to main
Deleted local branch feature
$ISSUE_LINES
PR #7 is now closed
Deleted branch feature on o/r" "pr-abandon: an older git completes every step from a checkout of the head branch"
check "$(git -C "$RUN_DIR" symbolic-ref HEAD)" "refs/heads/main" "pr-abandon: an older git's checkout is on the default branch"

# With `switch` an alias of checkout, a tag of the default branch's name and
# no local default branch, an older git's own switch detaches at the tag.
abandon_case old-git-alias-tag
git -C "$RUN_DIR" switch -q feature
git -C "$RUN_DIR" update-ref refs/remotes/origin/main main
git -C "$RUN_DIR" config remote.origin.fetch '+refs/heads/*:refs/remotes/origin/*'
git -C "$RUN_DIR" branch -q -D main
git -C "$RUN_DIR" tag main feature
git -C "$RUN_DIR" config alias.switch checkout
old_git
run pr-abandon 7
check "$RC:$ERR" "0:" "pr-abandon: exit 0 with an older git that aliases switch"
check "$(git -C "$RUN_DIR" symbolic-ref HEAD)" "refs/heads/main" \
  "pr-abandon: an alias of switch does not take a tag for the default branch"

# A run from a directory only the head branch has.
for git_age in current older; do
  abandon_case "subdirectory-$git_age"
  git -C "$RUN_DIR" switch -q feature
  mkdir "$RUN_DIR/only"
  echo x >"$RUN_DIR/only/file"
  git -C "$RUN_DIR" add only
  git -C "$RUN_DIR" -c user.name=t -c user.email=t@t commit -q -m only
  [ "$git_age" = current ] || old_git
  top=$RUN_DIR
  RUN_DIR="$top/only"
  run pr-abandon 7
  RUN_DIR=$top
  check "$RC:$ERR" "0:" "pr-abandon: exit 0 from a directory the switch deletes, $git_age git"
  # git keeps the directory it runs in, so its absence shows the switch ran
  # from the top.
  check "$([ -d "$RUN_DIR/only" ] && echo kept)" "" "pr-abandon: the switch runs from the top, $git_age git"
done

# operation_case <git> <state> <operation> -- run a case whose checkout, on
# the head branch, has <operation> in progress, recorded in <state> under
# .git, with the case's git when <git> is `current`, old_git's when it is
# `older`, and old_git's with `switch` an alias of checkout when it is
# `aliased`, and check that the switch is refused and changes nothing.
# The index matches HEAD, so nothing but the operation stops the switch.
operation_case() {
  local what="$3 recorded in $2, $1 git" state message="pr-abandon: git switch main failed"
  abandon_case "operation-$1-${2//\//-}"
  git -C "$RUN_DIR" switch -q feature
  state="$RUN_DIR/.git/$2"
  mkdir -p "${state%/*}"
  case "$2" in
    sequencer/todo) echo "pick $(git -C "$RUN_DIR" rev-parse main) config" >"$state" ;;
    *) git -C "$RUN_DIR" rev-parse main >"$state" ;;
  esac
  if [ "$1" = aliased ]; then
    git -C "$RUN_DIR" config alias.switch checkout
  fi
  if [ "$1" != current ]; then
    old_git
    message="pr-abandon: The worktree at $RUN_DIR cannot switch to main while a $3 is in progress there. Finish or abort it first."
  fi
  run pr-abandon 7
  check "$RC" "1" "pr-abandon: exit 1 on $what"
  check_contains "$ERR" "$message" "pr-abandon: $what: the refusal's message"
  check "$OUT:$(calls | grep -cE '^(pr close|issue-set|issue-update)|DELETE')" ":0" "pr-abandon: $what: changes nothing"
  check "$([ -f "$state" ] && echo kept)" "kept" "pr-abandon: $what: its state is kept"
  check "$(git -C "$RUN_DIR" symbolic-ref HEAD)" "refs/heads/feature" "pr-abandon: $what: the checkout stays on its branch"
  check "$(local_branches)" "feature feature-two main " "pr-abandon: $what: the local branch stays"
}
for git_age in current older aliased; do
  operation_case "$git_age" MERGE_HEAD merge
  operation_case "$git_age" CHERRY_PICK_HEAD cherry-pick
  operation_case "$git_age" REVERT_HEAD revert
  operation_case "$git_age" sequencer/todo "cherry-pick or revert"
  operation_case "$git_age" rebase-apply/applying am
  operation_case "$git_age" rebase-apply/onto rebase
  operation_case "$git_age" rebase-merge/onto rebase
done

abandon_case old-git-gone
git -C "$RUN_DIR" branch -q -D feature
old_git
run pr-abandon 7
check "$RC:$ERR" "0:" "pr-abandon: an absent branch reads as absent with an older git"
check_contains "$OUT" "Local branch feature is already gone
" "pr-abandon: an older git's absent branch is reported gone"

HEAD_BEFORE=refs/heads/main
abandon_case old-git-broken
echo garbage >"$RUN_DIR/.git/refs/heads/feature"
old_git
unreadable "a broken head branch ref with an older git" "git symbolic-ref refs/heads/feature"

abandon_case head-branch-dangling
git -C "$RUN_DIR" symbolic-ref refs/heads/feature refs/heads/nothing
unreadable "a head branch that points at an absent branch" "git rev-parse refs/heads/feature"

# A file mode keeps nothing from root.
if [ "$(id -u)" -eq 0 ]; then
  echo "skip: pr-abandon's unreadable files, since root reads every file"
else
  # locked <what> <path> <locked path> -- make <locked path>, under $RUN_DIR,
  # unreadable, and check with `unreadable` that reading <path> fails.
  locked() {
    chmod 000 "$RUN_DIR/$3"
    unreadable "$1" "reading $RUN_DIR/$2"
    chmod 700 "$RUN_DIR/$3"
  }

  for file in rebase-merge/head-name rebase-apply/head-name rebase-merge/update-refs; do
    abandon_case "locked-${file//\//-}"
    git -C "$RUN_DIR" worktree add -q "$RUN_DIR/held" feature
    mkdir "$RUN_DIR/.git/worktrees/held/${file%/*}"
    echo refs/heads/feature >"$RUN_DIR/.git/worktrees/held/$file"
    locked "an unreadable $file" ".git/worktrees/held/$file" ".git/worktrees/held/$file"
  done

  for dir in rebase-merge rebase-apply; do
    abandon_case "locked-$dir"
    mkdir "$RUN_DIR/.git/$dir"
    echo refs/heads/feature >"$RUN_DIR/.git/$dir/head-name"
    locked "an unreadable $dir directory" ".git/$dir" ".git/$dir"
  done

  abandon_case locked-bisect
  git -C "$RUN_DIR" worktree add -q "$RUN_DIR/held" feature
  git -C "$RUN_DIR/held" bisect start >/dev/null 2>&1
  locked "an unreadable BISECT_START" ".git/worktrees/held/BISECT_START" ".git/worktrees/held/BISECT_START"

  abandon_case locked-worktrees
  git -C "$RUN_DIR" worktree add -q "$RUN_DIR/held" feature
  locked "an unreadable worktrees directory" ".git/worktrees" ".git/worktrees"

  abandon_case locked-worktree
  git -C "$RUN_DIR" worktree add -q "$RUN_DIR/held" feature
  locked "an unreadable worktree entry" ".git/worktrees/held" ".git/worktrees/held"

  abandon_case locked-config-dir
  locked "an unreadable .issues directory" ".issues" ".issues"

  abandon_case locked-config
  locked "an unreadable repo-config" ".issues/repo-config.md" ".issues/repo-config.md"

  abandon_case locked-worktree-config
  git -C "$RUN_DIR" config extensions.worktreeConfig true
  git -C "$RUN_DIR" worktree add -q "$CASE/linked" feature-two
  echo '[core]' >"$RUN_DIR/.git/config.worktree"
  chmod 000 "$RUN_DIR/.git/config.worktree"
  main_tree=$RUN_DIR
  RUN_DIR="$CASE/linked"
  HEAD_BEFORE=refs/heads/feature-two
  unreadable "an unreadable config.worktree" "reading $main_tree/.git/config.worktree"
  HEAD_BEFORE=refs/heads/main

  abandon_case locked-refs
  chmod 000 "$RUN_DIR/.git/refs/heads/feature"
  unreadable "a head branch ref whose file is locked" "git symbolic-ref refs/heads/feature"
fi

# A switch git refuses, over a file it would overwrite.
abandon_case switch-refused
git -C "$RUN_DIR" switch -q feature
echo x >"$RUN_DIR/file"
git -C "$RUN_DIR" add file
git -C "$RUN_DIR" -c user.name=t -c user.email=t@t commit -q -m file
echo changed >"$RUN_DIR/file"
run pr-abandon 7
check "$RC" "1" "pr-abandon: exit 1 when the switch fails"
check_contains "$ERR" "pr-abandon: git switch main failed" "pr-abandon: the failed-switch message"
check "$OUT:$(calls | grep -cE '^(pr close|issue-set|issue-update)|DELETE')" ":0" "pr-abandon: a failed switch changes nothing"
check "$(cat "$RUN_DIR/file")" "changed" "pr-abandon: a failed switch keeps the uncommitted change"

abandon_case local-gone
git -C "$RUN_DIR" branch -q -D feature
git -C "$RUN_DIR" branch feature/sub
run pr-abandon 7
check "$RC" "0" "pr-abandon: exit 0 when there is no local branch"
check_contains "$OUT" "Local branch feature is already gone
" "pr-abandon: reports a missing local branch"
check "$(local_branches)" "feature-two feature/sub main " "pr-abandon: a branch under the head branch's name stays"

# --- the issues
abandon_case backlog-spelling '[todo, BACKLOG]'
run pr-abandon 7
check "$RC" "0" "pr-abandon: exit 0 when the option is Backlog in another case"
check_contains "$OUT" "Reset issue #12: status BACKLOG, assignees removed
" "pr-abandon: names the status as the repo-config spells it"

# The repo-config the issues scripts read after the switch is the default
# branch's, whatever the head branch's says.
abandon_case config-only-on-default
git -C "$RUN_DIR" switch -q feature
commit_config none
run pr-abandon 7
check "$RC" "0" "pr-abandon: exit 0 from a head branch without the repo-config the default branch has"

# The attributes and configuration that apply to the default branch's file
# are its own: what counts is what the switch writes. A repo-config with
# CRLF line ends is one the issues scripts cannot read.
abandon_case config-converted
git -C "$RUN_DIR" config core.safecrlf false
echo '.issues/* text eol=crlf' >"$RUN_DIR/.gitattributes"
commit_config '[Backlog, Finished]'
git -C "$RUN_DIR" switch -q feature
run pr-abandon 7
check "$(git -C "$RUN_DIR" symbolic-ref HEAD):$OUT" "refs/heads/feature:" \
  "pr-abandon: a repo-config the switch would leave unreadable changes nothing"

abandon_case config-unconverted
git -C "$RUN_DIR" config core.safecrlf false
git -C "$RUN_DIR" switch -q feature
echo '.issues/* text eol=crlf' >"$RUN_DIR/.gitattributes"
commit_config '[Backlog, Finished]'
run pr-abandon 7
check "$RC:$ERR" "0:" "pr-abandon: the head branch's attributes do not count"

# With the head branch gone but still named by HEAD there is no switch, so
# the repo-config that counts is the checkout's.
abandon_case head-unborn
git -C "$RUN_DIR" switch -q feature
commit_config '[Backlog, Done]'
git -C "$RUN_DIR" update-ref -d refs/heads/feature
run pr-abandon 7
check "$RC:$ERR" "0:" "pr-abandon: exit 0 from a checkout whose HEAD names a missing head branch"
check_contains "$OUT" "Local branch feature is already gone
" "pr-abandon: reports the missing branch HEAD names"

# A sparse checkout that keeps the repo-config, in either pattern mode.
for mode in --cone --no-cone; do
  abandon_case "sparse-keeps$mode"
  git -C "$RUN_DIR" switch -q feature
  commit_config '[Backlog, Done]'
  git -C "$RUN_DIR" sparse-checkout set "$mode" .issues
  run pr-abandon 7
  check "$RC:$ERR" "0:" "pr-abandon: exit 0 when a $mode sparse checkout keeps the repo-config"
done

# A sparse checkout that leaves out a repo-config the head branch does not
# track, beside an untracked copy of the default branch's.
abandon_case sparse-untracked-copy
git -C "$RUN_DIR" switch -q feature
commit_config none
mkdir "$RUN_DIR/kept"
git -C "$RUN_DIR" sparse-checkout set --cone kept
mkdir -p "$RUN_DIR/.issues"
repo_config '[Backlog, In progress, Done]' >"$RUN_DIR/.issues/repo-config.md"
run pr-abandon 7
check "$RC:$ERR" "0:" "pr-abandon: exit 0 when a sparse checkout holds an untracked copy of the default branch's repo-config"
check "$(cat "$RUN_DIR/.issues/repo-config.md")" "$(repo_config '[Backlog, In progress, Done]')" \
  "pr-abandon: the switch keeps the untracked copy"

abandon_case no-issues
echo 'Part of #12' >"$CASE/body"
run pr-abandon 7
check "$RC" "0" "pr-abandon: exit 0 for a PR that closes no issue"
check "$OUT" "Deleted local branch feature
PR #7 is now closed
Deleted branch feature on o/r" "pr-abandon: resets no issue the body does not close"

for script in issue-view issue-set-status issue-update; do
  abandon_case "fails-$script"
  echo "$script" >"$CASE/issues-fail"
  run pr-abandon 7
  check "$RC" "1" "pr-abandon: exit 1 when $script fails"
  check "$ERR" "stub $script: refused
stub $script: details
pr-abandon: $script failed (exit 5)" "pr-abandon: $script's own output, then the catalogue line"
  check "$OUT" "Deleted local branch feature" "pr-abandon: the local branch goes before the issues are reset"
  check "$(calls | grep -cE '^pr close|DELETE')" "0" "pr-abandon: a failed $script leaves the PR open"
  rm "$CASE/issues-fail"
  run pr-abandon 7
  check "$RC" "0" "pr-abandon: a second run after a failed $script exits 0"
  check "$OUT" "Local branch feature is already gone
$ISSUE_LINES
PR #7 is now closed
Deleted branch feature on o/r" "pr-abandon: a second run after a failed $script completes every step"
done

abandon_case no-issues-plugin
mkdir "$CASE/bin"
printf '#!/usr/bin/env bash\nexit 127\n' >"$CASE/bin/issue-field-options"
chmod +x "$CASE/bin/issue-field-options"
run pr-abandon 7
check "$RC:$OUT" "1:" "pr-abandon: exit 1, with nothing changed, without the issues plugin"
check "$ERR" "pr-abandon: issue-field-options is not on PATH; github-prs needs the issues plugin enabled" \
  "pr-abandon: names the plugin it needs"

abandon_case kind-read-fails
echo error >"$CASE/kind-12"
run pr-abandon 7
check "$RC:$OUT" "1:" "pr-abandon: exit 1, with nothing changed, when the read of a number fails"
check "$ERR" "gh: Something went wrong
pr-abandon: gh api graphql failed (exit 1)" "pr-abandon: a failed read is not taken for a number that is no issue"

# --- the close and the remote branch
abandon_case close-noop
touch "$CASE/noop"
run pr-abandon 7
check "$RC" "3" "pr-abandon: exit 3 when the re-read still shows the PR open"
check "$ERR" "pr-abandon: PR #7: the close did not land: the re-read still reports state OPEN" \
  "pr-abandon: the close-not-landed message"
check "$(calls | grep -c 'git/')" "0" "pr-abandon: a close that did not land deletes no remote branch"
rm "$CASE/noop"
run pr-abandon 7
check "$RC" "0" "pr-abandon: a second run after a close that did not land exits 0"

abandon_case already-gone
printf 'feature-two\n' >"$CASE/branches"
run pr-abandon 7
check "$RC" "0" "pr-abandon: exit 0 when the remote branch is already gone"
check_contains "$OUT" "PR #7 is now closed
Branch feature on o/r is already gone" "pr-abandon: reports a remote branch already gone"
check "$(calls | grep -c -- '-X DELETE')" "0" "pr-abandon: deletes nothing when the remote branch is already gone"

LEFT="pr-abandon: PR #7 is closed; the remote branch feature on o/r is all that is left to delete"
abandon_case delete-noop
touch "$CASE/delete-noop"
run pr-abandon 7
check "$RC" "3" "pr-abandon: exit 3 when the remote branch is still there after the delete"
check "$ERR" "pr-abandon: PR #7: the branch deletion did not land: branch feature is still on o/r
$LEFT" "pr-abandon: the deletion-not-landed message says what is left"

abandon_case delete-fail
touch "$CASE/delete-fail"
run pr-abandon 7
check "$RC" "1" "pr-abandon: exit 1 when the remote deletion fails"
check "$ERR" "stub gh: the deletion is refused
pr-abandon: gh api repos/o/r/git/refs/heads/feature failed (exit 1)
$LEFT" "pr-abandon: a failed deletion's message says what is left"
check "$(cat "$CASE/state")" "CLOSED" "pr-abandon: the PR is closed before the remote deletion"

abandon_case slash
echo issue-9/x-y >"$CASE/head"
printf 'issue-9/x-y\nissue-9/x-y-z\n' >"$CASE/branches"
git -C "$RUN_DIR" branch issue-9/x-y
run pr-abandon 7
check "$RC" "0" "pr-abandon: exit 0 for a branch name holding a slash"
check "$(calls | grep -c '^api --hostname github.com repos/o/r/git/refs/heads/issue-9/x-y -X DELETE$')" "1" \
  "pr-abandon: deletes a slashed branch by its path"
check "$(cat "$CASE/branches")" "issue-9/x-y-z" "pr-abandon: deletes the slashed remote branch alone"
check "$(local_branches)" "feature feature-two main " "pr-abandon: deletes the slashed local branch alone"

abandon_case same-repo-other-case
echo O/R >"$CASE/head-repo"
run pr-abandon 7
check "$RC" "0" "pr-abandon: a head repository spelled in another case is no fork"

# --- the refusals
# refused <what> <message> [<PR>] -- run the case, and check that the PR is
# refused with <message> and that no PR, branch or issue changed.
refused() {
  run pr-abandon "${3:-7}"
  check "$RC" "4" "pr-abandon: $1 exits 4"
  check "$(printf '%s\n' "$ERR" | grep '^pr-abandon: ')" "pr-abandon: $2" "pr-abandon: $1: the refusal names the reason"
  check "$OUT" "" "pr-abandon: $1: no stdout"
  check "$(calls | grep -cE '^(pr close|issue-set|issue-update)|-X ')" "0" "pr-abandon: $1: sends nothing"
  check "$(cat "$CASE/branches")" "$(printf 'feature\nfeature-two\nmain')" "pr-abandon: $1: the remote branch stays"
  check "$(local_branches)" "feature feature-two main " "pr-abandon: $1: the local branch stays"
}

abandon_case closed
echo CLOSED >"$CASE/state"
refused "a closed PR" "PR #7 is already closed; only an open pull request is abandoned."

abandon_case merged
echo MERGED >"$CASE/state"
refused "a merged PR" "PR #7 is merged; a merged pull request is not abandoned."

abandon_case fork
echo fork-o/r >"$CASE/head-repo"
refused "a PR from a fork" "PR #7 is from the fork fork-o/r; a pull request from a fork is not abandoned."

abandon_case fork-deleted
echo null >"$CASE/head-repo"
refused "a PR from a deleted fork" "PR #7 is from a fork that was deleted; a pull request from a fork is not abandoned."

abandon_case default-branch
echo main >"$CASE/head"
refused "a PR whose head is the default branch" \
  "PR #7 has the default branch main as its head; abandoning it would delete that branch."

abandon_case other-repo
refused "a PR in another repository" \
  "PR ghe.example.com/o2/r2#7 is not in the current repository; only a pull request of the repository pr-abandon runs in is abandoned." \
  'ghe.example.com/o2/r2#7'

NO_CONFIG="This repo has no \`.issues/repo-config.md\`. Run \`/repo-config\` to create one."
abandon_case no-config
commit_config none
refused "a repository with no repo-config" "$NO_CONFIG"

# The head branch's repo-config is gone once the checkout is switched.
abandon_case config-only-on-head
commit_config none
git -C "$RUN_DIR" switch -q feature
refused "a default branch with no repo-config to switch to" "$NO_CONFIG"
check "$(git -C "$RUN_DIR" symbolic-ref HEAD)" "refs/heads/feature" "pr-abandon: a refused checkout stays on the head branch"

abandon_case no-status-slot ''
refused "a repository with no status slot" \
  "\`.issues/repo-config.md\` configures no \`status\` slot. Run \`/repo-config\` to add one."

abandon_case no-backlog '[Todo, Done]'
refused "a status slot with no Backlog option" \
  "The \`status\` slot in \`.issues/repo-config.md\` has no \`Backlog\` option. Run \`/repo-config\` to reconfigure it."

abandon_case default-held
git -C "$RUN_DIR" worktree add -q "$CASE/linked" feature
main_tree=$RUN_DIR
RUN_DIR="$CASE/linked"
refused "a checkout of the head branch beside one of the default branch" \
  "This checkout is on feature and cannot switch to main, which the worktree at $main_tree has checked out. Run pr-abandon from there."
check "$(git -C "$RUN_DIR" symbolic-ref HEAD)" "refs/heads/feature" "pr-abandon: a refused linked worktree stays on the head branch"
RUN_DIR=$main_tree
run pr-abandon 7
check "$RC" "0" "pr-abandon: the run from the worktree the refusal names succeeds"

# unfinished_case <name> -- a case with a linked worktree on the head
# branch, whose one commit conflicts with main's.
unfinished_case() {
  abandon_case "$1"
  git -C "$RUN_DIR" worktree add -q "$RUN_DIR/held" feature
  echo feature >"$RUN_DIR/held/file"
  git -C "$RUN_DIR/held" add file
  git -C "$RUN_DIR/held" -c user.name=t -c user.email=t@t commit -q -m feature
  echo main >"$RUN_DIR/file"
  git -C "$RUN_DIR" add file
  git -C "$RUN_DIR" -c user.name=t -c user.email=t@t commit -q -m main
}
for backend in merge apply; do
  unfinished_case "rebase-$backend"
  git -C "$RUN_DIR/held" -c user.name=t -c user.email=t@t rebase -q "--$backend" main >/dev/null 2>&1
  refused "an unfinished rebase, $backend backend" \
    "A rebase of feature is unfinished in the worktree at $RUN_DIR/held. Finish or abort it first."
  check "$([ -d "$RUN_DIR/.git/worktrees/held/rebase-$backend" ] && echo kept)" "kept" \
    "pr-abandon: the unfinished rebase, $backend backend, is left as it was"
done

# A branch stacked on the head branch, whose rebase moves both.
unfinished_case rebase-update-refs
git -C "$RUN_DIR/held" switch -q -c stacked
git -C "$RUN_DIR/held" -c user.name=t -c user.email=t@t commit -q --allow-empty -m stacked
git -C "$RUN_DIR/held" -c user.name=t -c user.email=t@t rebase -q --update-refs main >/dev/null 2>&1
run pr-abandon 7
check "$RC:$ERR" "4:pr-abandon: A rebase of feature is unfinished in the worktree at $RUN_DIR/held. Finish or abort it first." \
  "pr-abandon: a rebase that updates the head branch's ref is refused"

unfinished_case bisect
git -C "$RUN_DIR/held" bisect start HEAD HEAD~1 >/dev/null 2>&1
refused "an unfinished bisect" \
  "A bisect of feature is unfinished in the worktree at $RUN_DIR/held. Finish or abort it first."
check "$([ -f "$RUN_DIR/.git/worktrees/held/BISECT_LOG" ] && echo kept)" "kept" "pr-abandon: the unfinished bisect is left as it was"

unfinished_case bisect-here
git -C "$RUN_DIR" worktree remove "$RUN_DIR/held"
git -C "$RUN_DIR" switch -q feature
git -C "$RUN_DIR" bisect start >/dev/null 2>&1
refused "an unfinished bisect in its own checkout" \
  "A bisect of feature is unfinished in the worktree at $RUN_DIR. Finish or abort it first."

# The main worktree of a repository whose git directory is not its .git: a
# submodule records its path, a --separate-git-dir clone does not. A `store`
# layout is such a clone whose git directory is itself named .git, beside a
# copy of a tracked file.
# main_elsewhere <submodule|separate|store> <name> -- abandon_case, with
# RUN_DIR moved to that main worktree, on main, and GIT_DIR_PATH its git
# directory.
main_elsewhere() {
  local source git_dir
  abandon_case "$2-$1"
  git_dir="$CASE/separate.git"
  source=$RUN_DIR
  if [ "$1" = submodule ]; then
    git init -q "$CASE/super"
    git -C "$CASE/super" -c protocol.file.allow=always submodule --quiet add "$source" sub 2>/dev/null
    RUN_DIR=$(cd "$CASE/super/sub" && pwd -P)
  else
    if [ "$1" = store ]; then
      mkdir "$CASE/store"
      cp -R "$source/.issues" "$CASE/store/.issues"
      git_dir="$CASE/store/.git"
    fi
    git clone -q --separate-git-dir "$git_dir" "$source" "$CASE/separate"
    RUN_DIR=$(cd "$CASE/separate" && pwd -P)
  fi
  git -C "$RUN_DIR" remote set-url origin https://github.com/o/r
  git -C "$RUN_DIR" branch -q --no-track feature origin/feature
  git -C "$RUN_DIR" branch -q --no-track feature-two origin/feature-two
  GIT_DIR_PATH=$(git -C "$RUN_DIR" rev-parse --absolute-git-dir)
}
for layout in submodule separate store; do
  main_elsewhere "$layout" unfinished-main
  git -C "$RUN_DIR" switch -q feature
  git -C "$RUN_DIR" bisect start >/dev/null 2>&1
  refused "an unfinished bisect in a $layout main worktree" \
    "A bisect of feature is unfinished in the worktree at $RUN_DIR. Finish or abort it first."
  main_name="the worktree at $RUN_DIR"
  [ "$layout" = submodule ] || main_name="the main worktree of the repository whose git directory is $GIT_DIR_PATH"
  git -C "$RUN_DIR" worktree add -q "$CASE/linked" feature-two
  RUN_DIR="$CASE/linked"
  refused "the same bisect, seen from a linked worktree of the $layout repository" \
    "A bisect of feature is unfinished in $main_name. Finish or abort it first."

  main_elsewhere "$layout" default-held-main
  main_name="the worktree at $RUN_DIR"
  [ "$layout" = submodule ] || main_name="the main worktree of the repository whose git directory is $GIT_DIR_PATH"
  git -C "$RUN_DIR" worktree add -q "$CASE/linked" feature
  RUN_DIR="$CASE/linked"
  refused "a default branch the $layout main worktree holds" \
    "This checkout is on feature and cannot switch to main, which $main_name has checked out. Run pr-abandon from there."

  main_elsewhere "$layout" detached-main
  main_name=$RUN_DIR
  [ "$layout" = submodule ] || main_name="the main worktree of the repository whose git directory is $GIT_DIR_PATH"
  git -C "$RUN_DIR" switch -q feature
  git -C "$RUN_DIR" worktree add -q "$CASE/linked" feature-two
  RUN_DIR="$CASE/linked"
  run pr-abandon 7
  check "$RC" "0" "pr-abandon: exit 0 when a $layout main worktree holds the branch"
  check_contains "$OUT" "Detached $main_name from feature
" "pr-abandon: names the $layout main worktree it detaches"
done

# A core.worktree in config.worktree, which git reads only under
# extensions.worktreeConfig.
abandon_case worktree-config-off
git -C "$RUN_DIR" config --file "$RUN_DIR/.git/config.worktree" core.worktree /elsewhere
git -C "$RUN_DIR" worktree add -q "$CASE/linked" feature
main_tree=$RUN_DIR
RUN_DIR="$CASE/linked"
refused "a default branch held beside a config.worktree git does not read" \
  "This checkout is on feature and cannot switch to main, which the worktree at $main_tree has checked out. Run pr-abandon from there."

# A second remote's default branch is not one to switch to.
abandon_case no-default-branch
git -C "$RUN_DIR" switch -q feature
git -C "$RUN_DIR" remote add fork https://github.com/o/fork
git -C "$RUN_DIR" update-ref refs/remotes/fork/main main
git -C "$RUN_DIR" branch -q -D main
run pr-abandon 7
check "$RC:$ERR" "4:pr-abandon: This checkout is on feature and cannot switch to main, which is neither a local branch nor on origin as last fetched. Run \`git fetch origin main:main\` first." \
  "pr-abandon: a default branch only a second remote has is refused"
check "$OUT:$(calls | grep -cE '^(pr close|issue-set|issue-update)|-X '):$(local_branches)" ":0:feature feature-two " \
  "pr-abandon: a missing default branch changes nothing"
check "$(git -C "$RUN_DIR" symbolic-ref HEAD)" "refs/heads/feature" "pr-abandon: a missing default branch leaves the checkout on its branch"

# A repo-config the switch would not leave as the default branch has it.
for mode in --cone --no-cone; do
  abandon_case "sparse-excludes$mode"
  git -C "$RUN_DIR" switch -q feature
  commit_config '[Backlog, Done]'
  mkdir "$RUN_DIR/kept"
  git -C "$RUN_DIR" sparse-checkout set "$mode" kept
  refused "a repo-config a $mode sparse checkout leaves out" \
    "The sparse checkout at $RUN_DIR leaves out \`.issues/repo-config.md\`, so switching to main does not leave the one main has. Add \`.issues\` to the sparse checkout first."
done

abandon_case config-changed
git -C "$RUN_DIR" switch -q feature
commit_config '[Backlog, Done]'
git -C "$RUN_DIR" checkout -q main -- .issues/repo-config.md
repo_config '[Todo, Done]' >"$RUN_DIR/.issues/repo-config.md"
refused "a repo-config with an uncommitted change" \
  "\`.issues/repo-config.md\` has an uncommitted change in the checkout at $RUN_DIR, so switching to main may not leave the one main has. Commit the change or undo it first."

abandon_case number-missing
echo missing >"$CASE/kind-34"
refused "a closing line whose number names nothing" \
  "PR #7 has a closing line for #34, which names nothing in the PR's repository, not an issue. Take the line out of the PR's body first."

abandon_case number-pr
echo PullRequest >"$CASE/kind-12"
refused "a closing line whose number is a pull request" \
  "PR #7 has a closing line for #12, which is a pull request, not an issue. Take the line out of the PR's body first."

abandon_case number-huge
echo 'Closes #2147483648' >"$CASE/body"
refused "a closing line whose number no issue can have" \
  "PR #7 has a closing line for #2147483648, which names nothing in the PR's repository, not an issue. Take the line out of the PR's body first."

RUN_DIR=
new_case abandon-two-prs
run pr-abandon 7 8
check "$RC:$(calls)" "2:" "pr-abandon: more than one PR is a usage error that calls no gh"

# --- pr-ready-to-merge ---------------------------------------------------
new_case merge-clean
echo MERGEABLE >"$CASE/mergeable-seq"
echo APPROVED >"$CASE/review-decision"
echo false >"$CASE/draft"
cat >"$CASE/rollup" <<'JSON'
[{"__typename":"CheckRun","name":"build","status":"COMPLETED","conclusion":"SUCCESS"},
 {"__typename":"CheckRun","name":"lint","status":"IN_PROGRESS","conclusion":""},
 {"__typename":"CheckRun","name":"test","status":"COMPLETED","conclusion":"FAILURE"},
 {"__typename":"StatusContext","context":"ci/legacy","state":"PENDING"},
 {"__typename":"StatusContext","context":"ci/other","state":"ERROR"},
 {"__typename":"StatusContext","context":"ci/ok","state":"SUCCESS"}]
JSON
run pr-ready-to-merge 7
check "$RC" "0" "pr-ready-to-merge: exit 0 on a resolved state"
check_contains "$(call_line 2)" "pr view 7 --json number,state,isDraft,mergeable,mergeStateStatus,reviewDecision,statusCheckRollup --jq" \
  "pr-ready-to-merge: reads state, the draft flag, merge fields, review decision and checks in one call"
check "$(calls | grep -c '^pr view')" "1" "pr-ready-to-merge: one read on a resolved state"
check "$OUT" "PR #7: mergeable MERGEABLE, mergeStateStatus CLEAN — mergeable
draft: false
reviewDecision: APPROVED
checks running:
  lint: status IN_PROGRESS
  ci/legacy: state PENDING
checks not green:
  test: status COMPLETED, conclusion FAILURE
  ci/other: state ERROR" "pr-ready-to-merge: the report block classifies every check"

new_case merge-retry
printf 'UNKNOWN\nUNKNOWN\nMERGEABLE\n' >"$CASE/mergeable-seq"
echo BEHIND >"$CASE/merge-state"
run pr-ready-to-merge 7
check "$RC" "0" "pr-ready-to-merge: a state that resolves on the third read exits 0"
check "$(tr '\n' ' ' <"$CASE/sleeps")" "10 30 " "pr-ready-to-merge: waits 10 s, then 30 s"
check "$(calls | grep -c '^pr view')" "3" "pr-ready-to-merge: reads three times"
check_contains "$OUT" "PR #7: merge state still computing, attempt 2 of 3 — waiting 10 s." \
  "pr-ready-to-merge: announces the first wait"
check_contains "$OUT" "mergeStateStatus BEHIND — the branch is behind its base
draft: true
" "pr-ready-to-merge: a draft PR's draft: true line, directly under the state line, whatever its state"
check_contains "$OUT" "reviewDecision: (none)" "pr-ready-to-merge: an empty review decision reads (none)"
check_contains "$OUT" "checks running: none" "pr-ready-to-merge: an empty list reads none"

new_case merge-unknown
echo UNKNOWN >"$CASE/mergeable-seq"
echo UNKNOWN >"$CASE/merge-state"
run pr-ready-to-merge 7
check "$RC" "3" "pr-ready-to-merge: still UNKNOWN after three reads exits 3"
check "$(calls | grep -c '^pr view')" "3" "pr-ready-to-merge: gives up after three reads"
check_contains "$OUT" "mergeable UNKNOWN, mergeStateStatus UNKNOWN — still computing after the whole retry schedule
draft: true" "pr-ready-to-merge: reports UNKNOWN rather than a guess, with the draft line"
check "$ERR" "pr-ready-to-merge: PR #7: mergeable is still UNKNOWN after 3 reads. GitHub has not finished computing the merge state." \
  "pr-ready-to-merge: the still-unknown message"

new_case merge-closed
echo MERGED >"$CASE/state"
run pr-ready-to-merge 7
check "$RC" "3" "pr-ready-to-merge: a PR that is not open exits 3"
check "$ERR" "pr-ready-to-merge: PR #7 is MERGED, not open. Merge readiness is only computed for an open PR." \
  "pr-ready-to-merge: the not-open message"
check "$(calls | grep -c '^pr view')" "1" "pr-ready-to-merge: a PR that is not open is read once"

new_case merge-unnamed-state
echo SOMETHING_NEW >"$CASE/merge-state"
run pr-ready-to-merge 7
check_contains "$OUT" "mergeStateStatus SOMETHING_NEW
" "pr-ready-to-merge: a state the table does not name carries no meaning"

# --- pr-merge-conflicts --------------------------------------------------
ORIGIN="$SANDBOX/origin.git"
SEED="$SANDBOX/seed"
CLONE="$SANDBOX/clone"
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
git init -q --bare "$ORIGIN"
git init -q -b main "$SEED"
printf 'one\ntwo\nthree\n' >"$SEED/file.txt"
echo keep >"$SEED/other.txt"
git -C "$SEED" add . && git -C "$SEED" commit -q -m base
git -C "$SEED" remote add origin "$ORIGIN"
git -C "$SEED" checkout -q -b feature
printf 'one\nFEATURE\nthree\n' >"$SEED/file.txt"
git -C "$SEED" commit -q -am feature
git -C "$SEED" checkout -q -b clean main
echo more >>"$SEED/other.txt"
git -C "$SEED" commit -q -am clean
git -C "$SEED" checkout -q --orphan unrelated
git -C "$SEED" rm -q -rf .
echo alone >"$SEED/alone.txt"
git -C "$SEED" add . && git -C "$SEED" commit -q -m unrelated
git -C "$SEED" checkout -q main
printf 'one\nMAIN\nthree\n' >"$SEED/file.txt"
git -C "$SEED" commit -q -am main
git -C "$SEED" push -q origin main feature clean unrelated
git clone -q "$ORIGIN" "$CLONE"
echo ".claude/" >"$CLONE/.git/info/exclude"

# run_conflicts <args...> -- run pr-merge-conflicts from $CLONE, with a
# case's own bin/ ahead of the stubs when it has one.
run_conflicts() {
  OUT=$(cd "$CLONE" && PATH="$CASE/bin:$SANDBOX/bin:$GITHUB_TOOLS_BIN:$PATH" STUB_DIR="$CASE" \
    /bin/bash "$BIN/pr-merge-conflicts" "$@" 2>"$CASE/stderr")
  RC=$?
  ERR=$(cat "$CASE/stderr")
}

new_case conflicts
echo feature >"$CASE/head"
before=$(git -C "$CLONE" status --porcelain)
run_conflicts 7
check "$RC" "0" "pr-merge-conflicts: exit 0 when conflicts are reported"
check "$(calls)" "repo view $SANDBOX/origin.git --json url --jq .url
pr view 7 --json headRefName,baseRefName --jq \"\\(.headRefName) \\(.baseRefName)\" --repo github.com/o/r" \
  "pr-merge-conflicts: reads head and base from the PR"
check_contains "$OUT" "PR #7: head feature, base main" "pr-merge-conflicts: names head and base"
check_contains "$OUT" "Conflicting files:
  file.txt" "pr-merge-conflicts: lists the conflicting file"
check_contains "$OUT" "+=======" "pr-merge-conflicts: prints the file's conflicting hunk"
check "$([ -e "$CLONE/.claude/worktrees/pr-merge-conflicts-7" ] && echo left || echo removed)" "removed" \
  "pr-merge-conflicts: the throwaway worktree is removed"
check "$(git -C "$CLONE" worktree list | wc -l | tr -d ' ')" "1" "pr-merge-conflicts: no worktree stays registered"
check "$(git -C "$CLONE" status --porcelain)" "$before" "pr-merge-conflicts: the clone's status is unchanged"

# A git whose per-file `diff` fails: a command the verb runs without
# handling it, inside a loop, after the worktree exists.
new_case conflicts-diff-fails
echo feature >"$CASE/head"
mkdir -p "$CASE/bin"
cat >"$CASE/bin/git" <<STUB
#!/usr/bin/env bash
case " \$* " in
  *' diff -- '*) echo "stub git: diff refused" >&2; exit 9 ;;
esac
exec "$(command -v git)" "\$@"
STUB
chmod +x "$CASE/bin/git"
run_conflicts 7
check "$RC" "1" "pr-merge-conflicts: an unhandled git failure exits 1, not git's 9"
check_contains "$ERR" "pr-merge-conflicts: \`git -C \"\$tree\" diff -- \"\$file\"\` failed (exit 9)" \
  "pr-merge-conflicts: the catalogue line names the failed git command"
check "$(git -C "$CLONE" worktree list | wc -l | tr -d ' ')" "1" \
  "pr-merge-conflicts: the worktree is removed after an unhandled failure too"

new_case conflicts-clean
echo clean >"$CASE/head"
run_conflicts 7
check "$RC" "0" "pr-merge-conflicts: a clean trial merge exits 0"
check_contains "$OUT" "The trial merge is clean: no conflicts with origin/main." "pr-merge-conflicts: says the merge is clean"

new_case conflicts-merge-refused
echo feature >"$CASE/head"
echo unrelated >"$CASE/base"
run_conflicts 7
check "$RC" "1" "pr-merge-conflicts: a merge that fails without a conflict exits 1"
check "$ERR" "fatal: refusing to merge unrelated histories
pr-merge-conflicts: the trial merge of origin/unrelated failed without leaving a conflicted file" \
  "pr-merge-conflicts: git's own error precedes the catalogue line"
check "$(git -C "$CLONE" worktree list | wc -l | tr -d ' ')" "1" "pr-merge-conflicts: a refused merge's worktree is removed"

new_case conflicts-leftover
echo feature >"$CASE/head"
git -C "$CLONE" worktree add -q --detach "$CLONE/.claude/worktrees/pr-merge-conflicts-7" origin/feature
git -C "$CLONE/.claude/worktrees/pr-merge-conflicts-7" merge -q --no-commit --no-ff origin/main >/dev/null 2>&1
run_conflicts 7
check "$RC" "0" "pr-merge-conflicts: an interrupted run's worktree is cleared first"
check_contains "$OUT" "  file.txt" "pr-merge-conflicts: the conflicts are still reported"
check "$(git -C "$CLONE" worktree list | wc -l | tr -d ' ')" "1" "pr-merge-conflicts: the leftover is gone too"

new_case conflicts-stale-registration
echo feature >"$CASE/head"
git -C "$CLONE" worktree add -q --detach "$CLONE/.claude/worktrees/pr-merge-conflicts-7" origin/feature
rm -rf "$CLONE/.claude/worktrees/pr-merge-conflicts-7"
run_conflicts 7
check "$RC" "0" "pr-merge-conflicts: a registration of its own path whose directory is gone is cleared"
check_contains "$OUT" "  file.txt" "pr-merge-conflicts: the conflicts are reported past a stale registration"
check "$(git -C "$CLONE" worktree list | wc -l | tr -d ' ')" "1" \
  "pr-merge-conflicts: the stale registration of its own path is gone"

# Another worktree's registration whose directory is gone may be one
# another agent is creating at this moment, so it stays registered.
new_case conflicts-other-stale-registration
echo feature >"$CASE/head"
git -C "$CLONE" worktree add -q --detach "$CLONE/.claude/worktrees/agent-elsewhere" origin/feature
rm -rf "$CLONE/.claude/worktrees/agent-elsewhere"
run_conflicts 7
check "$RC" "0" "pr-merge-conflicts: another worktree's stale registration does not stop the run"
check "$(git -C "$CLONE" worktree list | grep -c '/\.claude/worktrees/agent-elsewhere ')" "1" \
  "pr-merge-conflicts: another worktree's registration whose directory is gone stays registered"
git -C "$CLONE" worktree prune

# A PR of another repository is fetched from that repository's URL, which
# the clone's insteadOf points at a bare repository standing in for it.
OTHER="$SANDBOX/other.git"
git clone -q --bare "$ORIGIN" "$OTHER"
git -C "$CLONE" config url."$OTHER".insteadOf https://other.example/o2/r2.git
new_case conflicts-other-repo
echo feature >"$CASE/head"
origin_refs=$(git -C "$CLONE" for-each-ref refs/remotes)
run_conflicts 'other.example/o2/r2#7'
check "$RC" "0" "pr-merge-conflicts: exit 0 for a PR of another repository"
check "$(call_line 1)" "pr view 7 --json headRefName,baseRefName --jq \"\\(.headRefName) \\(.baseRefName)\" --repo other.example/o2/r2" \
  "pr-merge-conflicts: reads head and base from the repository the reference names"
check_contains "$OUT" "  file.txt" "pr-merge-conflicts: another repository's conflicts are reported"
check "$(git -C "$CLONE" for-each-ref refs/pr-merge-conflicts)" "" \
  "pr-merge-conflicts: the refs fetched from another repository are deleted"
check "$(git -C "$CLONE" for-each-ref refs/remotes)" "$origin_refs" \
  "pr-merge-conflicts: no remote-tracking ref changes for another repository's PR"

# Two other repositories' PR 7 must not fetch into the same refs, or one
# run's cleanup deletes the other's. A post-checkout hook, which the
# worktree add fires, records the refs each run holds at that point.
new_case conflicts-two-other-repos
echo feature >"$CASE/head"
git -C "$CLONE" config url."$OTHER".insteadOf https://third.example/o3/r3.git --add
mkdir -p "$CASE/hooks"
printf '#!/bin/sh\ngit for-each-ref --format="%%(refname)" refs/pr-merge-conflicts >>"%s"\n' \
  "$CASE/refs-seen" >"$CASE/hooks/post-checkout"
chmod +x "$CASE/hooks/post-checkout"
git -C "$CLONE" config core.hooksPath "$CASE/hooks"
run_conflicts 'other.example/o2/r2#7'
check "$RC" "0" "pr-merge-conflicts: one other repository's PR 7 runs"
mv "$CASE/refs-seen" "$CASE/refs-other"
run_conflicts 'third.example/o3/r3#7'
check "$RC" "0" "pr-merge-conflicts: a second other repository's PR 7 runs"
git -C "$CLONE" config --unset core.hooksPath
check "$(cat "$CASE/refs-other" "$CASE/refs-seen" | wc -l | tr -d ' ')" "4" \
  "pr-merge-conflicts: each run holds its head and base refs at the worktree add"
check "$(sort "$CASE/refs-other" "$CASE/refs-seen" | uniq -d)" "" \
  "pr-merge-conflicts: two other repositories' PR 7 fetch into distinct refs"

new_case conflicts-other-repo-clean
echo clean >"$CASE/head"
run_conflicts 'other.example/o2/r2#7'
check_contains "$OUT" "The trial merge is clean: no conflicts with main of other.example/o2/r2." \
  "pr-merge-conflicts: names another repository's base"

new_case conflicts-other-repo-own-leftover
echo feature >"$CASE/head"
git -C "$CLONE" worktree add -q --detach "$CLONE/.claude/worktrees/pr-merge-conflicts-7" origin/feature
run_conflicts 'other.example/o2/r2#7'
check "$RC" "0" "pr-merge-conflicts: another repository's PR 7 runs beside the checkout's own"
check "$([ -e "$CLONE/.claude/worktrees/pr-merge-conflicts-7" ] && echo kept || echo removed)" "kept" \
  "pr-merge-conflicts: another repository's PR 7 leaves the checkout's own PR 7 worktree alone"
git -C "$CLONE" worktree remove --force "$CLONE/.claude/worktrees/pr-merge-conflicts-7"

new_case conflicts-other-repo-leftover-fails
echo feature >"$CASE/head"
mkdir -p "$CLONE/.claude/worktrees/pr-merge-conflicts-other.example+o2+r2-7"
run_conflicts 'other.example/o2/r2#7'
check "$RC" "1" "pr-merge-conflicts: a leftover that is not a worktree fails the removal"
check "$(git -C "$CLONE" for-each-ref refs/pr-merge-conflicts)" "" \
  "pr-merge-conflicts: a failed leftover removal still deletes the refs fetched from another repository"
rmdir "$CLONE/.claude/worktrees/pr-merge-conflicts-other.example+o2+r2-7"

new_case conflicts-own-repo-by-reference
echo feature >"$CASE/head"
run_conflicts 'github.com/o/r#7'
check "$RC" "0" "pr-merge-conflicts: a reference naming the checkout's own repository merges from origin"
check "$(git -C "$CLONE" for-each-ref refs/pr-merge-conflicts)" "" \
  "pr-merge-conflicts: the checkout's own repository fetches no refs of the verb's own"

echo
if [ "$FAILURES" -eq 0 ]; then
  echo "all passed"
else
  echo "$FAILURES failed"
  exit 1
fi
