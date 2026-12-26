#!/usr/bin/env bash
#
# sdlc-orchestrate-cleanup-test.sh -- drive plugins/sdlc/bin/sdlc-orchestrate-cleanup,
# under the bash 3.2 macOS ships, against a primary clone of a local
# bare origin holding worktrees, branches, .claude/tmp/ scratch and a
# directory of session scratchpads, a home directory of Claude config
# directories recording the sessions that use them, with stub
# git-default-branch, gh, pr-view, pr-closing-issues, issue-view and
# sdlc-agent-result-persist executables and git-tools' own git-issue-branch first on PATH and a
# logging git wrapper in front of the real git: each scope's dry run
# printing what its real run acts on and removing nothing; --pr removing
# only the worktrees its state names an agent for -- whatever their HEAD,
# nested ones included -- and any other worktree under .claude/worktrees/
# holding its head branch, those agents' worktree-agent-<id> branches,
# its local head branch once its issues are closed and its issues'
# scratch; review state neither listed nor deleted in either scope
# without --review-state, and with it the PR's or every PR's deleted,
# --pr reading the agents before it deletes the review state; a branch
# checked out outside .claude/worktrees/ kept rather than failed; the
# primary clone detached off the head branch when another worktree holds
# the default branch; --all removing every worktree, every
# worktree-agent-<id> branch and closed issue branch and no other, all
# scratch and every scratchpad of the repository's dead sessions; which
# sessions are running, this repository's and the invoking one, by record,
# process, ancestry and start directory, across config directories; the
# scratchpads and .claude/tmp/ kept for a running session or for session
# files that prove nothing, and deleted under --scratchpad and --tmp, each
# leaving the rest alone; a scratchpad a transcript only quotes, one
# nested with the invoking session's own, one holding a scratchpad the run
# keeps and one whose path cannot be listed kept, and one under another
# temp root treated as any other;
# removal of a dirty, unpushed
# worktree; locked worktrees -- a live lock, a dead pid, a reused pid, a
# lock of another reason -- kept, with and without --stale-locks, and the
# worktree around a kept one; under --pr, the invoking session's live
# lock on a recorded agent's worktree released and that worktree removed,
# and every other live lock kept; the branches of kept worktrees and of
# open or unreadable issues kept, an open head branch the primary clone
# holds for the same reason in a dry run and a real run; scratch and
# scratchpads held back while a locked worktree remains, under --pr only
# for the PR's own; the primary
# clone switched to the default branch before any branch is deleted, in
# both scopes, and the fast-forward of the default branch there or in
# the worktree holding it; an action that fails while the rest carry on;
# an open PR, a PR in another repository and an unresolved default
# branch refused with nothing removed; that no run pushes to origin; and
# the usage errors.
#
# Needs git, perl and ps on PATH, and plugins/git-tools/bin/git-issue-branch and
# plugins/github-tools/bin/github-ref in the same checkout. Reaches no
# network.
#
# Usage: sdlc-orchestrate-cleanup-test.sh    (exit 0 when every case passes)

set -uo pipefail

TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT="$TEST_DIR/../bin/sdlc-orchestrate-cleanup"
ISSUE_BRANCH="$(cd "$TEST_DIR/../../git-tools/bin" && pwd)/git-issue-branch"
# github-ref, which the github-tools plugin puts on PATH beside this one.
GITHUB_TOOLS_BIN="$(cd "$TEST_DIR/../../github-tools/bin" && pwd)"
SANDBOX="$(mktemp -d "${TMPDIR:-/tmp}/sdlc-orchestrate-cleanup-test.XXXXXX")"
trap 'rm -rf "$SANDBOX"' EXIT
# The real path, so the paths git reports and the ones expected here
# are spelled alike.
SANDBOX=$(cd "$SANDBOX" && pwd -P)
# No state a run could reach is the user's own, whatever a stub misses.
export XDG_STATE_HOME="$SANDBOX/state"
FAILURES=0
PR='h.example/o/r#7'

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
REAL_GIT=$(command -v git)
ORIGIN="$SANDBOX/origin.git"
SEED="$SANDBOX/seed"
SERVE="$SANDBOX/serve"

# The origin: main, and the PR's head branch issue-7-feat with two
# commits, C1 and C2.
git init -q --bare "$ORIGIN"
git -C "$ORIGIN" symbolic-ref HEAD refs/heads/main
git init -q -b main "$SEED"
git -C "$SEED" remote add origin "$ORIGIN"
git -C "$SEED" commit -q --allow-empty -m base
BASE=$(git -C "$SEED" rev-parse HEAD)
git -C "$SEED" checkout -q -b issue-7-feat
git -C "$SEED" commit -q --allow-empty -m c1
C1=$(git -C "$SEED" rev-parse HEAD)
git -C "$SEED" commit -q --allow-empty -m c2
git -C "$SEED" push -q origin main issue-7-feat
git -C "$SEED" checkout -q main

# The stubs. git-default-branch prints serve/default and fails when it
# is absent. gh prints serve/repo-url for `repo view`. pr-view fails when
# serve/pr-view.fail exists, and otherwise prints the reference for --ref
# and serve/facts for anything else; pr-closing-issues prints
# serve/closing; and sdlc-agent-result-persist prints serve/list for
# --mode list and serve/agents for --mode print-agents, and logs
# --mode delete's --pr to serve/deleted, failing for the PR named in
# serve/delete.fail. issue-view prints issue <N>'s title line with the
# state in serve/issue-<N>, a title carrying parentheses of its own, and
# fails when that file is absent. Each logs its arguments to
# serve/<name>.args. git-issue-branch runs git-tools' own. The git
# wrapper logs every call to serve/git.log.
mkdir -p "$SANDBOX/bin"
cat >"$SANDBOX/bin/git-default-branch" <<EOF
#!/bin/sh
echo "\$*" >>"$SERVE/git-default-branch.args"
[ -f "$SERVE/default" ] || { echo "git-default-branch: stub: no default" >&2; exit 1; }
cat "$SERVE/default"
EOF
cat >"$SANDBOX/bin/gh" <<EOF
#!/bin/sh
echo "\$*" >>"$SERVE/gh.args"
cat "$SERVE/repo-url"
EOF
cat >"$SANDBOX/bin/pr-view" <<EOF
#!/bin/sh
echo "\$*" >>"$SERVE/pr-view.args"
[ ! -f "$SERVE/pr-view.fail" ] || { echo "pr-view: stub failure" >&2; exit 1; }
case "\$2" in
  --ref) echo "$PR" ;;
  *) cat "$SERVE/facts" ;;
esac
EOF
cat >"$SANDBOX/bin/pr-closing-issues" <<EOF
#!/bin/sh
echo "\$*" >>"$SERVE/pr-closing-issues.args"
cat "$SERVE/closing"
EOF
cat >"$SANDBOX/bin/sdlc-agent-result-persist" <<EOF
#!/bin/sh
echo "\$*" >>"$SERVE/sdlc-agent-result-persist.args"
case "\$2" in
  list) cat "$SERVE/list" ;;
  print-agents) cat "$SERVE/agents" ;;
  delete)
    if [ "\$4" = "\$(cat "$SERVE/delete.fail" 2>/dev/null)" ]; then
      echo "persist: stub refused \$4" >&2
      exit 2
    fi
    echo "\$4" >>"$SERVE/deleted"
    ;;
esac
EOF
cat >"$SANDBOX/bin/issue-view" <<EOF
#!/bin/sh
echo "\$*" >>"$SERVE/issue-view.args"
[ -f "$SERVE/issue-\$1" ] || { echo "issue-view: stub: no issue \$1" >&2; exit 1; }
printf '#%s A title (CLOSED soon)    (%s)\n' "\$1" "\$(cat "$SERVE/issue-\$1")"
EOF
printf '#!/bin/sh\nexec "%s" "$@"\n' "$ISSUE_BRANCH" >"$SANDBOX/bin/git-issue-branch"
cat >"$SANDBOX/bin/git" <<EOF
#!/bin/sh
echo "\$*" >>"$SERVE/git.log"
exec "$REAL_GIT" "\$@"
EOF
chmod +x "$SANDBOX/bin/"*

# The start time of this test's own shell -- a running process, and an
# ancestor of the script -- as a harness lock and a session record give it;
# a pid that has exited; and two running processes that are no ancestors of
# the script. This shell's pid under STALE_START reads as a reused pid.
LIVE_START=$(TZ=UTC LC_ALL=C ps -o lstart= -p "$$")
DEAD_PID=$(sh -c 'echo $$')
STALE_START='Mon Jan  1 00:00:00 2001'
sleep 600 >/dev/null 2>&1 &
OTHER_PID=$!
disown "$OTHER_PID"
sleep 600 >/dev/null 2>&1 &
THIRD_PID=$!
disown "$THIRD_PID"
trap 'kill "$OTHER_PID" "$THIRD_PID" 2>/dev/null; rm -rf "$SANDBOX"' EXIT
OTHER_START=$(TZ=UTC LC_ALL=C ps -o lstart= -p "$OTHER_PID")
THIRD_START=$(TZ=UTC LC_ALL=C ps -o lstart= -p "$THIRD_PID")

# record <config dir> <pid> <start> <session id> <cwd> <name> -- write a
# session record.
record() {
  mkdir -p "$1/sessions"
  printf '{"pid":%s,"procStart":"%s","sessionId":"%s","cwd":"%s","name":"%s"}\n' \
    "$2" "$3" "$4" "$5" "$6" >"$1/sessions/$2.json"
}

# environment <config dir> <session id> <form> <scratchpad> -- add to a
# session's transcript an environment entry as Claude Code writes it, naming
# the scratchpad in its snapshot, its rendered text or, for the <form>
# `both`, the two.
environment() {
  local snapshot='' line=''
  [ "$3" = rendered ] || snapshot=",\"scratchpadDirectory\":\"$4\""
  [ "$3" = snapshot ] || line=" - Scratchpad directory: $4 \\u2014 use it\\n"
  printf '{"type":"attachment","cwd":"/elsewhere","attachment":{"type":"environment","snapshot":{"platform":"darwin"%s}},"rendered":[{"content":"# Environment\\n - Platform: darwin\\n%s"}]}\n' \
    "$snapshot" "$line" >>"$1/projects/p/$2.jsonl"
}

