#!/usr/bin/env bash
#
# sdlc-readiness-stamp-test.sh -- drive plugins/sdlc/bin/sdlc-readiness-stamp
# against a scratch clone of a local bare origin, a stub issue-view serving
# a case's blocked-by rows and body, and a stub issue-comment keeping the
# one marker comment in a file: `check` with no stamp, `match` on an
# unchanged origin and on one whose change touches no listed file, `diff`
# on a rename from a listed path and on a rename onto one, `full`
# for a changed body, a changed blocked-by edge, a changed sdlc version,
# an unreadable stamp, a stamped commit origin no longer carries and a
# Jira tracker, blank lines before its front matter included; a blocked-by
# reference spelled another way still matching; `write` composing the stamp
# from the files-affected section and --file, an absolute --file inside the
# tree stored repo-relative, and editing it in place; and `write` refusing,
# with nothing written, a dirty tree, an untracked file, a HEAD origin
# lacks, a --commit that is not HEAD, an unknown --commit, an absolute
# --file outside the tree, a --file with a `..` component and a Jira
# tracker; `write --fast-forward` pulling a clone behind origin and
# stamping the new HEAD when no stamped file changed, a clone whose fetch
# refspec maps only another branch included, and refusing, with
# nothing written, a stamped file changed or renamed onto, a --commit that
# is not an ancestor, another branch, a detached HEAD, a dirty tree, a
# pull that cannot fast-forward and a clean clone ahead of an unmoved
# origin, the last five leaving the checkout where it was, and a stamped
# path named like a rename status read as a path; the issue's short, full
# and URL forms naming the same stamp;
# and the usage errors, an issue in another repository included.
#
# Needs bash, git, jq, the POSIX utilities,
# plugins/git-tools/bin/git-default-branch and
# plugins/github-tools/bin/github-ref in the same checkout. Reaches no
# network.
#
# Usage: sdlc-readiness-stamp-test.sh    (exit 0 when every case passes)

set -uo pipefail

TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
STAMP="$TEST_DIR/../sdlc-readiness-stamp"
DEFAULT_BRANCH="$(cd "$TEST_DIR/../../../git-tools/bin" && pwd)/git-default-branch"
GITHUB_REF="$(cd "$TEST_DIR/../../../github-tools/bin" && pwd)/github-ref"
VERSION=$(jq -r .version "$TEST_DIR/../../.claude-plugin/plugin.json")
SANDBOX="$(mktemp -d "${TMPDIR:-/tmp}/sdlc-readiness-stamp-test.XXXXXX")"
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

# check_contains <actual> <substring> <label>: passes when the actual
# text contains the substring.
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

export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1

# The origin, the clone the script runs in, and a second clone that moves
# origin's main.
ORIGIN="$SANDBOX/origin.git"
REPO="$SANDBOX/repo"
PUSHER="$SANDBOX/pusher"
git init -q --bare -b main "$ORIGIN"
git clone -q "$ORIGIN" "$PUSHER" 2>/dev/null
mkdir -p "$PUSHER/src"
printf 'a\n' >"$PUSHER/src/a.sh"
printf 'b\n' >"$PUSHER/src/b.sh"
printf 'other\n' >"$PUSHER/other.txt"
git -C "$PUSHER" add -A
git -C "$PUSHER" commit -q -m base
git -C "$PUSHER" push -q origin HEAD:main
git clone -q "$ORIGIN" "$REPO"

# push_change <message> <git command>...: run the command in the pusher,
# commit everything and push it to origin's main.
push_change() {
  local msg=$1
  shift
  git -C "$PUSHER" "$@"
  git -C "$PUSHER" add -A
  git -C "$PUSHER" commit -q -m "$msg"
  git -C "$PUSHER" push -q origin HEAD:main
}

