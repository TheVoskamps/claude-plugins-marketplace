#!/usr/bin/env bash
#
# sdlc-orchestrate-cleanup-test.sh -- drive plugins/sdlc/bin/sdlc-orchestrate-cleanup,
# under the bash 3.2 macOS ships, against a primary clone of a local
# bare origin holding worktrees, branches and .claude/tmp/ scratch, a
# home holding Claude config directories, and a directory of session
# scratchpads outside that home, with stub git-default-branch, gh,
# pr-view, pr-closing-issues, issue-view and sdlc-agent-result-persist
# executables and git-tools' own git-issue-branch first on PATH and a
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
# scratch and the scratchpads of this repository's dead sessions; which
# sessions count as running, this repository's, and the one running the
# cleanup, across config directories; what --scratchpad and --tmp add; an
# unreadable session record or running session's transcript, or a
# directory of either that cannot be looked up or listed, failing --all
# with nothing removed, and a dead session's unreadable transcript passed
# over; removal of a dirty, unpushed worktree;
# locked worktrees -- a live lock, a dead pid, a reused pid, a lock of
# another reason -- kept, with and without --stale-locks, and the
# worktree around a kept one; under --pr, the invoking session's live lock on a recorded agent's worktree released and
# that worktree removed, and every other live lock kept; the branches of
# kept worktrees and of open or unreadable issues kept, an open head
# branch the primary clone holds for the same reason in a dry run and a
# real run; scratch held back while a locked worktree remains, under --pr
# only for the PR's own, and under --all while another session of this
# repository is running; the primary clone switched to the default branch
# before any branch is deleted, in both scopes, and the fast-forward of
# the default branch there or in the worktree holding it; an action that
# fails while the rest carry on;
# an open PR, a PR in another repository and an unresolved default
# branch refused with nothing removed; that no run pushes to origin; and
# the usage errors.
#
# Needs git, jq and ps on PATH, and plugins/git-tools/bin/git-issue-branch and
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

# environment <directory> <scratchpad> -- print an `environment` entry of a
# transcript, in the shape Claude Code writes it.
environment() {
  jq -nc --arg dir "$1" --arg pad "$2" '{parentUuid: null, isSidechain: false,
    attachment: {type: "environment", snapshot: {workingDirectory: $dir, isWorktree: false, isGitRepo: true,
      additionalWorkingDirectories: [], platform: "darwin", shell: "zsh", scratchpadDirectory: $pad}},
    type: "attachment", timestamp: "2026-12-27T00:39:50.965Z", cwd: $dir, version: "2.1.357"}'
}

# transcript <config dir> <session id> <directory> <scratchpad> -- write the
# session's transcript, holding a user entry and one `environment` entry.
transcript() {
  mkdir -p "$1/projects/-p"
  {
    jq -nc --arg id "$2" '{type: "user", message: {role: "user", content: "hello"}, sessionId: $id}'
    environment "$3" "$4"
  } >"$1/projects/-p/$2.jsonl"
}