# transcript <config dir> <session id> <cwd> <scratchpad>... -- write a
# session's transcript, started in <cwd> and later in another directory,
# naming each scratchpad in an environment entry of its own.
transcript() {
  local config=$1 id=$2 cwd=$3
  mkdir -p "$1/projects/p"
  printf '{"type":"summary","text":"\\"cwd\\""}\n{"type":"user","cwd":"%s"}\n' "$cwd" >"$1/projects/p/$2.jsonl"
  shift 3
  while [ "$#" -gt 0 ]; do
    environment "$config" "$id" both "$1"
    shift
  done
}

# quote <config dir> <session id> <scratchpad> -- add to a session's
# transcript entries that quote another session's environment: a tool
# result, a message, a queue entry, a system entry, an attachment of
# another type and an environment attachment on an entry of another type.
quote() {
  local line=" - Scratchpad directory: $3 \\u2014 use it\\n"
  {
    printf '{"type":"user","message":{"content":[{"type":"tool_result","content":"%s"}]},"toolUseResult":{"type":"environment","stdout":"%s"}}\n' "$line" "$line"
    printf '{"type":"assistant","message":{"content":[{"type":"text","text":"%s"}]}}\n' "$line"
    printf '{"type":"queue-operation","content":"%s"}\n' "$line"
    printf '{"type":"system","text":"%s"}\n' "$line"
    printf '{"type":"attachment","attachment":{"type":"file","content":"%s","snapshot":{"scratchpadDirectory":"%s"}},"rendered":[{"content":"%s"}]}\n' "$line" "$3" "$line"
    printf '{"type":"user","attachment":{"type":"environment","snapshot":{"scratchpadDirectory":"%s"}}}\n' "$3"
  } >>"$1/projects/p/$2.jsonl"
}

# build <case> -- a fresh primary clone, PRIMARY, with origin's main one
# commit ahead of it, holding:
#   .claude/worktrees/agent-a    on issue-7-feat, dirty, one commit
#                                unpushed
#   .claude/worktrees/agent-b    detached at main, on none of the PR's
#                                commits
#   .claude/worktrees/agent-b/.claude/worktrees/agent-n
#                                nested, detached at C1
#   .claude/worktrees/agent-c    on worktree-agent-c, at main
#   .claude/worktrees/agent-d    detached at main
#   branches main, issue-7-feat, other-branch, worktree-agent-b,
#   worktree-agent-c
#   .claude/tmp/issue-7, .claude/tmp/task-17, .claude/tmp/other-9
# and SESSIONS holding s1/scratchpad -- this session's, PAD -- and
# s2/scratchpad, s3/scratchpad and s2/tasks. No worktree is locked. HOMEDIR
# holds the config directory CONFIG, ~/.claude, recording this session, i1,
# as running under this test's shell, with a transcript naming PAD, and
# transcripts of two dead sessions of PRIMARY, d2 and d3, naming the other
# two scratchpads. The
# stubs serve a merged PR of this checkout's repository closing issue 7,
# closed, whose state names the agents a, b, n and x -- x with no
# worktree -- review state for PRs 7 and 8, and main as the default
# branch.
build() {
  CASE="$SANDBOX/$1"
  PRIMARY="$CASE/primary"
  WT="$PRIMARY/.claude/worktrees"
  SESSIONS="$CASE/sessions"
  PAD="$SESSIONS/s1/scratchpad"
  git clone -q "$ORIGIN" "$PRIMARY"
  git -C "$PRIMARY" branch -q issue-7-feat origin/issue-7-feat
  git -C "$PRIMARY" branch -q other-branch
  git -C "$PRIMARY" branch -q worktree-agent-b
  git -C "$PRIMARY" worktree add -q "$WT/agent-a" issue-7-feat
  echo dirty >"$WT/agent-a/dirty.txt"
  git -C "$WT/agent-a" commit -q --allow-empty -m unpushed
  echo more >"$WT/agent-a/more.txt"
  git -C "$PRIMARY" worktree add -q --detach "$WT/agent-b" main
  git -C "$PRIMARY" worktree add -q --detach "$WT/agent-b/.claude/worktrees/agent-n" "$C1"
  git -C "$PRIMARY" worktree add -q -b worktree-agent-c "$WT/agent-c" main
  git -C "$PRIMARY" worktree add -q --detach "$WT/agent-d" main
  mkdir -p "$PRIMARY/.claude/tmp/issue-7" "$PRIMARY/.claude/tmp/task-17"
  echo x >"$PRIMARY/.claude/tmp/other-9"
  mkdir -p "$PAD" "$SESSIONS/s2/scratchpad" "$SESSIONS/s3/scratchpad" "$SESSIONS/s2/tasks"

  HOMEDIR="$CASE/home"
  CONFIG="$HOMEDIR/.claude"
  record "$CONFIG" "$$" "$LIVE_START" i1 "$PRIMARY" me
  transcript "$CONFIG" i1 "$PRIMARY" "$PAD"
  transcript "$CONFIG" d2 "$PRIMARY" "$SESSIONS/s2/scratchpad"
  transcript "$CONFIG" d3 "$PRIMARY" "$SESSIONS/s3/scratchpad"

  git -C "$SEED" commit -q --allow-empty -m "main advances ($1)"
  git -C "$SEED" push -q origin main
  ORIGIN_MAIN=$(git -C "$SEED" rev-parse HEAD)

  rm -rf "$SERVE"
  mkdir -p "$SERVE"
  echo main >"$SERVE/default"
  echo https://h.example/o/r >"$SERVE/repo-url"
  printf 'MERGED\nissue-7-feat\n' >"$SERVE/facts"
  echo "PR $PR closes issues 7" >"$SERVE/closing"
  echo CLOSED >"$SERVE/issue-7"
  printf 'a\nb\nn\nx\n' >"$SERVE/agents"
  printf '%s\n%s\n' "$PR" 'h.example/o/r#8' >"$SERVE/list"
  ORIGIN_REFS=$(git -C "$ORIGIN" for-each-ref)
}

# run <arg>... -- run the script from PRIMARY with the stubs first on
# PATH, HOMEDIR as the home directory and CONFIG_DIR, when set, as
# $CLAUDE_CONFIG_DIR; leaves OUT, ERR, RC.
CONFIG_DIR=
run() {
  OUT=$(cd "$PRIMARY" && HOME="$HOMEDIR" CLAUDE_CONFIG_DIR="$CONFIG_DIR" PATH="$SANDBOX/bin:$GITHUB_TOOLS_BIN:$PATH" /bin/bash "$SCRIPT" "$@" 2>"$SANDBOX/stderr")
  RC=$?
  ERR=$(cat "$SANDBOX/stderr")
}

# snapshot -- what a run could remove: the worktrees, the branches, the
# scratch, the scratchpads and the review state deleted.
snapshot() {
  git -C "$PRIMARY" worktree list --porcelain | grep '^worktree '
  git -C "$PRIMARY" for-each-ref --format='%(refname)' refs/heads/
  ls -A "$PRIMARY/.claude/tmp" 2>/dev/null
  ls -d "$SESSIONS"/*/* 2>/dev/null
  cat "$SERVE/deleted" 2>/dev/null
}

# branches -- the local branches, one line.
branches() {
  git -C "$PRIMARY" for-each-ref --format='%(refname:lstrip=2)' refs/heads/ | tr '\n' ' '
}

# untouched_origin <label> -- origin's refs are what build left, and no
# git call the script made pushed.
untouched_origin() {
  check "$(git -C "$ORIGIN" for-each-ref)" "$ORIGIN_REFS" "$1: origin's refs are unchanged"
  check "$(grep -cw push "$SERVE/git.log")" "0" "$1: no git push ran"
}

check "$([ -x "$SCRIPT" ] && echo yes)" "yes" "sdlc-orchestrate-cleanup is executable"

# --- --pr ---------------------------------------------------------------
build pr
EXPECTED="remove worktree $WT/agent-b/.claude/worktrees/agent-n
remove worktree $WT/agent-b
remove worktree $WT/agent-a
delete branch issue-7-feat
delete branch worktree-agent-b
remove scratch $PRIMARY/.claude/tmp/issue-7"
BEFORE=$(snapshot)
run --pr 7 --dry-run
check "$RC" "0" "--pr dry run: exit 0"
check "$OUT" "$(printf '%s\n' "$EXPECTED" | sed 's/^/would-/')" "--pr dry run: every item as would-<action>, no review-state line"
check "$(snapshot)" "$BEFORE" "--pr dry run: nothing removed"
check "$(git -C "$PRIMARY" rev-parse main)" "$BASE" "--pr dry run: the default branch is not pulled"
check "$(grep -cE 'fetch|pull|switch|prune|remove|unlock|branch -D' "$SERVE/git.log")" "0" \
  "--pr dry run: no git call acts"
check "$(awk '{print $2}' "$SERVE/sdlc-agent-result-persist.args" | tr '\n' ' ')" "print-agents " \
  "--pr dry run: review state is neither listed nor deleted, only the agents read"

rm -f "$SERVE/sdlc-agent-result-persist.args" "$SERVE/gh.args"
run --pr 7
check "$RC" "0" "--pr: exit 0"
check "$OUT" "$EXPECTED" "--pr: the dry run's items, acted on"
check "$([ -f "$SERVE/deleted" ] && echo deleted)" "" "--pr: no review state is deleted"
check "$(sed -n 1p "$SERVE/pr-view.args")" "7 --ref" "--pr: the PR is resolved to its reference"
check "$(cat "$SERVE/gh.args")" "repo view $ORIGIN --json url --jq .url" \
  "--pr: this checkout's repository comes from gh repo view of origin's URL"
check "$(cat "$SERVE/sdlc-agent-result-persist.args")" "--mode print-agents --pr $PR" \
  "--pr: the agents are read for the PR's reference, and review state is neither listed nor deleted"
check "$([ -e "$WT/agent-a" ] || [ -e "$WT/agent-b" ] && echo left)" "" \
  "--pr: the agents' worktrees are gone, dirty, unpushed and off the PR's commits included"
check "$([ -d "$WT/agent-c" ] && [ -d "$WT/agent-d" ] && echo kept)" "kept" \
  "--pr: worktrees of agents the PR's state does not name are kept, one at the same HEAD as a removed one"
check "$(git -C "$PRIMARY" worktree list --porcelain | grep -c '^worktree ')" "3" "--pr: three worktrees remain registered"
check "$(branches)" "main other-branch worktree-agent-c " "--pr: only the head branch and the agents' branches are deleted"
check "$(printf '%s ' "$PRIMARY/.claude/tmp/"*)" "$PRIMARY/.claude/tmp/other-9 $PRIMARY/.claude/tmp/task-17 " \
  "--pr: only the closed issue's scratch is removed"
check "$(printf '%s ' "$SESSIONS"/*/*)" "$PAD $SESSIONS/s2/scratchpad $SESSIONS/s2/tasks $SESSIONS/s3/scratchpad " \
  "--pr: no scratchpad is touched"