# The stubs: issue-view prints the title, URL, the rows in `rows` and the
# body in `body.md`; issue-comment reads and writes the marker comment in
# `comment`, logging each write to `writes`; gh resolves origin's URL to
# github.com/Acme/Widgets for github-ref and fails every other call, so
# git-default-branch falls back to origin's HEAD symref.
mkdir -p "$SANDBOX/bin"
cat >"$SANDBOX/bin/issue-view" <<EOF
#!/bin/sh
n=\${1##*#}
printf '#%s Stub    (OPEN)\nhttps://github.com/Acme/Widgets/issues/%s\n\nLabels:     (none)\n\n' "\$n" "\$n"
cat "$SANDBOX/rows"
printf '\nBody:\n'
cat "$SANDBOX/body.md"
EOF
cat >"$SANDBOX/bin/issue-comment" <<EOF
#!/bin/sh
if [ "\$2" = --read ]; then
  [ ! -f "$SANDBOX/comment" ] || cat "$SANDBOX/comment"
  exit 0
fi
cp "\$3" "$SANDBOX/comment"
echo write >>"$SANDBOX/writes"
echo "Commented on issue #\$1."
EOF
cat >"$SANDBOX/bin/gh" <<'EOF'
#!/bin/sh
[ "$1 $2 $4 $5" = "repo view --json url" ] || exit 1
echo https://github.com/Acme/Widgets
EOF
printf '#!/bin/sh\nexec "%s" "$@"\n' "$DEFAULT_BRANCH" >"$SANDBOX/bin/git-default-branch"
printf '#!/bin/sh\nexec "%s" "$@"\n' "$GITHUB_REF" >"$SANDBOX/bin/github-ref"
chmod +x "$SANDBOX/bin/"*

# serve <blocked-by line>...: the `Blocked by:` rows the stub prints.
serve() {
  printf 'Blocked by:\n' >"$SANDBOX/rows"
  if [ "$#" -eq 0 ]; then printf '  (none)\n' >>"$SANDBOX/rows"; else printf '  - %s\n' "$@" >>"$SANDBOX/rows"; fi
}

BODY="## Summary

Do the thing.

\`\`\`markdown
## Files affected (floor)

- \`fenced/ignored.sh\` (new)
\`\`\`

## Files affected (floor)

- \`src/a.sh\` (update)
- \`src/new.sh\` (new)"
printf '%s\n' "$BODY" >"$SANDBOX/body.md"
serve '#5 Blocker' 'other/repo#6 Elsewhere'

# run <arg>...: run the script from the clone with the stubs on PATH,
# leaving stdout in OUT, stderr in the sandbox's `err` and the status
# in RC.
run() {
  OUT=$(cd "$REPO" && PATH="$SANDBOX/bin:$PATH" "$STAMP" "$@" 2>"$SANDBOX/err")
  RC=$?
}

# writes: how many times the stub issue-comment wrote the stamp.
writes() {
  if [ -f "$SANDBOX/writes" ]; then grep -c '' "$SANDBOX/writes"; else echo 0; fi
}

# sync: bring the clone's main to origin's.
sync() {
  git -C "$REPO" pull -q --ff-only origin main
}

# --- usage ------------------------------------------------------------

run
check "$RC" 2 "usage: no arguments"
run check
check "$RC" 2 "usage: check with no issue"
run check 7 extra
check "$RC" 2 "usage: check takes one issue"
run check x7
check "$RC" 2 "usage: not an issue number"
run write 7
check "$RC" 2 "usage: write needs --commit"
run write 7 --commit
check "$RC" 2 "usage: --commit needs a value"
run write 7 --commit abc --bogus x
check "$RC" 2 "usage: unknown write argument"
run frob 7
check "$RC" 2 "usage: unknown mode"

# --- check before any stamp --------------------------------------------

run check 7
check "$RC:$OUT" "0:full the issue carries no stamp" "check: no stamp is full"

# --- write ------------------------------------------------------------

HEAD0=$(git -C "$REPO" rev-parse HEAD)
run write '#7' --commit "$HEAD0" --file other.txt --file ./src/a.sh
check "$RC" 0 "write: a clean tree at origin's tip writes the stamp"
check "$(writes)" 1 "write: one write"
STORED=$(cat "$SANDBOX/comment")
check "$(printf '%s\n' "$STORED" | head -n 1)" "## Orchestrate readiness" "write: the stamp opens with the marker"
FENCE='```'
check "$(printf '%s\n' "$STORED" | sed -n "/^${FENCE}yaml\$/,/^${FENCE}\$/p" | sed -n '4,9p')" "sdlc-version: $VERSION
files:
  - other.txt
  - src/a.sh
  - src/new.sh
$FENCE" "write: the version, and the files sorted and unique, a fenced section's path left out"
check "$(printf '%s\n' "$STORED" | grep '^commit: ')" "commit: $HEAD0" "write: the commit"
[[ $(printf '%s\n' "$STORED" | grep '^hash: ') =~ ^hash:\ [0-9a-f]{64}$ ]] && H=ok || H=bad
check "$H" ok "write: the hash is 64 hex digits"

run check 7
check "$RC:$OUT" "0:match" "check: an unchanged origin matches"
for form in Widgets#7 acme/widgets#7 github.com/Acme/Widgets#7 https://github.com/Acme/Widgets/issues/7; do
  run check "$form"
  check "$RC:$OUT" "0:match" "check: $form names the same issue as 7"
done
run check other/repo#7
check "$RC" 2 "usage: an issue in another repository"
check_contains "$(cat "$SANDBOX/err")" "is not in this checkout's repository, github.com/Acme/Widgets" \
  "usage: the message names the checkout's repository"

# A full form needs no origin to parse, so the checkout's own repository is
# the first thing to fail: with no origin, github-ref says it resolves none;
# with an ssh origin whose `ssh -G` fails, github-ref fails, and the stamp
# says that rather than that there is no repository.
# Renaming the remote away and back keeps its remote-tracking refs, which
# the cases below read.
git -C "$REPO" remote rename origin kept
run check github.com/Acme/Widgets#7
check "$RC:$OUT:$(tail -n 1 "$SANDBOX/err")" "1::sdlc-readiness-stamp: github-ref origin resolved no repository for this checkout" \
  "check, no origin: exit 1 saying the checkout resolves no repository"
git -C "$REPO" remote rename kept origin
git -C "$REPO" remote set-url origin git@h-alias:Acme/Widgets
printf '#!/bin/sh\necho "stub ssh: bad configuration" >&2\nexit 255\n' >"$SANDBOX/bin/ssh"
chmod +x "$SANDBOX/bin/ssh"
run check github.com/Acme/Widgets#7
check "$RC:$OUT:$(cat "$SANDBOX/err")" "1::stub ssh: bad configuration
github-ref: ssh -G h-alias failed (exit 255)
sdlc-readiness-stamp: github-ref origin failed (exit 1)" \
  "check, ssh -G fails for the origin: github-ref's error, then the stamp's line naming its exit, not a missing repository"
rm "$SANDBOX/bin/ssh"
git -C "$REPO" remote set-url origin "$ORIGIN"

serve 'github.com/acme/widgets#5 Blocker' 'Other/Repo#6 Elsewhere'
run check 7
check "$OUT" "match" "check: a blocked-by reference spelled another way still matches"
serve '#5 Blocker' 'other/repo#6 Elsewhere'

# --- the diff from the stamped commit ------------------------------------

push_change "touch an unlisted file" rm -q src/b.sh
run check 7
check "$OUT" "match" "check: a diff touching no listed file matches"

push_change "touch a listed file" mv src/a.sh src/a2.sh
HEAD1=$(git -C "$PUSHER" rev-parse HEAD)
run check 7
check "$RC:$OUT" "0:diff $HEAD0..$HEAD1
touched src/a.sh
kept other.txt
kept src/new.sh" "check: a rename from a listed file is diff, naming it touched and the rest kept"

push_change "rename onto a listed path" mv other.txt src/new.sh
sync
HEAD2=$(git -C "$REPO" rev-parse HEAD)
run write 7 --commit "$HEAD2" --file other.txt
check "$RC:$(writes)" "0:2" "write: a second write"
check "$(grep -c '^## Orchestrate readiness$' "$SANDBOX/comment")" 1 "write: the stamp is replaced, not appended to"
check "$(grep '^commit: ' "$SANDBOX/comment")" "commit: $HEAD2" "write: the new commit"
push_change "rename onto a listed path" mv src/a2.sh src/a.sh
HEAD3=$(git -C "$PUSHER" rev-parse HEAD)
run check 7
check "$OUT" "diff $HEAD2..$HEAD3
touched src/a.sh
kept other.txt
kept src/new.sh" "check: a rename onto a listed path is diff"

# --- full -------------------------------------------------------------

sync
HEAD4=$(git -C "$REPO" rev-parse HEAD)
run write 7 --commit "$HEAD4"
check "$RC" 0 "write: a stamp at the new tip"
run check 7
check "$OUT" "match" "check: matches at the new tip"

printf '%s\nOne more line.\n' "$BODY" >"$SANDBOX/body.md"
run check 7
check "$RC:$OUT" "0:full the body or a blocked-by edge changed since the stamp" "check: a changed body is full"
printf '%s\n' "$BODY" >"$SANDBOX/body.md"

serve '#5 Blocker'
run check 7
check "$OUT" "full the body or a blocked-by edge changed since the stamp" "check: a removed blocked-by edge is full"
serve '#5 Blocker' 'other/repo#6 Elsewhere' '#9 New blocker'
run check 7
check "$OUT" "full the body or a blocked-by edge changed since the stamp" "check: an added blocked-by edge is full"
serve '#5 Blocker' 'other/repo#6 Elsewhere'
run check 7
check "$OUT" "match" "check: the original edges match again"

cp "$SANDBOX/comment" "$SANDBOX/comment.good"
sed 's/^sdlc-version: .*/sdlc-version: 0.0.1/' "$SANDBOX/comment.good" >"$SANDBOX/comment"
run check 7
check "$OUT" "full the stamp was graded by sdlc 0.0.1, not $VERSION" "check: another sdlc version is full"

sed '/^commit: /d' "$SANDBOX/comment.good" >"$SANDBOX/comment"
run check 7
check "$OUT" "full the stamp is unreadable" "check: a stamp with no commit is unreadable"
sed 's/^hash: .*/hash: nothex/' "$SANDBOX/comment.good" >"$SANDBOX/comment"
run check 7
check "$OUT" "full the stamp is unreadable" "check: a malformed hash is unreadable"
printf '## Orchestrate readiness\n\nno block here\n' >"$SANDBOX/comment"
run check 7
check "$OUT" "full the stamp is unreadable" "check: a stamp with no yaml block is unreadable"
cp "$SANDBOX/comment.good" "$SANDBOX/comment"

# Origin's main rewritten to a history without the stamped commit.
git -C "$PUSHER" checkout -q --orphan rewritten
git -C "$PUSHER" commit -q -m "rewritten history"
git -C "$PUSHER" push -q -f origin rewritten:main
run check 7
check "$RC:$OUT" "0:full the stamped commit $HEAD4 is not an ancestor of origin/main" \
  "check: a stamped commit origin no longer carries is full"

# --- write refusals -----------------------------------------------------

git -C "$REPO" fetch -q origin
git -C "$REPO" reset -q --hard origin/main
TIP=$(git -C "$REPO" rev-parse HEAD)
before=$(writes)
printf 'dirty\n' >>"$REPO/src/new.sh"
run write 7 --commit "$TIP"
check "$RC:$OUT" "3:refused: the working tree has uncommitted changes or untracked files; no stamp was written" \
  "write: a modified file refuses"
git -C "$REPO" checkout -q -- .
printf 'new\n' >"$REPO/untracked.txt"
run write 7 --commit "$TIP"
check "$RC" 3 "write: an untracked file refuses"
rm "$REPO/untracked.txt"

printf 'local\n' >"$REPO/local.txt"
git -C "$REPO" add local.txt
git -C "$REPO" commit -q -m local
LOCAL=$(git -C "$REPO" rev-parse HEAD)
run write 7 --commit "$LOCAL"
check "$RC" 3 "write: a HEAD origin lacks refuses"
check_contains "$OUT" "are not one commit" "write: the refusal names the three commits"
run write 7 --commit "$TIP"
check "$RC" 3 "write: a --commit that is not HEAD refuses"
git -C "$REPO" reset -q --hard "$TIP"
run write 7 --commit 0123456789abcdef0123456789abcdef01234567
check "$RC:$OUT" "3:refused: --commit 0123456789abcdef0123456789abcdef01234567 names no commit in this clone; no stamp was written" \
  "write: an unknown --commit refuses"
run write 7 --commit "$TIP" --file /elsewhere/x.sh
check "$RC:$OUT" "3:refused: --file /elsewhere/x.sh is not a repo-relative path inside the working tree; no stamp was written" \
  "write: an absolute --file outside the tree refuses"
run write 7 --commit "$TIP" --file src/../other.txt
check "$RC" 3 "write: a --file with a .. component refuses"
check "$(writes)" "$before" "write: no refusal wrote anything"

ROOT=$(git -C "$REPO" rev-parse --show-toplevel)
run write 7 --commit "$TIP" --file "$ROOT/src/a.sh"
check "$RC" 0 "write: the clean tip writes again"
check "$(grep -c '^  - src/a.sh$' "$SANDBOX/comment")" 1 "write: an absolute --file inside the tree is stored repo-relative"

# --- write --fast-forward -------------------------------------------------

# A clone behind origin, by a change touching no stamped file.
printf 'u\n' >"$PUSHER/unstamped.txt"
push_change "touch an unstamped file" add -A
FF1=$(git -C "$PUSHER" rev-parse HEAD)
before=$(writes)
run write 7 --commit "$TIP" --file other.txt
check "$RC" 3 "fast-forward: without it, a clone behind origin still refuses"
check "$(git -C "$REPO" rev-parse HEAD)" "$TIP" "fast-forward: without it, the checkout does not move"
run write 7 --fast-forward --commit "$TIP" --file other.txt
check "$RC:$(writes)" "0:$((before + 1))" "fast-forward: an untouched diff writes the stamp"
check "$(git -C "$REPO" rev-parse HEAD)" "$FF1" "fast-forward: the checkout is pulled to origin's tip"
check "$(grep '^commit: ' "$SANDBOX/comment")" "commit: $FF1" "fast-forward: the stamp carries the new HEAD"

# A change to a stamped file, and a rename onto a --file path.
printf 'a2\n' >"$PUSHER/src/a.sh"
push_change "touch a stamped file" add -A
push_change "rename onto a --file path" mv unstamped.txt other.txt
FF2=$(git -C "$PUSHER" rev-parse HEAD)
before=$(writes)
run write 7 --fast-forward --commit "$FF1" --file other.txt
check "$RC:$OUT" "3:refused: a stamped file changed between --commit ($FF1) and HEAD ($FF2); grade the issue again at HEAD; no stamp was written
touched other.txt
touched src/a.sh" "fast-forward: a touched stamped file refuses, one line per touched path"
check "$(writes)" "$before" "fast-forward: a touched stamped file writes nothing"
check "$(git -C "$REPO" rev-parse HEAD)" "$FF2" "fast-forward: the refusal leaves the checkout at the new HEAD"

# A --commit that is not an ancestor of the new HEAD.
git -C "$REPO" checkout -q -b side
printf 'side\n' >"$REPO/side.txt"
git -C "$REPO" add side.txt
git -C "$REPO" commit -q -m side
SIDE=$(git -C "$REPO" rev-parse HEAD)
git -C "$REPO" checkout -q main
run write 7 --fast-forward --commit "$SIDE"
check "$RC:$OUT" "3:refused: --commit ($SIDE) is not an ancestor of HEAD ($FF2) after the pull; no stamp was written" \
  "fast-forward: a --commit that is not an ancestor refuses"

# Refusals that move nothing, each with origin ahead of the clone.
printf 'more\n' >"$PUSHER/more.txt"
push_change "move origin on" add -A
git -C "$REPO" checkout -q side
run write 7 --fast-forward --commit "$SIDE"
check "$RC:$OUT" "3:refused: the working tree is on side, not the default branch main; no stamp was written" \
  "fast-forward: another branch refuses"
check "$(git -C "$REPO" rev-parse HEAD)" "$SIDE" "fast-forward: another branch is not moved"
git -C "$REPO" checkout -q --detach main
run write 7 --fast-forward --commit "$FF2"
check "$RC:$OUT" "3:refused: the working tree is on a detached HEAD, not the default branch main; no stamp was written" \
  "fast-forward: a detached HEAD refuses"
check "$(git -C "$REPO" rev-parse HEAD)" "$FF2" "fast-forward: a detached HEAD is not moved"
git -C "$REPO" checkout -q main
printf 'dirty\n' >>"$REPO/src/new.sh"
run write 7 --fast-forward --commit "$FF2"
check "$RC:$OUT" "3:refused: the working tree has uncommitted changes or untracked files; no stamp was written" \
  "fast-forward: a modified file refuses"
git -C "$REPO" checkout -q -- .
printf 'new\n' >"$REPO/untracked.txt"
run write 7 --fast-forward --commit "$FF2"
check "$RC" 3 "fast-forward: an untracked file refuses"
rm "$REPO/untracked.txt"
check "$(git -C "$REPO" rev-parse HEAD)" "$FF2" "fast-forward: a dirty tree is not moved"

# A local commit origin lacks: the pull cannot fast-forward.
printf 'local\n' >"$REPO/local2.txt"
git -C "$REPO" add local2.txt
git -C "$REPO" commit -q -m local2
LOCAL2=$(git -C "$REPO" rev-parse HEAD)
run write 7 --fast-forward --commit "$LOCAL2"
check "$RC" 3 "fast-forward: a failed pull refuses"
check "$(printf '%s\n' "$OUT" | head -n 1)" "refused: git pull --ff-only origin main failed; no stamp was written" \
  "fast-forward: the refusal names the pull"
[ "$(printf '%s\n' "$OUT" | grep -c '')" -gt 1 ] && P=ok || P=bad
check "$P" ok "fast-forward: the pull's error follows the refusal line"
check "$(git -C "$REPO" rev-parse HEAD)" "$LOCAL2" "fast-forward: a failed pull does not move the checkout"
check "$(writes)" "$before" "fast-forward: no refusal wrote anything"
git -C "$REPO" fetch -q origin
git -C "$REPO" reset -q --hard origin/main
TIP=$(git -C "$REPO" rev-parse HEAD)

# A clean clone ahead of an unmoved origin: the pull succeeds and moves
# nothing, and HEAD is not origin's main.
printf 'ahead\n' >"$REPO/ahead.txt"
git -C "$REPO" add ahead.txt
git -C "$REPO" commit -q -m ahead
AHEAD=$(git -C "$REPO" rev-parse HEAD)
run write 7 --fast-forward --commit "$TIP"
check "$RC:$OUT" "3:refused: HEAD ($AHEAD) is not origin/main ($TIP) after the pull; the checkout holds commits origin does not have; no stamp was written" \
  "fast-forward: a clone ahead of origin refuses"
check "$(writes)" "$before" "fast-forward: a clone ahead of origin writes nothing"
check "$(git -C "$REPO" rev-parse HEAD)" "$AHEAD" "fast-forward: a clone ahead of origin is not moved"
git -C "$REPO" reset -q --hard "$TIP"

# A stamped file whose name is a rename status token, added beside another.
printf 'r\n' >"$PUSHER/R"
printf 'x\n' >"$PUSHER/x"
push_change "add files named like status tokens" add -A
FF3=$(git -C "$PUSHER" rev-parse HEAD)
run write 7 --fast-forward --commit "$TIP" --file R
check "$RC:$OUT" "3:refused: a stamped file changed between --commit ($TIP) and HEAD ($FF3); grade the issue again at HEAD; no stamp was written
touched R" "fast-forward: a path named like a rename status is read as a path"
check "$(writes)" "$before" "fast-forward: a path named like a rename status writes nothing"
TIP=$FF3

# A clone whose fetch refspec maps only another branch: the pull alone
# would leave origin/main at the old tip.
git -C "$PUSHER" push -q origin HEAD:refs/heads/other
git -C "$REPO" config remote.origin.fetch '+refs/heads/other:refs/remotes/origin/other'
printf 'n\n' >"$PUSHER/narrow.txt"
push_change "move origin under a narrowed refspec" add -A
FF4=$(git -C "$PUSHER" rev-parse HEAD)
before=$(writes)
run write 7 --fast-forward --commit "$TIP" --file other.txt
check "$RC:$(writes)" "0:$((before + 1))" "fast-forward: a narrowed fetch refspec still writes the stamp"
check "$(git -C "$REPO" rev-parse HEAD)" "$FF4" "fast-forward: a narrowed fetch refspec pulls to origin's tip"
check "$(git -C "$REPO" rev-parse refs/remotes/origin/main)" "$FF4" "fast-forward: a narrowed fetch refspec still moves origin/main"
check "$(grep '^commit: ' "$SANDBOX/comment")" "commit: $FF4" "fast-forward: a narrowed fetch refspec stamps the pulled tip"
git -C "$REPO" config remote.origin.fetch '+refs/heads/*:refs/remotes/origin/*'
TIP=$FF4

# --- Jira ----------------------------------------------------------------

mkdir -p "$REPO/.issues"
printf -- '---\nschema-version: 7\nissues: jira\n---\n' >"$REPO/.issues/repo-config.md"
run check 7
check "$RC:$OUT" "0:full the tracker is Jira, which carries no stamp" "Jira: check is full"
before=$(writes)
run write 7 --commit "$TIP"
check "$RC:$OUT" "3:refused: the tracker is Jira, which carries no stamp; no stamp was written" "Jira: write refuses"
check "$(writes)" "$before" "Jira: nothing written"
printf -- '\n\n---\nissues: Jira\n---\n' >"$REPO/.issues/repo-config.md"
run check 7
check "$RC:$OUT" "0:full the tracker is Jira, which carries no stamp" "Jira: blank lines before the front matter are skipped"
rm -r "$REPO/.issues"

echo
if [ "$FAILURES" -eq 0 ]; then
  echo "all cases passed"
  exit 0
fi
echo "$FAILURES failure(s)"
exit 1