# record <config dir> <pid> <procStart> <session id> <directory> <name> --
# write a session record, in the shape Claude Code writes it.
record() {
  mkdir -p "$1/sessions"
  jq -nc --argjson pid "$2" --arg start "$3" --arg id "$4" --arg dir "$5" --arg name "$6" \
    '{pid: $pid, sessionId: $id, cwd: $dir, startedAt: 1798331990330, procStart: ($start | sub(" +$"; "")), version: "2.1.357",
      kind: "interactive", entrypoint: "cli", pidDomain: "darwin", name: $name, nameSource: "user", status: "busy"}' \
    >"$1/sessions/$2.json"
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
# and SESSIONS holding s1/scratchpad -- PAD, that of the session running
# the cleanup -- and s2/scratchpad, s3/scratchpad and s2/tasks. HOME_DIR
# holds the config directory CONFIG, with the transcripts of s1, s2 and s3,
# each started in PRIMARY, and no session record. No worktree is locked. The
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
  HOME_DIR="$CASE/home"
  CONFIG="$HOME_DIR/.claude"
  transcript "$CONFIG" s1 "$PRIMARY" "$PAD"
  transcript "$CONFIG" s2 "$PRIMARY" "$SESSIONS/s2/scratchpad"
  transcript "$CONFIG" s3 "$PRIMARY" "$SESSIONS/s3/scratchpad"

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
# PATH, HOME_DIR as HOME, and CONFIG_VAR, empty for none, as
# CLAUDE_CONFIG_DIR; leaves OUT, ERR, RC.
CONFIG_VAR=
run() {
  OUT=$(cd "$PRIMARY" && HOME="$HOME_DIR" CLAUDE_CONFIG_DIR="$CONFIG_VAR" PATH="$SANDBOX/bin:$GITHUB_TOOLS_BIN:$PATH" /bin/bash "$SCRIPT" "$@" 2>"$SANDBOX/stderr")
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
# The harness's lock shape, for this test's own shell -- a running pid --
# with its real start time, and two stale ones: a pid that has exited,
# and this shell's pid under another start time, as a reused pid reads.
LIVE_START=$(TZ=UTC LC_ALL=C ps -o lstart= -p "$$")
DEAD_PID=$(sh -c 'echo $$')
# A running process that is no ancestor of the script.
sleep 600 >/dev/null 2>&1 &
OTHER_PID=$!
disown "$OTHER_PID"
trap 'kill "$OTHER_PID" 2>/dev/null; rm -rf "$SANDBOX"' EXIT
OTHER_START=$(TZ=UTC LC_ALL=C ps -o lstart= -p "$OTHER_PID")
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
remove scratchpad $SESSIONS/s2/scratchpad
remove scratchpad $SESSIONS/s3/scratchpad"
BEFORE=$(snapshot)
run --all --own-scratchpad "$PAD" --dry-run
check "$RC" "0" "locks, --all dry run: exit 0"
check "$OUT" "$(printf '%s\n' "$EXPECTED" | sed 's/^/would-/')" "locks, --all dry run: every keep as would-keep"
check "$(snapshot)" "$BEFORE" "locks, --all dry run: nothing removed"
run --all --own-scratchpad "$PAD"
check "$RC" "0" "locks, --all: exit 0, a keep being no failure"
check "$OUT" "$EXPECTED" "locks, --all: every locked worktree kept whatever its lock, the one around a kept one too"
check "$(snapshot)" "$(printf '%s\n' "$BEFORE" | grep -v '/s[23]/scratchpad$')" \
  "locks, --all: the dead sessions' scratchpads are removed, and no worktree, branch or scratch"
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
would-remove scratchpad $SESSIONS/s2/scratchpad
would-remove scratchpad $SESSIONS/s3/scratchpad"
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
check "$(printf '%s ' "$SESSIONS"/*/*)" "$PAD $SESSIONS/s2/tasks " \
  "--stale-locks, --all: the dead sessions' scratchpads are removed while a locked worktree remains"

build stale-only
git -C "$PRIMARY" worktree lock --reason "claude agent agent-c (pid $DEAD_PID start Mon Jan  1 00:00:00 2001)" "$WT/agent-c"
run --all --own-scratchpad "$PAD" --stale-locks
check "$RC" "0" "--stale-locks, only a stale lock: exit 0"
check "$(git -C "$PRIMARY" worktree list --porcelain | grep -c '^worktree ')" "1" \
  "--stale-locks, only a stale lock: only the primary clone remains"
check "$(ls -A "$PRIMARY/.claude/tmp")" "" "--stale-locks, only a stale lock: all scratch is removed, no locked worktree remaining"
check "$(printf '%s ' "$SESSIONS"/*/*)" "$PAD $SESSIONS/s2/tasks " \
  "--stale-locks, only a stale lock: and every other scratchpad"

# --- sessions ----------------------------------------------------------------
# pads -- the scratchpads left, one line, relative to SESSIONS.
pads() {
  (cd "$SESSIONS" && printf '%s ' */scratchpad)
}

# build_sessions <case> -- build, plus:
#   s1  running the cleanup, its record in CONFIG
#   s4  running, in a second account's config directory, started in the
#       worktree agent-c
#   s5  running, in another repository, OUTSIDE
#   s6  dead, in OUTSIDE
#   s7  dead, its record's pid now a process with another start time
#   s8  dead, started in a removed worktree, in a config directory only
#       CLAUDE_CONFIG_DIR names
#   s9  named by no `environment` entry of a session's own transcript,
#       only by other entries of s2's transcript and by the `environment`
#       entry of a subagent's transcript
# s1's record names this shell's pid, s4's OTHER_PID, and s5's and s7's
# OUTSIDE_PID. OTHER_CONFIG is the second account's config directory. Sets
# CONFIG_VAR to s8's config directory, and every later run gets it until
# the caller empties it.
build_sessions() {
  build "$1"
  OUTSIDE="$CASE/outside"
  OTHER_CONFIG="$HOME_DIR/.claude.work"
  git init -q "$OUTSIDE"
  mkdir -p "$SESSIONS"/s4/scratchpad "$SESSIONS"/s5/scratchpad "$SESSIONS"/s6/scratchpad \
    "$SESSIONS"/s7/scratchpad "$SESSIONS"/s8/scratchpad "$SESSIONS"/s9/scratchpad
  record "$CONFIG" "$$" "$LIVE_START" s1 "$PRIMARY" "cleaner"
  transcript "$OTHER_CONFIG" s4 "$WT/agent-c" "$SESSIONS/s4/scratchpad"
  record "$OTHER_CONFIG" "$OTHER_PID" "$OTHER_START" s4 "$WT/agent-c" "[Run] other; work"
  transcript "$CONFIG" s5 "$OUTSIDE" "$SESSIONS/s5/scratchpad"
  record "$CONFIG" "$OUTSIDE_PID" "$OUTSIDE_START" s5 "$OUTSIDE" "outsider"
  transcript "$CONFIG" s6 "$OUTSIDE" "$SESSIONS/s6/scratchpad"
  transcript "$OTHER_CONFIG" s7 "$PRIMARY" "$SESSIONS/s7/scratchpad"
  record "$OTHER_CONFIG" "$OUTSIDE_PID" "Mon Jan  1 00:00:00 2001" s7 "$PRIMARY" "reused"
  transcript "$CASE/elsewhere" s8 "$WT/agent-gone" "$SESSIONS/s8/scratchpad"
  jq -nc --arg pad "$SESSIONS/s9/scratchpad" \
    '{type: "user", toolUseResult: {attachment: {type: "environment", snapshot: {scratchpadDirectory: $pad}}}},
     {type: "attachment", attachment: {type: "file", snapshot: {scratchpadDirectory: $pad}}},
     {type: "user", message: {role: "user", content: ({attachment: {type: "environment", snapshot: {scratchpadDirectory: $pad}}} | tojson)}}' \
    >>"$CONFIG/projects/-p/s2.jsonl"
  mkdir -p "$CONFIG/projects/-p/s2/subagents"
  environment "$PRIMARY" "$SESSIONS/s9/scratchpad" >"$CONFIG/projects/-p/s2/subagents/agent-a.jsonl"
  CONFIG_VAR="$CASE/elsewhere"
}

sleep 600 >/dev/null 2>&1 &
OUTSIDE_PID=$!
disown "$OUTSIDE_PID"
trap 'kill "$OTHER_PID" "$OUTSIDE_PID" 2>/dev/null; rm -rf "$SANDBOX"' EXIT
OUTSIDE_START=$(TZ=UTC LC_ALL=C ps -o lstart= -p "$OUTSIDE_PID")
S4_USE="in use by pid $OTHER_PID, [Run] other; work"

build_sessions sessions
EXPECTED="keep .claude/tmp: $S4_USE
remove scratchpad $SESSIONS/s2/scratchpad
remove scratchpad $SESSIONS/s3/scratchpad
remove scratchpad $SESSIONS/s7/scratchpad
remove scratchpad $SESSIONS/s8/scratchpad"
BEFORE=$(snapshot)
run --all --own-scratchpad "$PAD" --dry-run
check "$RC" "0" "sessions, dry run: exit 0"
check "$(printf '%s\n' "$OUT" | grep -e scratch -e tmp)" "$(printf '%s\n' "$EXPECTED" | sed 's/^/would-/')" \
  "sessions, dry run: only this repository's dead sessions' scratchpads, and .claude/tmp/ kept"
check "$(snapshot)" "$BEFORE" "sessions, dry run: nothing removed"
run --all --own-scratchpad "$PAD"
check "$RC" "0" "sessions: exit 0"
check "$(printf '%s\n' "$OUT" | grep -e scratch -e tmp)" "$EXPECTED" "sessions: the dry run's items, acted on"
check "$(pads)" "s1/scratchpad s4/scratchpad s5/scratchpad s6/scratchpad s9/scratchpad " \
  "sessions: running, other repositories' and unnamed scratchpads are left"
check "$(printf '%s ' "$PRIMARY/.claude/tmp/"*)" \
  "$PRIMARY/.claude/tmp/issue-7 $PRIMARY/.claude/tmp/other-9 $PRIMARY/.claude/tmp/task-17 " \
  "sessions: .claude/tmp/ is left whole"

# --scratchpad
build_sessions sessions-scratchpad
run --all --own-scratchpad "$PAD" --scratchpad --dry-run
check "$(printf '%s\n' "$OUT" | grep "s4/scratchpad")" "would-remove scratchpad $SESSIONS/s4/scratchpad ($S4_USE)" \
  "--scratchpad, dry run: the running session's line names its pid and name"
run --all --own-scratchpad "$PAD" --scratchpad
check "$RC" "0" "--scratchpad: exit 0"
check "$(printf '%s\n' "$OUT" | grep "s4/scratchpad")" "remove scratchpad $SESSIONS/s4/scratchpad ($S4_USE)" \
  "--scratchpad: and so does the real run's"
check "$(pads)" "s1/scratchpad s5/scratchpad s6/scratchpad s9/scratchpad " \
  "--scratchpad: the running session's scratchpad goes too, never the cleaner's or another repository's"
check_contains "$OUT" "keep .claude/tmp: $S4_USE" "--scratchpad: .claude/tmp/ is still kept"

# --tmp, with a running session and a locked worktree
build_sessions sessions-tmp
git -C "$PRIMARY" worktree lock --reason "held by hand" "$WT/agent-d"
run --all --own-scratchpad "$PAD" --dry-run
check_contains "$OUT" "would-keep .claude/tmp: 1 locked worktree(s); $S4_USE" \
  "a locked worktree and a running session: one keep line gives both reasons"
EXPECTED="in-use .claude/tmp: pid $OTHER_PID, [Run] other; work
remove scratch $PRIMARY/.claude/tmp/issue-7
remove scratch $PRIMARY/.claude/tmp/other-9
remove scratch $PRIMARY/.claude/tmp/task-17"
run --all --own-scratchpad "$PAD" --tmp --dry-run
check "$(printf '%s\n' "$OUT" | grep '\.claude/tmp')" "$(printf '%s\n' "$EXPECTED" | sed 's/^remove/would-remove/')" \
  "--tmp, dry run: the running session is named and every entry listed"
run --all --own-scratchpad "$PAD" --tmp
check "$RC" "0" "--tmp: exit 0"
check "$(printf '%s\n' "$OUT" | grep '\.claude/tmp')" "$EXPECTED" "--tmp: the dry run's lines, acted on"
check "$(ls -A "$PRIMARY/.claude/tmp")" "" "--tmp: .claude/tmp/ is emptied"
check "$([ -d "$SESSIONS/s4/scratchpad" ] && echo kept)" "kept" "--tmp: the running session's scratchpad is left"

# A running session with no transcript yet keeps .claude/tmp/.
build_sessions sessions-new
rm "$OTHER_CONFIG/projects/-p/s4.jsonl"
run --all --own-scratchpad "$PAD"
check_contains "$OUT" "keep .claude/tmp: $S4_USE" "a running session with no transcript: .claude/tmp/ is kept"

# A scratchpad a dead session's transcript names beside a running one's.
build_sessions sessions-shared
environment "$PRIMARY" "$SESSIONS/s4/scratchpad" >>"$CONFIG/projects/-p/s2.jsonl"
environment "$PRIMARY" "$SESSIONS/s5/scratchpad" >>"$CONFIG/projects/-p/s2.jsonl"
run --all --own-scratchpad "$PAD"
check "$(pads)" "s1/scratchpad s4/scratchpad s5/scratchpad s6/scratchpad s9/scratchpad " \
  "a scratchpad a running and a dead session name: kept as the running one's"

# A scratchpad a running session of this repository and one of another
# repository both name.
build_sessions sessions-shared-running
environment "$WT/agent-c" "$SESSIONS/s5/scratchpad" >>"$OTHER_CONFIG/projects/-p/s4.jsonl"
run --all --own-scratchpad "$PAD" --scratchpad
check "$RC" "0" "a scratchpad running sessions of two repositories name, --scratchpad: exit 0"
check "$(printf '%s\n' "$OUT" | grep "s5/scratchpad")" "" \
  "a scratchpad running sessions of two repositories name, --scratchpad: not listed"
check "$(pads)" "s1/scratchpad s5/scratchpad s6/scratchpad s9/scratchpad " \
  "a scratchpad running sessions of two repositories name, --scratchpad: kept, and the session's other one removed"

# The cleaner is this repository's only running session.
build_sessions sessions-alone
rm "$OTHER_CONFIG/sessions/$OTHER_PID.json"
run --all --own-scratchpad "$PAD"
check "$(ls -A "$PRIMARY/.claude/tmp")" "" "no other session of this repository running: .claude/tmp/ is emptied"

# An unreadable record: malformed, empty, without a field, or with a start
# time that is no date.
build_sessions sessions-unreadable
BEFORE=$(snapshot)
for body in '{"pid": 1' '' '{"pid":1,"sessionId":"s","cwd":"/"}' '{"pid":1,"sessionId":"s","cwd":"/","procStart":"123456"}'; do
  printf '%s' "$body" >"$OTHER_CONFIG/sessions/99.json"
  run --all --own-scratchpad "$PAD" --review-state --scratchpad --tmp
  check "$RC:$OUT" "1:" "session record \`$body\`: exit 1, nothing on stdout"
  check_contains "$ERR" "cannot read the session record $OTHER_CONFIG/sessions/99.json; nothing was removed" \
    "session record \`$body\`: stderr names the file"
  check "$(snapshot)" "$BEFORE" "session record \`$body\`: nothing removed"
done
run --pr 7
check "$RC" "0" "an unreadable session record, --pr: exit 0, no session being read"
check "$(pads)" "s1/scratchpad s2/scratchpad s3/scratchpad s4/scratchpad s5/scratchpad s6/scratchpad s7/scratchpad s8/scratchpad s9/scratchpad " \
  "--pr with running sessions: no scratchpad is touched"
check "$(printf '%s ' "$PRIMARY/.claude/tmp/"*)" "$PRIMARY/.claude/tmp/other-9 $PRIMARY/.claude/tmp/task-17 " \
  "--pr with running sessions: the PR's scratch still goes"

# A config directory that cannot be searched, readable or not.
build_sessions sessions-unsearchable
BEFORE=$(snapshot)
for mode in 600 000; do
  chmod "$mode" "$OTHER_CONFIG"
  run --all --own-scratchpad "$PAD" --review-state --scratchpad --tmp
  chmod 755 "$OTHER_CONFIG"
  check "$RC:$OUT" "1:" "config directory of mode $mode: exit 1, nothing on stdout"
  check_contains "$ERR" "cannot look up $OTHER_CONFIG/sessions: Permission denied; nothing was removed" \
    "config directory of mode $mode: stderr names the directory"
  check "$(snapshot)" "$BEFORE" "config directory of mode $mode: nothing removed"
done

# refused <message> <label> -- run --all with LOCKED at mode 000, and check
# that it exits 1 with <message> on stderr and nothing removed.
refused() {
  BEFORE=$(snapshot)
  chmod 000 "$LOCKED"
  run --all --own-scratchpad "$PAD" --review-state --scratchpad --tmp
  chmod 755 "$LOCKED"
  check "$RC:$OUT" "1:" "$2: exit 1, nothing on stdout"
  check_contains "$ERR" "$1; nothing was removed" "$2: stderr names the path"
  check "$(snapshot)" "$BEFORE" "$2: nothing removed"
}

# A config directory, or its sessions/, behind a directory that cannot be
# searched.
build_sessions sessions-locked-parent
LOCKED="$CASE/locked"
mkdir "$LOCKED"
mv "$CASE/elsewhere" "$LOCKED/cfg"
CONFIG_VAR="$LOCKED/cfg"
refused "cannot look up $LOCKED/cfg: Permission denied" "CLAUDE_CONFIG_DIR under a locked directory"

build_sessions sessions-locked-account
LOCKED="$CASE/locked"
mkdir "$LOCKED"
mv "$OTHER_CONFIG" "$LOCKED/work"
ln -s "$LOCKED/work" "$OTHER_CONFIG"
refused "cannot look up $OTHER_CONFIG: Permission denied" "an account's directory linked into a locked one"

build_sessions sessions-locked-records
LOCKED="$CASE/locked"
mkdir "$LOCKED"
mv "$OTHER_CONFIG/sessions" "$LOCKED/sessions"
ln -s "$LOCKED/sessions" "$OTHER_CONFIG/sessions"
refused "cannot look up $OTHER_CONFIG/sessions: Permission denied" "sessions/ linked into a locked directory"

# A sessions/ that cannot be listed.
build_sessions sessions-unlistable
LOCKED="$OTHER_CONFIG/sessions"
refused "cannot read the session records in $OTHER_CONFIG/sessions" "sessions/ of mode 000"

# A running session's transcript that cannot be read, of this repository
# (s4), of another one (s5) and of the session running the cleanup (s1),
# while the dead s2's transcript names the same scratchpad.
build_sessions sessions-unreadable-transcript
for id in s1 s4 s5; do
  environment "$PRIMARY" "$SESSIONS/$id/scratchpad" >>"$CONFIG/projects/-p/s2.jsonl"
done
for LOCKED in "$CONFIG/projects/-p/s1.jsonl" "$OTHER_CONFIG/projects/-p/s4.jsonl" "$CONFIG/projects/-p/s5.jsonl"; do
  refused "cannot read the running session's transcript $LOCKED" "a running session's transcript ${LOCKED##*/} of mode 000"
done

# A directory such a transcript lies in that cannot be read.
for LOCKED in "$OTHER_CONFIG/projects" "$OTHER_CONFIG/projects/-p"; do
  refused "cannot list the transcripts in $OTHER_CONFIG/projects" "${LOCKED#"$OTHER_CONFIG/"} of mode 000"
done
BEFORE=$(snapshot)
chmod 600 "$OTHER_CONFIG/projects/-p"
run --all --own-scratchpad "$PAD"
chmod 755 "$OTHER_CONFIG/projects/-p"
check "$RC:$OUT" "1:" "projects/-p of mode 600: exit 1, nothing on stdout"
check "$(snapshot)" "$BEFORE" "projects/-p of mode 600: nothing removed"

# Such a directory behind a symlink, locked and then readable.
build_sessions sessions-linked-project
environment "$PRIMARY" "$SESSIONS/s4/scratchpad" >>"$CONFIG/projects/-p/s2.jsonl"
LOCKED="$CASE/locked"
mkdir "$LOCKED"
mv "$OTHER_CONFIG/projects/-p" "$LOCKED/p"
ln -s "$LOCKED/p" "$OTHER_CONFIG/projects/-p"
refused "cannot look up $OTHER_CONFIG/projects/-p: Permission denied" "a project's directory linked into a locked one"
run --all --own-scratchpad "$PAD"
check "$RC" "0" "a project's directory that is a readable symlink: exit 0"
check "$(pads)" "s1/scratchpad s4/scratchpad s5/scratchpad s6/scratchpad s9/scratchpad " \
  "a project's directory that is a readable symlink: its running session's scratchpad is kept"

build_sessions sessions-locked-projects
LOCKED="$CASE/locked"
mkdir "$LOCKED"
mv "$OTHER_CONFIG/projects" "$LOCKED/projects"
ln -s "$LOCKED/projects" "$OTHER_CONFIG/projects"
refused "cannot look up $OTHER_CONFIG/projects: Permission denied" "projects/ linked into a locked directory"

# A dead session's unreadable transcript, and its unreadable directory of
# subagent transcripts, are passed over, also while a running session has
# no transcript.
build_sessions sessions-unreadable-dead
rm "$OTHER_CONFIG/projects/-p/s4.jsonl"
chmod 000 "$CONFIG/projects/-p/s3.jsonl" "$CONFIG/projects/-p/s2"
run --all --own-scratchpad "$PAD"
chmod 755 "$CONFIG/projects/-p/s3.jsonl" "$CONFIG/projects/-p/s2"
check "$RC" "0" "a dead session's unreadable transcript: exit 0"
check "$(pads)" "s1/scratchpad s3/scratchpad s4/scratchpad s5/scratchpad s6/scratchpad s9/scratchpad " \
  "a dead session's unreadable transcript: its scratchpad is left, and the other dead sessions' go"

# A home directory that can be searched and not listed, which hides the
# accounts' directories in it.
build_sessions sessions-unlistable-home
BEFORE=$(snapshot)
chmod 300 "$HOME_DIR"
run --all --own-scratchpad "$PAD" --review-state --scratchpad --tmp
chmod 755 "$HOME_DIR"
check "$RC:$OUT" "1:" "a home directory of mode 300: exit 1, nothing on stdout"
check_contains "$ERR" "cannot list the home directory $HOME_DIR; nothing was removed" \
  "a home directory of mode 300: stderr names it"
check "$(snapshot)" "$BEFORE" "a home directory of mode 300: nothing removed"

# What is absent, or no directory, holds no record and is passed over.
build_sessions sessions-no-directory
echo '{}' >"$HOME_DIR/.claude.json"
ln -s "$CASE/nowhere" "$HOME_DIR/.claude.gone"
mkdir "$HOME_DIR/.claude.new" "$HOME_DIR/.claude.odd"
echo x >"$HOME_DIR/.claude.odd/sessions"
for CONFIG_VAR in "$CASE/nowhere/cfg" "$HOME_DIR/.claude.json" "$HOME_DIR/.claude.json/cfg"; do
  run --all --own-scratchpad "$PAD" --dry-run
  check "$RC:$ERR" "0:" "CLAUDE_CONFIG_DIR=${CONFIG_VAR#"$CASE/"}, and other paths that are no directory: exit 0"
done
CONFIG_VAR=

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

# --- usage ----------------------------------------------------------------
build usage
BEFORE=$(snapshot)
rm -f "$SERVE/git-default-branch.args"
for args in "" "--dry-run" "--review-state" "--review-state --dry-run" "--stale-locks" "--pr" "--pr 7 --all --own-scratchpad $PAD" "--all" "--pr 7 --own-scratchpad $PAD" \
  "--pr 7 --scratchpad" "--pr 7 --tmp" "--scratchpad" "--tmp" "--all --scratchpad" "--all --scratchpad $PAD" \
  "--all --own-scratchpad $CASE" "--all --own-scratchpad $SESSIONS/s9/scratchpad" "--pr 7 --bogus"; do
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