check "$(git -C "$PRIMARY" rev-parse main)" "$ORIGIN_MAIN" "--pr: the default branch is fast-forwarded in place"
untouched_origin "--pr"

# --- --pr --review-state -----------------------------------------------------
build pr-review-state
EXPECTED="delete review-state $PR
remove worktree $WT/agent-b/.claude/worktrees/agent-n
remove worktree $WT/agent-b
remove worktree $WT/agent-a
delete branch issue-7-feat
delete branch worktree-agent-b
remove scratch $PRIMARY/.claude/tmp/issue-7"
BEFORE=$(snapshot)
run --review-state --pr 7 --dry-run
check "$RC" "0" "--pr --review-state dry run: exit 0"
check "$OUT" "$(printf '%s\n' "$EXPECTED" | sed 's/^/would-/')" \
  "--pr --review-state dry run: every item as would-<action>, the review state included"
check "$(snapshot)" "$BEFORE" "--pr --review-state dry run: nothing removed"

rm -f "$SERVE/sdlc-agent-result-persist.args"
run --pr 7 --review-state
check "$RC" "0" "--pr --review-state: exit 0"
check "$OUT" "$EXPECTED" "--pr --review-state: the dry run's items, acted on"
check "$(cat "$SERVE/deleted")" "$PR" "--pr --review-state: only the PR's review state is deleted"
check "$(awk '{print $2}' "$SERVE/sdlc-agent-result-persist.args" | tr '\n' ' ')" "print-agents list delete " \
  "--pr --review-state: the PR's agents are read before its review state is deleted"
check "$(sed -n 2p "$SERVE/sdlc-agent-result-persist.args")" "--mode list h.example/o/r" \
  "--pr --review-state: review state is listed for the PR's repository"
check "$(branches)" "main other-branch worktree-agent-c " "--pr --review-state: only the head branch and the agents' branches are deleted"

# --- --pr with the head branch checked out in the primary clone ------------
build pr-switch
git -C "$WT/agent-a" checkout -q --detach
git -C "$PRIMARY" checkout -q issue-7-feat
run --pr 7
check "$RC" "0" "--pr, head branch in the primary clone: exit 0"
check "$([ -e "$WT/agent-a" ] && echo left)" "" "--pr: an agent's worktree at a detached HEAD is removed"
check_contains "$OUT" "delete branch issue-7-feat
delete branch worktree-agent-b" "--pr, head branch in the primary clone: its deletion does not fail"
check "$(branches)" "main other-branch worktree-agent-c " "--pr, head branch in the primary clone: the head branch is deleted"
check "$(git -C "$PRIMARY" rev-parse --abbrev-ref HEAD)" "main" \
  "--pr, head branch in the primary clone: the primary clone is on the default branch"
check "$(git -C "$PRIMARY" rev-parse main)" "$ORIGIN_MAIN" "--pr, head branch in the primary clone: and it is pulled"
check "$(grep -n -e '^-C [^ ]* switch main' -e '^-C [^ ]* branch -D' "$SERVE/git.log" | sed -n 1p | cut -d' ' -f3)" \
  "switch" "--pr, head branch in the primary clone: the switch runs before any branch is deleted"

# --- --pr with the head branch in a worktree no recorded agent ran in -----
build pr-unrecorded
git -C "$WT/agent-a" checkout -q --detach
git -C "$PRIMARY" worktree add -q "$WT/manual" issue-7-feat
run --pr 7 --dry-run
check_contains "$OUT" "would-remove worktree $WT/manual" "--pr, head branch in an unrecorded worktree, dry run: the worktree is listed"
check_contains "$OUT" "would-delete branch issue-7-feat" "--pr, head branch in an unrecorded worktree, dry run: and the branch"
run --pr 7
check "$RC" "0" "--pr, head branch in an unrecorded worktree: exit 0"
check_contains "$OUT" "remove worktree $WT/manual" "--pr, head branch in an unrecorded worktree: the worktree is removed"
check "$([ -e "$WT/manual" ] && echo left)" "" "--pr, head branch in an unrecorded worktree: its directory is gone"
check "$(branches)" "main other-branch worktree-agent-c " "--pr, head branch in an unrecorded worktree: the head branch is deleted"
check "$([ -d "$WT/agent-c" ] && [ -d "$WT/agent-d" ] && echo kept)" "kept" \
  "--pr, head branch in an unrecorded worktree: unrecorded worktrees off the PR's branches are kept"

# --- --pr with the head branch in the primary clone, main held elsewhere ---
build pr-detach
git -C "$WT/agent-a" checkout -q --detach
git -C "$PRIMARY" checkout -q issue-7-feat
git -C "$PRIMARY" worktree add -q "$CASE/main-wt" main
run --pr 7 --dry-run
check_contains "$OUT" "would-delete branch issue-7-feat" "--pr, primary clone on the head branch, main held elsewhere, dry run: the branch is listed"
run --pr 7
check "$RC" "0" "--pr, primary clone on the head branch, main held elsewhere: exit 0"
check "$(printf '%s\n' "$OUT" | grep -c '^failed')" "0" "--pr, primary clone on the head branch, main held elsewhere: nothing fails"
check "$(branches)" "main other-branch worktree-agent-c " \
  "--pr, primary clone on the head branch, main held elsewhere: the head branch is deleted"
check "$(git -C "$PRIMARY" rev-parse --abbrev-ref HEAD)" "HEAD" \
  "--pr, primary clone on the head branch, main held elsewhere: the primary clone is detached"
check "$(git -C "$CASE/main-wt" rev-parse HEAD)" "$ORIGIN_MAIN" \
  "--pr, primary clone on the head branch, main held elsewhere: main is pulled in its worktree"

# --- a branch checked out outside .claude/worktrees/ is kept ---------------
build keep
git -C "$WT/agent-a" checkout -q --detach
git -C "$PRIMARY" worktree add -q "$CASE/head-wt" issue-7-feat
run --pr 7 --dry-run
check_contains "$OUT" "would-keep branch issue-7-feat: checked out at $CASE/head-wt" \
  "kept branch, dry run: listed as would-keep"
run --pr 7
check "$RC" "0" "kept branch: exit 0"
check_contains "$OUT" "keep branch issue-7-feat: checked out at $CASE/head-wt" "kept branch: reported as kept"
check "$(printf '%s\n' "$OUT" | grep -c -e '^failed' -e '^delete branch issue-7-feat')" "0" \
  "kept branch: neither deleted nor failed"
check "$(branches)" "issue-7-feat main other-branch worktree-agent-c " "kept branch: the branch is still there"
check "$([ -d "$CASE/head-wt" ] && echo kept)" "kept" "kept branch: the worktree outside .claude/worktrees/ is not removed"
run --all --own-scratchpad "$PAD"
check "$RC" "0" "kept branch, --all: exit 0"
check_contains "$OUT" "keep branch issue-7-feat: checked out at $CASE/head-wt" "kept branch, --all: reported as kept"
check "$(branches)" "issue-7-feat main other-branch " \
  "kept branch, --all: every other worktree-agent-<id> and issue branch is deleted"

# --- --pr refusals --------------------------------------------------------
build open
printf 'OPEN\nissue-7-feat\n' >"$SERVE/facts"
BEFORE=$(snapshot)
run --pr 7
check "$RC:$OUT" "3:" "open PR: exit 3, nothing on stdout"
check_contains "$ERR" "PR $PR is open; nothing was removed" "open PR: stderr says so"
check "$(snapshot)" "$BEFORE" "open PR: nothing removed"
run --pr 7 --dry-run
check "$RC:$OUT" "3:" "open PR, dry run: exit 3, nothing on stdout"

printf 'MERGED\nissue-7-feat\n' >"$SERVE/facts"
echo https://h.example/o/other >"$SERVE/repo-url"
rm -f "$SERVE/sdlc-agent-result-persist.args" "$SERVE/git.log"
run --pr 7
check "$RC:$OUT" "5:" "another repository's PR: exit 5, nothing on stdout"
check_contains "$ERR" "PR $PR is not in this checkout's repository, h.example/o/other; nothing was removed" \
  "another repository's PR: stderr names both repositories"
check "$(snapshot)" "$BEFORE" "another repository's PR: nothing removed"
check "$([ -f "$SERVE/sdlc-agent-result-persist.args" ] && echo ran)" "" \
  "another repository's PR: no review state is read"
check "$(grep -cE 'switch|remove|branch -D' "$SERVE/git.log")" "0" "another repository's PR: no git call acts"
run --pr 7 --dry-run
check "$RC:$OUT" "5:" "another repository's PR, dry run: exit 5, nothing on stdout"
echo https://H.example/O/R/ >"$SERVE/repo-url"
run --pr 7 --dry-run
check "$RC" "0" "this repository spelled in another case: the PR is this checkout's"
echo https://h.example/o/r >"$SERVE/repo-url"

rm -f "$SERVE/default"
run --pr 7
check "$RC:$OUT" "4:" "no default branch: exit 4, nothing on stdout"
check_contains "$ERR" "git-default-branch named no default branch; nothing was removed" "no default branch: stderr says so"
check_contains "$ERR" "git-default-branch: stub: no default" "no default branch: git-default-branch's own error passes through"
check "$(snapshot)" "$BEFORE" "no default branch: nothing removed"
rm -f "$SERVE/sdlc-agent-result-persist.args" "$SERVE/git.log"
run --all --own-scratchpad "$PAD"
check "$RC" "4" "no default branch, --all: exit 4"
check "$([ -f "$SERVE/sdlc-agent-result-persist.args" ] || [ -f "$SERVE/git.log" ] && echo ran)" "" \
  "no default branch: nothing past it ran"

echo main >"$SERVE/default"
touch "$SERVE/pr-view.fail"
run --pr 7
check "$RC:$OUT" "1:" "pr-view fails: exit 1, nothing on stdout"
check_contains "$ERR" "pr-view 7 --ref failed" "pr-view fails: stderr names the call"
check "$(snapshot)" "$BEFORE" "pr-view fails: nothing removed"

# --- the fast-forward where a worktree holds the default branch -------------
build in-place
git -C "$PRIMARY" checkout -q --detach
git -C "$PRIMARY" worktree add -q "$CASE/main-wt" main
run --pr 7
check "$RC" "0" "default branch held elsewhere: exit 0"
check "$(git -C "$CASE/main-wt" rev-parse HEAD)" "$ORIGIN_MAIN" "default branch held elsewhere: pulled in that worktree"
check "$(git -C "$PRIMARY" rev-parse --abbrev-ref HEAD)" "HEAD" "default branch held elsewhere: the primary clone is not switched"

# --- --all ----------------------------------------------------------------
build all
EXPECTED="remove worktree $WT/agent-d
remove worktree $WT/agent-c
remove worktree $WT/agent-b/.claude/worktrees/agent-n
remove worktree $WT/agent-b
remove worktree $WT/agent-a
delete branch issue-7-feat
delete branch worktree-agent-b
delete branch worktree-agent-c
remove scratch $PRIMARY/.claude/tmp/issue-7
remove scratch $PRIMARY/.claude/tmp/other-9
remove scratch $PRIMARY/.claude/tmp/task-17
keep scratchpad $PAD: this session's own
remove scratchpad $SESSIONS/s2/scratchpad
remove scratchpad $SESSIONS/s3/scratchpad"
BEFORE=$(snapshot)
run --all --own-scratchpad "$PAD/" --dry-run
check "$RC" "0" "--all dry run: exit 0"
check "$OUT" "$(printf '%s\n' "$EXPECTED" | sed 's/^/would-/')" "--all dry run: every item as would-<action>, no review-state line"
check "$(snapshot)" "$BEFORE" "--all dry run: nothing removed"
check "$([ -f "$SERVE/sdlc-agent-result-persist.args" ] && echo ran)" "" "--all dry run: review state is neither listed nor deleted"

run --all --own-scratchpad "$PAD"
check "$RC" "0" "--all: exit 0"
check "$OUT" "$EXPECTED" "--all: the dry run's items, acted on"
check "$([ -f "$SERVE/sdlc-agent-result-persist.args" ] && echo ran)" "" "--all: review state is neither listed nor deleted"
check "$(git -C "$PRIMARY" worktree list --porcelain | grep -c '^worktree ')" "1" "--all: only the primary clone remains"
check "$([ -e "$WT" ] && ls -A "$WT")" "" "--all: no worktree directory is left"
check "$(branches)" "main other-branch " "--all: only the default branch and a branch of neither kind are left"
check "$(ls -A "$PRIMARY/.claude/tmp")" "" "--all: all scratch is removed"
check "$(printf '%s ' "$SESSIONS"/*/*)" "$PAD $SESSIONS/s2/tasks " "--all: only this session's scratchpad, and no other session file, is left"
check "$(git -C "$PRIMARY" rev-parse main)" "$ORIGIN_MAIN" "--all: the default branch is fast-forwarded"
untouched_origin "--all"

# --- --all --review-state ----------------------------------------------------
build all-review-state
RS_EXPECTED="delete review-state $PR
delete review-state h.example/o/r#8"
run --all --review-state --own-scratchpad "$PAD" --dry-run
check "$RC" "0" "--all --review-state dry run: exit 0"
check "$(printf '%s\n' "$OUT" | grep ' review-state ')" "$(printf '%s\n' "$RS_EXPECTED" | sed 's/^/would-/')" \
  "--all --review-state dry run: every PR's review state as would-delete"
check "$([ -f "$SERVE/deleted" ] && echo deleted)" "" "--all --review-state dry run: no review state is deleted"
check "$(cat "$SERVE/sdlc-agent-result-persist.args")" "--mode list" \
  "--all --review-state dry run: review state is listed for this repository, and nothing else is read"
run --review-state --all --own-scratchpad "$PAD"
check "$RC" "0" "--all --review-state: exit 0"
check "$(printf '%s\n' "$OUT" | sed -n 1,2p)" "$RS_EXPECTED" "--all --review-state: the review state is deleted first"
check "$(cat "$SERVE/deleted" | tr '\n' ' ')" "$PR h.example/o/r#8 " "--all --review-state: every PR's review state is deleted"
check "$(branches)" "main other-branch " "--all --review-state: only the default branch and a branch of neither kind are left"

# --- an action that fails, and the switch to the default branch -------------
build failing
git -C "$PRIMARY" checkout -q worktree-agent-b
echo 'h.example/o/r#8' >"$SERVE/delete.fail"
run --all --own-scratchpad "$PAD" --review-state
check "$RC" "1" "a failed action: exit 1"
check_contains "$OUT" "delete review-state h.example/o/r#8
failed delete review-state h.example/o/r#8: persist: stub refused h.example/o/r#8
remove worktree" "a failed action: its failure line quotes the error, and the run goes on"
check_contains "$OUT" "remove scratchpad $SESSIONS/s3/scratchpad" "a failed action: the last item is still acted on"
check "$(printf '%s\n' "$OUT" | grep -c '^failed')" "1" "a failed action: no other action fails"
check_contains "$OUT" "delete branch worktree-agent-b
delete branch worktree-agent-c" "switch: the branch the primary clone had checked out is deleted without failing"
check "$(branches)" "main other-branch " "switch: every worktree-agent-<id> and issue branch is deleted"
check "$(git -C "$PRIMARY" rev-parse --abbrev-ref HEAD)" "main" "switch: the primary clone is switched to the default branch"
check "$(git -C "$PRIMARY" rev-parse main)" "$ORIGIN_MAIN" "switch: and pulled"
untouched_origin "a failed action"

# --- locked worktrees -----------------------------------------------------
# lock_all -- lock agent-a live, agent-c with a dead pid, agent-d with a
# reused pid, and the nested agent-n with a reason of another shape.
lock_all() {
  git -C "$PRIMARY" worktree lock --reason "claude agent agent-a (pid $$ start $LIVE_START)" "$WT/agent-a"
  git -C "$PRIMARY" worktree lock --reason "claude agent agent-c (pid $DEAD_PID start Mon Jan  1 00:00:00 2001)" "$WT/agent-c"
  git -C "$PRIMARY" worktree lock --reason "claude agent agent-d (pid $$ start Mon Jan  1 00:00:00 2001)" "$WT/agent-d"
  git -C "$PRIMARY" worktree lock --reason "held by hand" "$WT/agent-b/.claude/worktrees/agent-n"
}

# locks -- the locked worktrees, one line.
locks() {
  git -C "$PRIMARY" worktree list --porcelain | awk '/^worktree /{p=$2} /^locked/{print p}' | tr '\n' ' '
}

build locks
lock_all
LOCKED_BEFORE=$(locks)
EXPECTED="keep worktree $WT/agent-d: locked
keep worktree $WT/agent-c: locked
keep worktree $WT/agent-b/.claude/worktrees/agent-n: locked
keep worktree $WT/agent-b: holds worktree $WT/agent-b/.claude/worktrees/agent-n
keep worktree $WT/agent-a: locked by running pid $$
keep branch issue-7-feat: worktree $WT/agent-a is kept
keep branch worktree-agent-b: worktree $WT/agent-b is kept
keep branch worktree-agent-c: worktree $WT/agent-c is kept
keep .claude/tmp: 4 locked worktree(s)
keep scratchpads: 4 locked worktree(s)"
BEFORE=$(snapshot)
run --all --own-scratchpad "$PAD" --dry-run
check "$RC" "0" "locks, --all dry run: exit 0"
check "$OUT" "$(printf '%s\n' "$EXPECTED" | sed 's/^/would-/')" "locks, --all dry run: every keep as would-keep"
run --all --own-scratchpad "$PAD"
check "$RC" "0" "locks, --all: exit 0, a keep being no failure"
check "$OUT" "$EXPECTED" "locks, --all: every locked worktree kept whatever its lock, the one around a kept one too"
check "$(snapshot)" "$BEFORE" "locks, --all: no worktree, branch, scratch or scratchpad is removed"
check "$(locks)" "$LOCKED_BEFORE" "locks, --all: every lock is still in place"
check "$(grep -cE 'worktree (unlock|remove)' "$SERVE/git.log")" "0" "locks, --all: no worktree is unlocked or removed"
untouched_origin "locks, --all"

build stale-locks
lock_all
EXPECTED="would-remove worktree $WT/agent-d
would-remove worktree $WT/agent-c
would-keep worktree $WT/agent-b/.claude/worktrees/agent-n: locked
would-keep worktree $WT/agent-b: holds worktree $WT/agent-b/.claude/worktrees/agent-n
would-keep worktree $WT/agent-a: locked by running pid $$
would-keep branch issue-7-feat: worktree $WT/agent-a is kept
would-keep branch worktree-agent-b: worktree $WT/agent-b is kept
would-delete branch worktree-agent-c
would-keep .claude/tmp: 2 locked worktree(s)
would-keep scratchpads: 2 locked worktree(s)"
run --all --own-scratchpad "$PAD" --stale-locks --dry-run
check "$RC" "0" "--stale-locks, --all dry run: exit 0"
check "$OUT" "$EXPECTED" "--stale-locks, --all dry run: the stale locks' worktrees listed for removal, the rest kept"
run --stale-locks --all --own-scratchpad "$PAD"
check "$RC" "0" "--stale-locks, --all: exit 0"
check "$OUT" "$(printf '%s\n' "$EXPECTED" | sed 's/^would-//')" "--stale-locks, --all: the dry run's items, acted on"
check "$([ -e "$WT/agent-c" ] || [ -e "$WT/agent-d" ] && echo left)" "" \
  "--stale-locks, --all: the dead pid's and the reused pid's worktrees are removed"
check "$(locks)" "$WT/agent-a $WT/agent-b/.claude/worktrees/agent-n " \
  "--stale-locks, --all: the live lock and the lock of another reason are kept"
check "$(branches)" "issue-7-feat main other-branch worktree-agent-b " \
  "--stale-locks, --all: only the removed worktree's branch is deleted"
check "$(printf '%s ' "$PRIMARY/.claude/tmp/"*)" \
  "$PRIMARY/.claude/tmp/issue-7 $PRIMARY/.claude/tmp/other-9 $PRIMARY/.claude/tmp/task-17 " \
  "--stale-locks, --all: .claude/tmp/ is kept while a locked worktree remains"
check "$(printf '%s ' "$SESSIONS"/*/*)" "$PAD $SESSIONS/s2/scratchpad $SESSIONS/s2/tasks $SESSIONS/s3/scratchpad " \
  "--stale-locks, --all: the scratchpads are kept while a locked worktree remains"

build stale-only
git -C "$PRIMARY" worktree lock --reason "claude agent agent-c (pid $DEAD_PID start Mon Jan  1 00:00:00 2001)" "$WT/agent-c"
run --all --own-scratchpad "$PAD" --stale-locks
check "$RC" "0" "--stale-locks, only a stale lock: exit 0"
check "$(git -C "$PRIMARY" worktree list --porcelain | grep -c '^worktree ')" "1" \
  "--stale-locks, only a stale lock: only the primary clone remains"
check "$(ls -A "$PRIMARY/.claude/tmp")" "" "--stale-locks, only a stale lock: all scratch is removed, no locked worktree remaining"
check "$(printf '%s ' "$SESSIONS"/*/*)" "$PAD $SESSIONS/s2/tasks " \
  "--stale-locks, only a stale lock: and every other scratchpad"

# Each case below runs once without --stale-locks and once with it, to
# the same outcome.
for flag in "" --stale-locks; do
  with=${flag:+ $flag}

  # --- issue branches under --all -------------------------------------------
  build "issue-branches$flag"
  git -C "$PRIMARY" branch -q issue-9-open
  git -C "$PRIMARY" branch -q issue-11-unread
  git -C "$PRIMARY" branch -q issue-7-12-pair
  echo OPEN >"$SERVE/issue-9"
  echo CLOSED >"$SERVE/issue-12"
  run --all --own-scratchpad "$PAD" ${flag:+"$flag"}
  check "$RC" "0" "issue branches, --all$with: exit 0"
  check "$(printf '%s\n' "$OUT" | grep ' branch ')" "keep branch issue-11-unread: issue #11 is open
delete branch issue-7-12-pair
delete branch issue-7-feat
keep branch issue-9-open: issue #9 is open
delete branch worktree-agent-b
delete branch worktree-agent-c" \
    "issue branches, --all$with: all-closed issue branches deleted, open and unreadable ones kept"
  check "$(branches)" "issue-11-unread issue-9-open main other-branch " "issue branches, --all$with: the kept branches remain"
  check "$(sort "$SERVE/issue-view.args" | tr '\n' ' ')" "11 12 7 9 " "issue branches, --all$with: each issue is read once"

  # --- --pr and the head branch's issues -------------------------------------
  build "pr-open-issue$flag"
  echo OPEN >"$SERVE/issue-7"
  git -C "$PRIMARY" branch -q issue-12-other
  echo CLOSED >"$SERVE/issue-12"
  run --pr 7 ${flag:+"$flag"}
  check "$RC" "0" "--pr$with, head branch's issue open: exit 0"
  check_contains "$OUT" "remove worktree $WT/agent-a
keep branch issue-7-feat: issue #7 is open
delete branch worktree-agent-b" "--pr$with, head branch's issue open: the PR's worktree goes, the head branch is kept"
  check "$(branches)" "issue-12-other issue-7-feat main other-branch worktree-agent-c " \
    "--pr$with, head branch's issue open: no other issue branch is deleted, closed or not"
  check "$(cat "$SERVE/issue-view.args")" "7" "--pr$with: only the head branch's issues are read"

  # --- --pr, an open head branch in the primary clone, main held elsewhere ---
  # No move off the branch is attempted, so the real run keeps it for its
  # open issue, as the dry run does.
  build "pr-open-primary$flag"
  echo OPEN >"$SERVE/issue-7"
  git -C "$WT/agent-a" checkout -q --detach
  git -C "$PRIMARY" checkout -q issue-7-feat
  git -C "$PRIMARY" worktree add -q "$CASE/main-wt" main
  run --pr 7 --dry-run ${flag:+"$flag"}
  check "$(printf '%s\n' "$OUT" | grep ' branch issue-7-feat')" "would-keep branch issue-7-feat: issue #7 is open" \
    "--pr$with, open head branch in the primary clone, dry run: kept for its open issue"
  run --pr 7 ${flag:+"$flag"}
  check "$RC" "0" "--pr$with, open head branch in the primary clone: exit 0"
  check "$(printf '%s\n' "$OUT" | grep ' branch issue-7-feat')" "keep branch issue-7-feat: issue #7 is open" \
    "--pr$with, open head branch in the primary clone: kept for its open issue, as in the dry run"
  check "$(git -C "$PRIMARY" rev-parse --abbrev-ref HEAD)" "issue-7-feat" \
    "--pr$with, open head branch in the primary clone: the primary clone stays on it"

  # --- --pr and locked worktrees -------------------------------------------
  build "pr-locked-own$flag"
  git -C "$PRIMARY" worktree lock --reason "held by hand" "$WT/agent-a"
  run --pr 7 ${flag:+"$flag"}
  check "$RC" "0" "--pr$with, the PR's worktree locked: exit 0"
  check "$OUT" "remove worktree $WT/agent-b/.claude/worktrees/agent-n
remove worktree $WT/agent-b
keep worktree $WT/agent-a: locked
keep branch issue-7-feat: worktree $WT/agent-a is kept
delete branch worktree-agent-b
keep .claude/tmp: 1 locked worktree(s)" \
    "--pr$with, the PR's worktree locked: it, its branch and the PR's scratch are kept"
  check "$([ -d "$PRIMARY/.claude/tmp/issue-7" ] && echo kept)" "kept" "--pr$with, the PR's worktree locked: the PR's scratch is still there"

  build "pr-locked-other$flag"
  git -C "$PRIMARY" worktree lock --reason "claude agent agent-d (pid $DEAD_PID start Mon Jan  1 00:00:00 2001)" "$WT/agent-d"
  run --pr 7 ${flag:+"$flag"}
  check "$RC" "0" "--pr$with, another worktree locked: exit 0"
  check "$OUT" "remove worktree $WT/agent-b/.claude/worktrees/agent-n
remove worktree $WT/agent-b
remove worktree $WT/agent-a
delete branch issue-7-feat
delete branch worktree-agent-b
remove scratch $PRIMARY/.claude/tmp/issue-7" \
    "--pr$with, another worktree locked: a locked worktree outside the PR's holds nothing back"
  check "$(locks)" "$WT/agent-d " "--pr$with, another worktree locked: it is left, lock and all, stale or not"

  # --- --pr and the invoking session's own locks ------------------------------
  # This shell is an ancestor of the script, as the invoking session is.
  # agent-a, a recorded agent's, carries this shell's live lock; agent-b, a
  # recorded agent's, the live lock of a process that is not an ancestor;
  # manual, unrecorded but holding the head branch, and agent-d, unrecorded
  # and not the PR's, carry this shell's live lock.
  build "pr-own-session$flag"
  git -C "$WT/agent-a" checkout -q --detach
  git -C "$PRIMARY" worktree add -q "$WT/manual" issue-7-feat
  git -C "$PRIMARY" worktree lock --reason "claude agent agent-a (pid $$ start $LIVE_START)" "$WT/agent-a"
  git -C "$PRIMARY" worktree lock --reason "claude agent agent-b (pid $OTHER_PID start $OTHER_START)" "$WT/agent-b"
  git -C "$PRIMARY" worktree lock --reason "claude agent agent-m (pid $$ start $LIVE_START)" "$WT/manual"
  git -C "$PRIMARY" worktree lock --reason "claude agent agent-d (pid $$ start $LIVE_START)" "$WT/agent-d"
  EXPECTED="keep worktree $WT/manual: locked by running pid $$
remove worktree $WT/agent-b/.claude/worktrees/agent-n
keep worktree $WT/agent-b: locked by running pid $OTHER_PID
remove worktree $WT/agent-a
keep branch issue-7-feat: worktree $WT/manual is kept
keep branch worktree-agent-b: worktree $WT/agent-b is kept
keep .claude/tmp: 2 locked worktree(s)"
  run --pr 7 --dry-run ${flag:+"$flag"}
  check "$OUT" "$(printf '%s\n' "$EXPECTED" | sed 's/^/would-/')" \
    "--pr$with, own-session locks, dry run: every item as would-<action>"
  run --pr 7 ${flag:+"$flag"}
  check "$RC" "0" "--pr$with, own-session locks: exit 0"
  check "$OUT" "$EXPECTED" \
    "--pr$with, own-session locks: only the recorded agent's own-session lock is released, its worktree removed"
  check "$([ -e "$WT/agent-a" ] && echo left)" "" "--pr$with, own-session locks: the recorded agent's worktree is gone"
  check "$(locks)" "$WT/agent-b $WT/agent-d $WT/manual " \
    "--pr$with, own-session locks: another pid's lock and the unrecorded worktrees' locks are kept"
done

# --- --all and the sessions ------------------------------------------------
# pads -- the scratchpads left, by the names of their directories, one line.
pads() {
  (cd "$SESSIONS" && printf '%s ' */scratchpad) | sed 's,/scratchpad,,g'
}

# tmp_left -- the .claude/tmp/ entries left, one line.
tmp_left() {
  (cd "$PRIMARY/.claude/tmp" && find . -mindepth 1 -maxdepth 1 | LC_ALL=C sort | sed 's,^\./,,' | tr '\n' ' ')
}

# outcome <category> -- the lines of OUT about scratchpads or .claude/tmp/.
outcome() {
  case "$1" in
    scratchpad) printf '%s\n' "$OUT" | grep -E '^[a-z-]+ scratchpads?[ :]' ;;
    tmp) printf '%s\n' "$OUT" | grep -E '^[a-z-]+ (scratch |\.claude/tmp:)' ;;
  esac
}

# rest -- every line of OUT about neither.
rest() {
  printf '%s\n' "$OUT" | grep -vE '^[a-z-]+ (scratchpads?[ :]|scratch |\.claude/tmp:)'
}

ALL_TMP="issue-7 other-9 task-17 "

# Dead sessions of this repository, and scratchpads that are not its.
build sessions-dead
ACCOUNT="$HOMEDIR/.claude.work"
CONFIG_DIR="$CASE/config"
OUTSIDE_WT="$CASE/outside-wt"
git -C "$PRIMARY" worktree add -q --detach "$OUTSIDE_WT" main
mkdir -p "$CASE/other-repo" "$PRIMARY/sub" "$PRIMARY-2" "$HOMEDIR/.claude.empty"
for s in pid reused sub wt gone outside account env foreign shared unnamed sibling; do
  mkdir -p "$SESSIONS/$s/scratchpad"
done
echo '{' >"$HOMEDIR/.claude.json"
record "$CONFIG" "$DEAD_PID" "$STALE_START" pid "$PRIMARY" gone
transcript "$CONFIG" pid "$PRIMARY" "$SESSIONS/pid/scratchpad"
record "$CONFIG" "$OTHER_PID" "$STALE_START" reused "$PRIMARY" reused
transcript "$CONFIG" reused "$PRIMARY" "$SESSIONS/reused/scratchpad"
transcript "$CONFIG" sub "$PRIMARY/sub" "$SESSIONS/sub/scratchpad"
transcript "$CONFIG" wt "$WT/agent-c" "$SESSIONS/wt/scratchpad"
transcript "$CONFIG" gone "$WT/agent-gone/plugins" "$SESSIONS/gone/scratchpad"
transcript "$CONFIG" outside "$OUTSIDE_WT" "$SESSIONS/outside/scratchpad"
transcript "$ACCOUNT" account "$PRIMARY" "$SESSIONS/account/scratchpad"
transcript "$CONFIG_DIR" env "$PRIMARY" "$SESSIONS/env/scratchpad"
transcript "$CONFIG" foreign "$CASE/other-repo" "$SESSIONS/foreign/scratchpad" "$SESSIONS/shared/scratchpad"
transcript "$CONFIG" shared "$PRIMARY" "$SESSIONS/shared/scratchpad"
transcript "$CONFIG" sibling "$PRIMARY-2" "$SESSIONS/sibling/scratchpad"
# A running session of another repository holds back nothing.
record "$ACCOUNT" "$THIRD_PID" "$THIRD_START" foreign "$CASE/other-repo" elsewhere
BEFORE=$(snapshot)
for flags in "" "--scratchpad" "--tmp" "--scratchpad --tmp"; do
  read -r -a argv <<<"$flags"
  run --all --own-scratchpad "$PAD" --dry-run ${argv[@]+"${argv[@]}"}
  check "$RC" "0" "sessions, --all $flags dry run: exit 0"
  check "$(outcome scratchpad)" "$(for s in account env gone outside pid reused; do echo "would-remove scratchpad $SESSIONS/$s/scratchpad"; done)
would-keep scratchpad $PAD: this session's own
$(for s in s2 s3 sub wt; do echo "would-remove scratchpad $SESSIONS/$s/scratchpad"; done)" \
    "sessions, --all $flags dry run: this repository's dead sessions' scratchpads and no other"
  check "$(outcome tmp | grep -c '^would-remove scratch ')" "3" \
    "sessions, --all $flags dry run: another repository's running session holds back no scratch"
done
check "$(snapshot)" "$BEFORE" "sessions, --all dry runs: nothing removed"
run --all --own-scratchpad "$PAD" --scratchpad --tmp
check "$RC" "0" "sessions, --all --scratchpad --tmp: exit 0"
check "$(pads)" "foreign s1 shared sibling unnamed " \
  "sessions, --all --scratchpad --tmp: this session's, another repository's, a shared and an unnamed scratchpad are kept"
CONFIG_DIR=

# Running sessions of this repository, under this account and another.
build sessions-running
ACCOUNT="$HOMEDIR/.claude.work"
record "$CONFIG" "$OTHER_PID" "$OTHER_START" d2 "$WT/agent-c" two
transcript "$CONFIG" fork "$PRIMARY" "$SESSIONS/s2/scratchpad"
mkdir -p "$SESSIONS/s4/scratchpad"
record "$ACCOUNT" "$THIRD_PID" "$THIRD_START" d4 "$PRIMARY" ""
transcript "$ACCOUNT" d4 "$PRIMARY" "$SESSIONS/s4/scratchpad"
WHO2="pid $OTHER_PID (two)"
WHO4="pid $THIRD_PID (unnamed)"
KEPT_PADS="keep scratchpad $PAD: this session's own
keep scratchpad $SESSIONS/s2/scratchpad: used by running $WHO2
remove scratchpad $SESSIONS/s3/scratchpad
keep scratchpad $SESSIONS/s4/scratchpad: used by running $WHO4"
FORCED_PADS="keep scratchpad $PAD: this session's own
remove scratchpad $SESSIONS/s2/scratchpad: used by running $WHO2
remove scratchpad $SESSIONS/s3/scratchpad
remove scratchpad $SESSIONS/s4/scratchpad: used by running $WHO4"
KEPT_TMP="keep .claude/tmp: used by running $WHO2, $WHO4"
FORCED_TMP="remove scratch $PRIMARY/.claude/tmp/issue-7
remove scratch $PRIMARY/.claude/tmp/other-9
remove scratch $PRIMARY/.claude/tmp/task-17"
IN_USE="in-use .claude/tmp: running $WHO2, $WHO4"
BEFORE=$(snapshot)
run --all --own-scratchpad "$PAD" --dry-run
REST=$(rest)
check "$RC" "0" "running sessions, --all dry run: exit 0"
check "$(outcome scratchpad)" "$(printf '%s\n' "$KEPT_PADS" | sed 's/^/would-/')" \
  "running sessions, --all dry run: a running session's scratchpad kept, a dead session naming it or not"
check "$(outcome tmp)" "would-$KEPT_TMP" "running sessions, --all dry run: .claude/tmp/ kept, naming each session"
run --all --own-scratchpad "$PAD" --scratchpad --dry-run
check "$(outcome scratchpad)" "$(printf '%s\n' "$FORCED_PADS" | sed 's/^/would-/')" \
  "running sessions, --all --scratchpad dry run: every scratchpad but this session's, a running one naming its session"
check "$(outcome tmp)" "would-$KEPT_TMP" "running sessions, --all --scratchpad dry run: .claude/tmp/ still kept"
check "$(rest)" "$REST" "running sessions, --all --scratchpad dry run: worktrees and branches as without it"
run --all --own-scratchpad "$PAD" --tmp --dry-run
check "$(outcome scratchpad)" "$(printf '%s\n' "$KEPT_PADS" | sed 's/^/would-/')" \
  "running sessions, --all --tmp dry run: the scratchpads still kept"
check "$(outcome tmp)" "$IN_USE
$(printf '%s\n' "$FORCED_TMP" | sed 's/^/would-/')" "running sessions, --all --tmp dry run: all of .claude/tmp/, naming each session"
check "$(rest)" "$REST" "running sessions, --all --tmp dry run: worktrees and branches as without it"
run --all --own-scratchpad "$PAD" --scratchpad --tmp --dry-run
check "$(outcome scratchpad)
$(outcome tmp)" "$(printf '%s\n' "$FORCED_PADS" | sed 's/^/would-/')
$IN_USE
$(printf '%s\n' "$FORCED_TMP" | sed 's/^/would-/')" "running sessions, --all --scratchpad --tmp dry run: the effect of both"
check "$(snapshot)" "$BEFORE" "running sessions, dry runs: nothing removed"
run --all --own-scratchpad "$PAD"
check "$RC" "0" "running sessions, --all: exit 0, a keep being no failure"
check "$(outcome scratchpad)" "$KEPT_PADS" "running sessions, --all: the dry run's scratchpad lines"
check "$(pads)" "s1 s2 s4 " "running sessions, --all: only the dead session's scratchpad is removed"
check "$(tmp_left)" "$ALL_TMP" "running sessions, --all: .claude/tmp/ is kept, a session started in a removed worktree counted"
run --all --own-scratchpad "$PAD" --tmp
check "$(outcome tmp)" "$IN_USE
$FORCED_TMP" "running sessions, --all --tmp: the dry run's .claude/tmp/ lines"
check "$(tmp_left)|$(pads)" "|s1 s2 s4 " "running sessions, --all --tmp: .claude/tmp/ emptied, no scratchpad removed"
run --all --own-scratchpad "$PAD" --scratchpad
check "$RC:$(pads)" "0:s1 " "running sessions, --all --scratchpad: only this session's scratchpad is left"

# --pr reads no session.
build sessions-pr
record "$CONFIG" "$OTHER_PID" "$OTHER_START" d2 "$PRIMARY" two
echo '{' >"$CONFIG/sessions/1.json"
run --pr 7
check "$RC:$(tmp_left)|$(pads)" "0:other-9 task-17 |s1 s2 s3 " \
  "sessions, --pr: a running session holds back none of the PR's scratch"

# Session files that prove nothing. Each case names a way to spoil what
# build wrote and the reason it gives for the scratchpads, which is the
# reason for .claude/tmp/ too unless holds_tmp names another.
NO_RECORD='this session has no running-session record'
for spoil in no-record reused-record parse fields start-shape record-dir sessions-file unmatched locked; do
  build "untrusted-$spoil"
  holds_tmp=yes
  who=
  case "$spoil" in
    no-record)
      rm "$CONFIG/sessions/$$.json"
      why=$NO_RECORD
      ;;
    reused-record)
      record "$CONFIG" "$$" "$STALE_START" i1 "$PRIMARY" me
      why=$NO_RECORD
      ;;
    parse)
      mkdir -p "$HOMEDIR/.claude.work/sessions"
      echo '{"pid":' >"$HOMEDIR/.claude.work/sessions/12.json"
      why="cannot read $HOMEDIR/.claude.work/sessions/12.json"
      ;;
    fields)
      echo '{"pid":12,"sessionId":"x"}' >"$CONFIG/sessions/12.json"
      why="cannot read $CONFIG/sessions/12.json"
      ;;
    start-shape)
      record "$CONFIG" "$OTHER_PID" 1766700000 d2 "$PRIMARY" two
      why="cannot read $CONFIG/sessions/$OTHER_PID.json"
      ;;
    record-dir)
      mkdir "$CONFIG/sessions/12.json"
      why="cannot read $CONFIG/sessions/12.json"
      ;;
    sessions-file)
      mkdir -p "$HOMEDIR/.claude.work"
      touch "$HOMEDIR/.claude.work/sessions"
      why="cannot read $HOMEDIR/.claude.work/sessions"
      ;;
    unmatched)
      record "$CONFIG" "$OTHER_PID" "$OTHER_START" new "$PRIMARY" new
      who="pid $OTHER_PID (new)"
      why="$who names no scratchpad"
      holds_tmp="used by running $who"
      ;;
    locked)
      git -C "$PRIMARY" worktree lock "$WT/agent-d"
      why="1 locked worktree(s)"
      ;;
  esac
  [ "$holds_tmp" != yes ] || holds_tmp=$why
  run --all --own-scratchpad "$PAD" --dry-run
  check "$RC:$(outcome scratchpad)" "0:would-keep scratchpads: $why" "untrusted, $spoil, dry run: one would-keep line"
  run --all --own-scratchpad "$PAD"
  check "$RC:$(outcome scratchpad)" "0:keep scratchpads: $why" "untrusted, $spoil: one keep line"
  check "$(pads)" "s1 s2 s3 " "untrusted, $spoil: no scratchpad is removed"
  check "$(outcome tmp)" "keep .claude/tmp: $holds_tmp" "untrusted, $spoil: one keep line for .claude/tmp/"
  check "$(tmp_left)" "$ALL_TMP" "untrusted, $spoil: nothing under .claude/tmp/ is removed"
  run --all --own-scratchpad "$PAD" --tmp
  check "$RC:$(tmp_left)|$(pads)" "0:|s1 s2 s3 " "untrusted, $spoil, --tmp: .claude/tmp/ emptied, the scratchpads kept"
  check "$(outcome tmp | grep '^in-use')" "${who:+in-use .claude/tmp: running $who}" \
    "untrusted, $spoil, --tmp: another running session is named when there is one"
  run --all --own-scratchpad "$PAD" --scratchpad
  check "$RC:$(pads)" "0:s1 " "untrusted, $spoil, --scratchpad: only this session's scratchpad is left"
done

# Several reasons at once share the one line.
build untrusted-both
rm "$CONFIG/sessions/$$.json"
git -C "$PRIMARY" worktree lock "$WT/agent-d"
run --all --own-scratchpad "$PAD"
check "$(outcome scratchpad)" "keep scratchpads: 1 locked worktree(s); $NO_RECORD" "untrusted, two reasons: one line"

# Transcripts that cannot be read leave any scratchpad possibly another
# repository's, whatever the flags.
build unproven
mkdir -p "$HOMEDIR/.claude.work"
touch "$HOMEDIR/.claude.work/projects"
run --all --own-scratchpad "$PAD" --scratchpad --tmp
check "$RC:$(outcome scratchpad)" "0:keep scratchpads: cannot read $HOMEDIR/.claude.work/projects" \
  "unreadable transcripts, --scratchpad: one keep line"
check "$(pads)|$(tmp_left)" "s1 s2 s3 |" "unreadable transcripts, --scratchpad --tmp: no scratchpad removed, .claude/tmp/ emptied"

# A home directory that cannot be listed hides the records and the
# transcripts alike, beside a config directory whose own cannot be listed.
build home-file
HOMEDIR="$CASE/home-file"
CONFIG_DIR="$CASE/config"
mkdir "$CONFIG_DIR"
touch "$HOMEDIR" "$CONFIG_DIR/sessions" "$CONFIG_DIR/projects"
run --all --own-scratchpad "$PAD"
check "$RC:$(outcome scratchpad)" \
  "0:keep scratchpads: $NO_RECORD; cannot read $HOMEDIR; cannot read $CONFIG_DIR/sessions; cannot read $CONFIG_DIR/projects" \
  "unlistable home directory: each reason once"
run --all --own-scratchpad "$PAD" --scratchpad
check "$RC:$(outcome scratchpad)" "0:keep scratchpads: cannot read $HOMEDIR; cannot read $CONFIG_DIR/projects" \
  "unlistable home directory, --scratchpad: the transcripts' reasons alone"
check "$(pads)" "s1 s2 s3 " "unlistable home directory: no scratchpad is removed"
CONFIG_DIR=

# A dead session of this repository quotes two scratchpads: one no
# transcript names as its own, and one a running session of another
# repository uses, whose transcript names none.
build quoted
mkdir -p "$SESSIONS/unowned/scratchpad" "$SESSIONS/elsewhere/scratchpad" "$CASE/other-repo"
quote "$CONFIG" d2 "$SESSIONS/unowned/scratchpad"
quote "$CONFIG" d2 "$SESSIONS/elsewhere/scratchpad"
record "$CONFIG" "$OTHER_PID" "$OTHER_START" foreign "$CASE/other-repo" elsewhere
transcript "$CONFIG" foreign "$CASE/other-repo"
for flags in "" "--scratchpad"; do
  read -r -a argv <<<"$flags"
  run --all --own-scratchpad "$PAD" --dry-run ${argv[@]+"${argv[@]}"}
  check "$RC:$(outcome scratchpad)" "0:would-keep scratchpad $PAD: this session's own
would-remove scratchpad $SESSIONS/s2/scratchpad
would-remove scratchpad $SESSIONS/s3/scratchpad" "quoted scratchpads, --all $flags dry run: neither is listed"
done
run --all --own-scratchpad "$PAD"
check "$RC:$(pads)" "0:elsewhere s1 unowned " "quoted scratchpads, --all: both are left"
run --all --own-scratchpad "$PAD" --scratchpad
check "$RC:$(pads)" "0:elsewhere s1 unowned " "quoted scratchpads, --all --scratchpad: both are left"

# A running session of this repository whose transcript only quotes a
# scratchpad is matched to none.
build quoted-running
record "$CONFIG" "$OTHER_PID" "$OTHER_START" new "$PRIMARY" new
transcript "$CONFIG" new "$PRIMARY"
quote "$CONFIG" new "$SESSIONS/s2/scratchpad"
run --all --own-scratchpad "$PAD"
check "$RC:$(outcome scratchpad)" "0:keep scratchpads: pid $OTHER_PID (new) names no scratchpad" \
  "a running session that only quotes a scratchpad: it is unmatched"

# Scratchpads under another temp root than this session's.
build other-root
ROOT2="$CASE/othertmp/deep/s"
mkdir -p "$ROOT2/4/scratchpad" "$ROOT2/5/scratchpad"
transcript "$CONFIG" d4 "$PRIMARY" "$ROOT2/4/scratchpad"
record "$CONFIG" "$OTHER_PID" "$OTHER_START" d5 "$PRIMARY" five
transcript "$CONFIG" d5 "$PRIMARY" "$ROOT2/5/scratchpad"
run --all --own-scratchpad "$PAD"
check "$(outcome scratchpad | grep -F "$ROOT2")" "remove scratchpad $ROOT2/4/scratchpad
keep scratchpad $ROOT2/5/scratchpad: used by running pid $OTHER_PID (five)" "another temp root, --all: dead removed, running kept"
run --all --own-scratchpad "$PAD" --scratchpad
check "$(outcome scratchpad | grep -F "$ROOT2")" "remove scratchpad $ROOT2/5/scratchpad: used by running pid $OTHER_PID (five)" \
  "another temp root, --all --scratchpad: the running one removed, naming its session"
check "$([ -e "$ROOT2/4/scratchpad" ] || [ -e "$ROOT2/5/scratchpad" ] && echo left)" "" "another temp root: both are gone"

# This session's scratchpad spelled in another letter case, on a volume
# where that names the same directory.
build letter-case
if [ -d "$CASE/SESSIONS" ]; then
  transcript "$CONFIG" d2 "$PRIMARY" "$CASE/SESSIONS/s1/scratchpad"
  run --all --own-scratchpad "$PAD" --scratchpad
  check "$RC:$(outcome scratchpad)" "0:keep scratchpad $PAD: this session's own
remove scratchpad $SESSIONS/s3/scratchpad" "own scratchpad in another letter case: one entry, kept"
  check "$([ -d "$PAD" ] && echo kept)" "kept" "own scratchpad in another letter case: still there"
else
  echo "SKIP  own scratchpad in another letter case: the volume is case-sensitive"
fi

# Scratchpads inside this session's own and around it.
build nested-pads
INNER="$PAD/a/b/scratchpad"
mkdir -p "$INNER/c/scratchpad"
transcript "$CONFIG" d2 "$PRIMARY" "$INNER/c/scratchpad"
run --all --own-scratchpad "$INNER" --scratchpad
check "$RC:$(outcome scratchpad)" "0:keep scratchpad $PAD: nested with this session's own
keep scratchpad $INNER/c/scratchpad: nested with this session's own
remove scratchpad $SESSIONS/s3/scratchpad" "scratchpads inside and around this session's own: kept under --scratchpad"
check "$([ -d "$INNER/c/scratchpad" ] && echo kept)" "kept" "scratchpads inside and around this session's own: still there"

# Links to a directory whose path holds a newline, and to one not called
# scratchpad.
build odd-paths
CUT="$SESSIONS/victim"
mkdir -p "$CUT" "$CUT"$'\n'"z/scratchpad" "$SESSIONS/plain" "$SESSIONS/l1" "$SESSIONS/l2"
ln -s "$CUT"$'\n'"z/scratchpad" "$SESSIONS/l1/scratchpad"
ln -s "$SESSIONS/plain" "$SESSIONS/l2/scratchpad"
transcript "$CONFIG" d2 "$PRIMARY" "$SESSIONS/l1/scratchpad" "$SESSIONS/l2/scratchpad"
run --all --own-scratchpad "$PAD" --scratchpad
check "$RC:$(outcome scratchpad)" "0:keep scratchpad $PAD: this session's own
remove scratchpad $SESSIONS/s3/scratchpad" "paths no line can carry or not called scratchpad: not listed"
check "$([ -d "$CUT" ] && [ -d "$CUT"$'\n'"z/scratchpad" ] && [ -d "$SESSIONS/plain" ] && echo kept)" "kept" \
  "paths no line can carry or not called scratchpad: still there"

# An environment entry naming the scratchpad in only one of its two places.
build one-form
transcript "$CONFIG" d2 "$PRIMARY"
environment "$CONFIG" d2 snapshot "$SESSIONS/s2/scratchpad"
transcript "$CONFIG" d3 "$PRIMARY"
environment "$CONFIG" d3 rendered "$SESSIONS/s3/scratchpad"
run --all --own-scratchpad "$PAD"
check "$RC:$(outcome scratchpad)" "0:keep scratchpad $PAD: this session's own
remove scratchpad $SESSIONS/s2/scratchpad
remove scratchpad $SESSIONS/s3/scratchpad" "a scratchpad only in the snapshot, and one only in the rendered text: both removed"

# Named paths that go on after `/scratchpad` name no directory above their
# end.
for form in both snapshot rendered; do
  build "longer-$form"
  transcript "$CONFIG" d2 "$PRIMARY"
  for longer in scratchpad.old "scratchpad old" scratchpad/sub; do
    mkdir -p "$SESSIONS/s2/$longer"
    environment "$CONFIG" d2 "$form" "$SESSIONS/s2/$longer"
  done
  run --all --own-scratchpad "$PAD" --scratchpad
  check "$RC:$(outcome scratchpad)" "0:keep scratchpad $PAD: this session's own
remove scratchpad $SESSIONS/s3/scratchpad" "paths longer than a scratchpad's, $form: not listed"
  check "$([ -d "$SESSIONS/s2/scratchpad/sub" ] && [ -d "$SESSIONS/s2/scratchpad.old" ] && [ -d "$SESSIONS/s2/scratchpad old" ] && echo kept)" \
    "kept" "paths longer than a scratchpad's, $form: they and the scratchpad beside them are still there"
done

# Dead sessions' scratchpads holding another repository's, a running
# session's, and one whose path no line can carry.
build holding
mkdir -p "$CASE/other-repo" "$SESSIONS/s4/scratchpad"
HELD_FOREIGN="$SESSIONS/s2/scratchpad/x/scratchpad"
HELD_RUNNING="$SESSIONS/s3/scratchpad/x/scratchpad"
HELD_ODD="$SESSIONS/s4/scratchpad/x"$'\n'"y/scratchpad"
mkdir -p "$HELD_FOREIGN" "$HELD_RUNNING" "$HELD_ODD"
transcript "$CONFIG" foreign "$CASE/other-repo" "$HELD_FOREIGN"
record "$CONFIG" "$OTHER_PID" "$OTHER_START" d5 "$PRIMARY" five
transcript "$CONFIG" d5 "$PRIMARY" "$HELD_RUNNING"
transcript "$CONFIG" d4 "$PRIMARY" "$SESSIONS/s4/scratchpad" "$SESSIONS/s4/scratchpad/x\\ny/scratchpad"
run --all --own-scratchpad "$PAD"
check "$RC:$(outcome scratchpad)" "0:keep scratchpad $PAD: this session's own
keep scratchpad $SESSIONS/s2/scratchpad: holds scratchpad $HELD_FOREIGN
keep scratchpad $SESSIONS/s3/scratchpad: holds scratchpad $HELD_RUNNING
keep scratchpad $HELD_RUNNING: used by running pid $OTHER_PID (five)
keep scratchpad $SESSIONS/s4/scratchpad: holds scratchpad $SESSIONS/s4/scratchpad/x y/scratchpad" \
  "scratchpads holding a kept one, --all: kept"
check "$([ -d "$HELD_FOREIGN" ] && [ -d "$HELD_RUNNING" ] && [ -d "$HELD_ODD" ] && echo kept)" "kept" \
  "scratchpads holding a kept one, --all: the inner ones are still there"
run --all --own-scratchpad "$PAD" --scratchpad
check "$RC:$(outcome scratchpad)" "0:keep scratchpad $PAD: this session's own
keep scratchpad $SESSIONS/s2/scratchpad: holds scratchpad $HELD_FOREIGN
remove scratchpad $SESSIONS/s3/scratchpad
remove scratchpad $HELD_RUNNING: used by running pid $OTHER_PID (five)
keep scratchpad $SESSIONS/s4/scratchpad: holds scratchpad $SESSIONS/s4/scratchpad/x y/scratchpad" \
  "scratchpads holding a kept one, --all --scratchpad: a running session's inner one holds back nothing"
check "$([ -d "$HELD_FOREIGN" ] && [ -d "$HELD_ODD" ] && [ ! -e "$SESSIONS/s3/scratchpad" ] && echo kept)" "kept" \
  "scratchpads holding a kept one, --all --scratchpad: the other inner ones are still there"

# A session record whose name spells a line of its own.
build forged-line
mkdir -p "$PRIMARY/victim"
touch "$CONFIG/sessions/"$'\n'"pad"$'\x1f'"dead"$'\x1f'"victim"$'\x1f'".json"
run --all --own-scratchpad "$PAD"
check "$RC:$(outcome scratchpad)" "0:keep scratchpads: cannot read $CONFIG/sessions/ pad dead victim .json" \
  "a record name holding a newline and separators: one reason, its control characters as spaces"
run --all --own-scratchpad "$PAD" --scratchpad
check "$RC:$([ -d "$PRIMARY/victim" ] && echo kept)" "0:kept" \
  "a record name holding a newline and separators, --scratchpad: it names nothing to remove"

# Paths spelled through a symlink, and a config directory reached twice.
build symlinked
ln -s "$CASE" "$SANDBOX/link"
CONFIG_DIR="$SANDBOX/link/home/.claude"
transcript "$CONFIG" d2 "$SANDBOX/link/primary" "$SANDBOX/link/sessions/s2/scratchpad"
transcript "$CONFIG" i1 "$PRIMARY" "$SANDBOX/link/sessions/s1/scratchpad"
record "$CONFIG" "$OTHER_PID" "$OTHER_START" d3 "$SANDBOX/link/primary" three
run --all --own-scratchpad "$SANDBOX/link/sessions/s1/scratchpad" --tmp
check "$(outcome scratchpad)" "keep scratchpad $PAD: this session's own
remove scratchpad $SESSIONS/s2/scratchpad
keep scratchpad $SESSIONS/s3/scratchpad: used by running pid $OTHER_PID (three)" "symlinked paths: resolved to one scratchpad each"
check "$(outcome tmp | sed -n 1p)" "in-use .claude/tmp: running pid $OTHER_PID (three)" "symlinked config directory: read once"
CONFIG_DIR=

# The invoking session is the nearest recorded ancestor: with this shell's
# session around it, a nested one counts this shell's as another.
build nested
transcript "$CONFIG" i1 "$PRIMARY" "$SESSIONS/s2/scratchpad"
transcript "$CONFIG" d2 "$PRIMARY" "$PAD"
cat >"$CASE/nested.sh" <<EOF
start=\$(TZ=UTC LC_ALL=C ps -o lstart= -p "\$\$")
printf '{"pid":%s,"procStart":"%s","sessionId":"d2","cwd":"%s"}' "\$\$" "\$start" "$PRIMARY" >"$CONFIG/sessions/\$\$.json"
/bin/bash "$SCRIPT" "\$@"
exit \$?
EOF
SAVED=$SCRIPT
SCRIPT="$CASE/nested.sh"
run --all --own-scratchpad "$PAD"
SCRIPT=$SAVED
check "$RC:$(outcome scratchpad)" "0:keep scratchpad $PAD: this session's own
keep scratchpad $SESSIONS/s2/scratchpad: used by running pid $$ (me)
remove scratchpad $SESSIONS/s3/scratchpad" "nested session: the outer session's scratchpad is kept"
check "$(outcome tmp)" "keep .claude/tmp: used by running pid $$ (me)" "nested session: the outer session is another session"

# --- usage ----------------------------------------------------------------
build usage
BEFORE=$(snapshot)
rm -f "$SERVE/git-default-branch.args"
for args in "" "--dry-run" "--review-state" "--review-state --dry-run" "--stale-locks" "--pr" "--pr 7 --all --own-scratchpad $PAD" "--all" "--pr 7 --own-scratchpad $PAD" \
  "--all --own-scratchpad $CASE" "--all --own-scratchpad $SESSIONS/s9/scratchpad" "--pr 7 --bogus" \
  "--pr 7 --scratchpad" "--pr 7 --tmp" "--all --scratchpad" "--all --scratchpad $PAD" "--scratchpad" "--tmp"; do
  read -r -a argv <<<"$args"
  run ${argv[@]+"${argv[@]}"}
  check "$RC:$OUT" "2:" "usage: \`$args\` exits 2 with nothing on stdout"
done
run --pr ""
check "$RC:$OUT" "2:" "usage: an empty --pr exits 2 with nothing on stdout"
check_contains "$ERR" "\`--pr\` needs a non-empty value." "usage: an empty --pr says so"
run --pr 7 --own-scratchpad ""
check "$RC:$OUT" "2:" "usage: --pr with an empty --own-scratchpad exits 2 with nothing on stdout"
run --all --own-scratchpad "$PAD" --pr ""
check "$RC:$OUT" "2:" "usage: --all with an empty --pr exits 2 with nothing on stdout"
run --all --own-scratchpad ""
check "$RC:$OUT" "2:" "usage: an empty --own-scratchpad exits 2 with nothing on stdout"
check "$([ -f "$SERVE/git-default-branch.args" ] && echo ran)" "" "usage: nothing ran"
check "$(snapshot)" "$BEFORE" "usage: nothing removed"

echo
if [ "$FAILURES" -eq 0 ]; then
  echo "all passed"
else
  echo "$FAILURES failed"
  exit 1
fi
