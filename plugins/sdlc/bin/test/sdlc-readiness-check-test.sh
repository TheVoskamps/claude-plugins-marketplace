#!/usr/bin/env bash
#
# sdlc-readiness-check-test.sh -- drive plugins/sdlc/bin/sdlc-readiness-check
# against a scratch repository and a stub issue-view serving a case's
# header and body: each refusal -- a closed issue, an open closing PR
# beside closed and merged ones, local branches naming the issue in a
# batch or under a prefix segment beside branches that do not, a
# status outside the allowed names, matched case-insensitively, no
# status, and a repo with no status slot -- refusals together, the body
# left ungraded on a refusal, a body with no purpose section, one with
# an empty one, one holding only HTML comments, one whose text sits
# beside an HTML comment, one whose only block is a fenced block, empty
# or not, a paragraph of inline HTML or an image with no alt text, each
# way HTML comments, fences and `### ` headings combine in it, setext
# and ATX headings and thematic breaks, and a list or block quote holding
# only those, and the lines over a setext-shaped line that stay text,
# lines that
# look like fence lines and open or close none, inside the section and
# out, a closed fence holding a `## ` line, a fence left open that a
# later section's fence line closes, a fence or an HTML comment left
# open at the end of the body, swallowing the sections after it with no
# gap of its own, before any section too, a fence left open in a block
# quote or a list item, a `## ` line
# inside an HTML block, a setext level-2 heading, level-2 and level-3
# headings inside a block quote or a list item, which start nothing, a
# body written with lone carriage returns or CRLF, link reference
# definitions alone and over a setext-shaped line, `<!-->` and `<!--->`
# as whole comments, and one whose
# section carries text beside an outside-facts section that lists a
# path, each check key passing and failing, an unkeyed bullet, an
# unknown key, malformed arguments, paths that leave the repo root,
# start with '-', or name a glob, a directory, a FIFO or the root
# itself, symlinks that stay inside the root and symlinks that lead out
# of it, a [no-match] path absent from the tree, a hostile ERE, the
# line a [no-match-multiline] match starts on and its `.` stopping at a
# newline unless the regex sets (?s), a pattern grep or perl rejects
# under each pattern key, a Perl code group, a file the executed keys
# cannot read,
# fenced blocks, a wrapped bullet and one a nested list item continues,
# each quoted as written on one line, a bullet and a paragraph over a
# table, a pattern wrapped onto a second line, a pattern whose `in` or
# paths wrap onto the next line, items holding only a
# comment, an empty code block, an empty nested item or a thematic
# break, which are no bullet, an item ending in an HTML block, a key after five or more blanks or two tabs, a
# bullet whose text opens on the line after its marker and one holding a
# backslash, Semantic bullets written with any marker and lines that are
# no item of a list under the heading, an item that ends in a tag in a
# later block or a nested item, a setext heading over a list of paths,
# every malformed line under
# `### Mechanical`, a failing bullet under each of the two acceptance
# sections and one under an ungraded `## Acceptance`, the mechanical gap
# for `## Acceptance`, the unlabelled gap for a list of paths under a
# heading the grammar does not name, whatever its text, a negated files
# heading included, over any list item that lists a path and never read
# as the files-affected list, no gap for a section mixing path and
# non-path items, items holding a setext heading, opening with an HTML
# tag or holding an HTML block among them, a prose section, backticked
# tokens that are not paths
# or a section with no list item, a files heading below level 2 inside
# the files-affected section and inside an acceptance section, a body
# with neither acceptance section, beside an `## Acceptance` holding
# bullets, `*`, numbered from 1 or not, task, HTML-opening, indented or
# nested items, and one holding none outside a fence, or only lines
# cmark-gfm holds as code or paragraph text, sections with no bullet, issue-view, git-issue-branch or
# cmark-gfm missing from PATH, an issue-view printing no `closed-by:` row, a call
# with no --allow-status, the issue's short, full and URL forms, and an
# issue in another repository.
# A bullet that would write into the sandbox if anything ran it leaves a
# marker file, and each case carrying one checks that none appeared; a
# stub `gh` leaves one too, so a case also shows nothing was written to
# the tracker.
#
# Needs bash, git, perl, cmark-gfm, the POSIX utilities,
# plugins/git-tools/bin/git-issue-branch and
# plugins/github-tools/bin/github-ref in the same checkout. Reaches no
# network.
#
# Usage: sdlc-readiness-check-test.sh    (exit 0 when every case passes)

set -uo pipefail

TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CHECK="$TEST_DIR/../sdlc-readiness-check"
ISSUE_BRANCH="$(cd "$TEST_DIR/../../../git-tools/bin" && pwd)/git-issue-branch"
GITHUB_REF="$(cd "$TEST_DIR/../../../github-tools/bin" && pwd)/github-ref"
SANDBOX="$(mktemp -d "${TMPDIR:-/tmp}/sdlc-readiness-check-test.XXXXXX")"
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

# check_lines <text> <count> <label>: checks that the text holds exactly
# count lines, with or without a trailing newline; an empty text holds
# none.
check_lines() {
  local n
  n=$(printf '%s' "$1" | grep -c '')
  check "$n" "$2" "$3"
}

# The scratch repository. Nothing in it is ever run by the check; the
# test script under tests/ leaves a marker if anything does.
REPO="$SANDBOX/repo"
mkdir -p "$REPO/plugins/demo/.claude-plugin" "$REPO/src" "$REPO/tests" "$SANDBOX/outside"
git -C "$REPO" init -q
git -C "$REPO" remote add origin https://h.example/o/r
echo '{"version": "1.0.0"}' >"$REPO/plugins/demo/.claude-plugin/plugin.json"
printf 'keep\neval x\n' >"$REPO/src/a.sh"
printf 'eval y\n' >"$REPO/src/b.sh"
printf 'a;b|c\n' >"$REPO/src/semi.txt"
printf 'touch "%s/ran-test"\n' "$SANDBOX" >"$REPO/tests/t.sh"
chmod +x "$REPO/tests/t.sh"
printf 'eval z\n' >"$SANDBOX/outside/secret"
ln -s ../outside/secret "$REPO/link"
ln -s ../outside "$REPO/ldir"
ln -s src/b.sh "$REPO/inlink"
ln -s src "$REPO/indir"
mkfifo "$REPO/fifo"

# The stub issue-view prints the title line with the case's state, the
# case's rows, then the case's body, and leaves a `viewed` marker; the
# stub git-issue-branch and github-ref run the real ones; the stub gh
# resolves origin's URL for github-ref and marks any other call.
# viewonly holds the stub issue-view alone, for a PATH that lacks
# git-issue-branch.
mkdir -p "$SANDBOX/bin" "$SANDBOX/viewonly"
cat >"$SANDBOX/bin/issue-view" <<EOF
#!/bin/sh
: >"$SANDBOX/viewed"
n=\${1##*#}
printf '#%s Stub (with parentheses)    (%s)\nhttps://h.example/o/r/issues/%s\n\n' "\$n" "\$(cat "$SANDBOX/state")" "\$n"
cat "$SANDBOX/rows"
printf '\nBody:\n'
cat "$SANDBOX/body.md"
EOF
chmod +x "$SANDBOX/bin/issue-view"
cp "$SANDBOX/bin/issue-view" "$SANDBOX/viewonly/issue-view"
printf '#!/bin/sh\nexec "%s" "$@"\n' "$ISSUE_BRANCH" >"$SANDBOX/bin/git-issue-branch"
chmod +x "$SANDBOX/bin/git-issue-branch"
printf '#!/bin/sh\nexec "%s" "$@"\n' "$GITHUB_REF" >"$SANDBOX/bin/github-ref"
chmod +x "$SANDBOX/bin/github-ref"
cat >"$SANDBOX/bin/gh" <<EOF
#!/bin/sh
if [ "\$1 \$2 \$3 \$4 \$5" = "repo view https://h.example/o/r --json url" ]; then
  echo https://h.example/o/r
  exit 0
fi
: >"$SANDBOX/pwned-gh"
EOF
chmod +x "$SANDBOX/bin/gh"

# serve <state> [<row>...]: the state, and the rows after a `Labels:`
# row, the stub serves until the next call. With no row there is no
# `closed-by:` row, which the check fails on. The default, serve OPEN
# with DEFAULT_ROWS, is an open issue with no status row and no closing
# PR.
serve() {
  printf '%s\n' "$1" >"$SANDBOX/state"
  shift
  printf 'Labels:     (none)\n' >"$SANDBOX/rows"
  [ "$#" -eq 0 ] || printf '%s\n' "$@" >>"$SANDBOX/rows"
}
DEFAULT_ROWS=('Parent:     (none)' 'closed-by: none')
serve OPEN "${DEFAULT_ROWS[@]}"

ALLOW=(--allow-status Todo --allow-status Ready)

# A purpose section with text, which run serves before a body that
# carries no `## Purpose` heading of its own.
PURPOSE="## Purpose

I want the demo to keep working."

# run <body> [<issue> [<check-arg>...]]: runs the check on the issue, 7
# by default, from the repository with the stubs on PATH, with the
# check arguments, ALLOW by default, leaving stdout in OUT and the
# status in RC. A body holding no line `## Purpose` is served after
# PURPOSE.
run() {
  local n=${2:-7}
  case "$NL$1$NL" in
    *"$NL## Purpose$NL"*) printf '%s\n' "$1" >"$SANDBOX/body.md" ;;
    *) printf '%s\n\n%s\n' "$PURPOSE" "$1" >"$SANDBOX/body.md" ;;
  esac
  shift
  [ "$#" -eq 0 ] || shift
  [ "$#" -gt 0 ] || set -- "${ALLOW[@]}"
  OUT=$(cd "$REPO" && PATH="$SANDBOX/bin:$PATH" "$CHECK" "$n" "$@" 2>"$SANDBOX/err")
  RC=$?
}

# no_marker <label>: checks that no marker a case's bullets would leave
# if run, `ran-test` or `pwned*`, and no `pwned-gh` a call to the stub gh
# leaves, exists anywhere in the sandbox.
no_marker() {
  local found
  found=$(find "$SANDBOX" -name 'ran-test' -o -name 'pwned*')
  check "$found" "" "$1: nothing was executed"
}

# A bullet with no text is `-` and a trailing space, spelled `-$SP` so
# no editor strips the space.
SP=' '
NL='
'

FILES_ALL="## Files affected (floor)

- \`plugins/demo/.claude-plugin/plugin.json\` (update)
- \`src/a.sh\` (update)
- \`src/new.sh\` (new)
- \`tests/t.sh\` (update)"

# A body with no gap, and one whose grading would print a gap.
PASSING="$PURPOSE

## Documentation acceptance

### Semantic

- anything"
GAPPED="## Design

- prose only"
# The gap line for a body carrying neither acceptance section.
NEITHER='Acceptance criteria: the body carries neither "## Code and instruction Markdown acceptance" nor "## Documentation acceptance"'

# --- refusals ---------------------------------------------------------

run "$PASSING"
check "$RC:$OUT" "0:" "refusals: an open issue with no closing PR, no branch and no status slot passes"

serve CLOSED "${DEFAULT_ROWS[@]}"
run "$PASSING"
check "$RC:$OUT" "4:Closed: issue 7 is CLOSED, not OPEN" "closed: refused whatever its body"
run "$GAPPED"
check "$RC:$OUT" "4:Closed: issue 7 is CLOSED, not OPEN" "closed: a body with gaps is not graded"
no_marker "closed"

serve OPEN 'Parent:     (none)' 'closed-by: #60 (MERGED), #61 (OPEN), other/repo#62 (CLOSED), #63 (OPEN)'
run "$PASSING"
check "$RC:$OUT" "4:Open closing PR: issue 7 is closed by the open PR #61, #63" \
  "open closing PR: refused, naming only the open PRs"
serve OPEN 'Parent:     (none)' 'closed-by: #60 (MERGED), other/repo#62 (CLOSED)'
run "$PASSING"
check "$RC:$OUT" "0:" "open closing PR: only closed and merged closing PRs pass"
serve OPEN 'Parent:     (none)' 'closed-by: unsupported'
run "$PASSING"
check "$RC:$OUT" "0:" "open closing PR: the Jira backend's unsupported names no PR"
for state in OPEN CLOSED; do
  serve "$state" 'Parent:     (none)'
  run "$PASSING"
  check "$RC:$OUT" "1:" "no closed-by row, $state: exit 1 and no refusal line"
  check_contains "$(cat "$SANDBOX/err")" "needs issue-view from issues 0.19.0 or later" \
    "no closed-by row, $state: the message names the issue-view it needs"
done
serve OPEN "${DEFAULT_ROWS[@]}"

git -C "$REPO" -c user.name=t -c user.email=t@example.com commit -q --allow-empty -m seed
git -C "$REPO" branch issue-12-34-some-slug
git -C "$REPO" branch ab/issue-7-prefixed
git -C "$REPO" branch issue-56
git -C "$REPO" branch issue-123-not-twelve
run "$PASSING" 12
check "$RC:$OUT" "4:Local branch: the local branch issue-12-34-some-slug names issue 12; once no run is using it, delete it with git branch -D issue-12-34-some-slug" \
  "local branch: the batch's first issue is refused, naming the branch and git branch -D"
run "$PASSING" 34
check "$RC:$OUT" "4:Local branch: the local branch issue-12-34-some-slug names issue 34; once no run is using it, delete it with git branch -D issue-12-34-some-slug" \
  "local branch: the batch's second issue is refused too"
run "$PASSING" 7
check "$RC:$OUT" "4:Local branch: the local branch ab/issue-7-prefixed names issue 7; once no run is using it, delete it with git branch -D ab/issue-7-prefixed" \
  "local branch: a branch under a prefix segment names its issue"
run "$PASSING" 3
check "$RC:$OUT" "0:" "local branch: an issue no branch decodes to passes, though its digits appear in one"
run "$PASSING" 56
check "$RC:$OUT" "0:" "local branch: a name that is no convention branch names no issue"
git -C "$REPO" branch -q -D issue-12-34-some-slug ab/issue-7-prefixed issue-56 issue-123-not-twelve

serve OPEN 'Status:     Backlog' "${DEFAULT_ROWS[@]}"
run "$PASSING"
check "$RC:$OUT" "4:Status: issue 7 is at Backlog, not one of the allowed statuses Todo, Ready" \
  "status: Backlog is refused under Todo and Ready"
run "$PASSING" 7 --allow-status backlog --allow-status Todo --allow-status Ready
check "$RC:$OUT" "0:" "status: Backlog passes once added, matched case-insensitively"
run "$PASSING" 7 --allow-status 'Not On Board' --allow-status Backlog
check "$RC:$OUT" "0:" "status: a name the board lacks is no error"
serve OPEN 'Status:     Done' "${DEFAULT_ROWS[@]}"
run "$PASSING"
check "$RC" 4 "status: Done is refused under Todo and Ready"
run "$PASSING" 7 --allow-status Backlog --allow-status Todo --allow-status Ready
check "$RC:$OUT" "4:Status: issue 7 is at Done, not one of the allowed statuses Backlog, Todo, Ready" \
  "status: Done is refused under Backlog, Todo and Ready"
for none in '(none)' '(not on project board)'; do
  serve OPEN "Status:     $none" "${DEFAULT_ROWS[@]}"
  run "$PASSING"
  check "$RC:$OUT" "4:Status: issue 7 has no status; the allowed statuses are Todo, Ready" \
    "status: $none is no status, and the line lists the allowed names"
done

serve CLOSED 'Status:     Done' 'closed-by: #61 (OPEN)'
run "$GAPPED"
check "$RC" 4 "refusals together: exit 4"
check "$OUT" "Closed: issue 7 is CLOSED, not OPEN
Open closing PR: issue 7 is closed by the open PR #61
Status: issue 7 is at Done, not one of the allowed statuses Todo, Ready" \
  "refusals together: one line per refusal, in order, and no gap line"
no_marker "refusals"
serve OPEN "${DEFAULT_ROWS[@]}"

# --- every key passes when its paths are listed -----------------------

run "## Code and instruction Markdown acceptance

### Mechanical

- [exists] src/new.sh
- [executable] src/new.sh
- [test-passes] tests/t.sh
- [max-lines] src/a.sh 1
- [lint-clean] src/a.sh tests/t.sh
- [version-bumped] demo
- [no-match] \\beval\\b in src/a.sh
- [no-match] nothing-matches-this in src/b.sh src/new.sh
- [no-match-multiline] keep\\n\\s*nothing in src/a.sh src/new.sh
- [match] ^keep\$ in src/a.sh
- [match] nothing-matches-this in src/a.sh src/new.sh
- [match-multiline] keep\\neval in src/a.sh
- [match-multiline] nothing-matches-this in tests/t.sh

### Semantic

- [run] touch pwned

$FILES_ALL"
check "$RC" 0 "all keys pass: exit 0"
check "$OUT" "" "all keys pass: no gap line"
no_marker "all keys pass"

# --- presence keys fail on an unlisted path, without running anything --

run "## Code and instruction Markdown acceptance

### Mechanical

- [exists] src/x.sh
- [executable] src/x.sh
- [test-passes] tests/t.sh
- [max-lines] src/b.sh 0
- [lint-clean] src/a.sh src/b.sh
- [version-bumped] demo

## Files affected (floor)

- \`src/a.sh\` (update)"
check "$RC" 3 "presence: exit 3"
check_lines "$OUT" 6 "presence: one gap line per failing bullet"
check_contains "$OUT" 'Acceptance criteria: Mechanical bullet "- [exists] src/x.sh" names a file the files-affected section does not list: src/x.sh' "presence: [exists] gap quotes the bullet and names the path"
check_contains "$OUT" '"- [executable] src/x.sh"' "presence: [executable] gap"
check_contains "$OUT" '"- [test-passes] tests/t.sh" names a file the files-affected section does not list: tests/t.sh' "presence: [test-passes] gap"
check_contains "$OUT" '"- [max-lines] src/b.sh 0" names a file the files-affected section does not list: src/b.sh' "presence: [max-lines] gap"
check_contains "$OUT" '"- [lint-clean] src/a.sh src/b.sh" names a file the files-affected section does not list: src/b.sh' "presence: [lint-clean] gap names only the unlisted path"
check_contains "$OUT" 'does not list: plugins/demo/.claude-plugin/plugin.json' "presence: [version-bumped] gap names the plugin.json"
no_marker "presence"

# --- [no-match] reports each site not covered by update or delete -----

printf 'eval\nx\neval\n' >"$REPO/src/c.sh"
printf 'eval\n' >"$REPO/src/d.sh"
run "## Code and instruction Markdown acceptance

### Mechanical

- [no-match] eval in src/a.sh src/b.sh
- [no-match] eval in src/c.sh
- [no-match] eval in src/d.sh

## Files affected (floor)

- \`src/a.sh\` (new)
- \`src/./d.sh\` (delete)"
check "$RC" 3 "no-match: exit 3"
check_contains "$OUT" 'No unanswered design decisions: Mechanical bullet "- [no-match] eval in src/a.sh src/b.sh" matches in a file the files-affected section does not list as update or delete: src/a.sh:2, src/b.sh:1' "no-match: a new-tagged and an unlisted file's sites are named by path and line"
check_contains "$OUT" 'src/c.sh:1, src/c.sh:3' "no-match: every site in a file is named"
check_lines "$OUT" 2 "no-match: a delete-tagged file's site is covered"
rm -f "$REPO/src/c.sh" "$REPO/src/d.sh"

# --- [no-match-multiline] names the line each match starts on --------

printf 'one\nfoo\nbar\nfoo\nbar\n' >"$REPO/src/m.sh"
printf 'foo\nbar\n' >"$REPO/src/d.sh"
run "## Code and instruction Markdown acceptance

### Mechanical

- [no-match-multiline] foo\\nbar in src/m.sh
- [no-match-multiline] (?s)one.*bar in src/m.sh
- [no-match-multiline] one.*bar in src/m.sh
- [no-match-multiline] foo\\nbar in src/d.sh
- [no-match-multiline] foo in src/missing.sh

## Files affected (floor)

- \`src/d.sh\` (delete)"
check "$RC" 3 "no-match-multiline: exit 3"
check_lines "$OUT" 3 "no-match-multiline: a delete-tagged file's site is covered, and '.' stops at a newline with no (?s)"
check_contains "$OUT" 'No unanswered design decisions: Mechanical bullet "- [no-match-multiline] foo\nbar in src/m.sh" matches in a file the files-affected section does not list as update or delete: src/m.sh:2, src/m.sh:4' \
  "no-match-multiline: each match is named by the line it starts on"
check_contains "$OUT" '"- [no-match-multiline] (?s)one.*bar in src/m.sh" matches in a file the files-affected section does not list as update or delete: src/m.sh:1' \
  "no-match-multiline: an inline (?s) lets '.' cross lines"
check_contains "$OUT" '"- [no-match-multiline] foo in src/missing.sh" names a file absent from the tree that the files-affected section does not list as new: src/missing.sh; nothing was run' \
  "no-match-multiline: an unlisted absent path is a gap"
rm -f "$REPO/src/m.sh" "$REPO/src/d.sh"

# --- the presence pattern keys fail on an unlisted path, unmatched ----

run "## Code and instruction Markdown acceptance

### Mechanical

- [match] keep in src/a.sh src/b.sh
- [match-multiline] keep\\neval in src/b.sh

## Files affected (floor)

- \`src/a.sh\` (update)"
check "$RC" 3 "presence pattern keys: exit 3"
check_lines "$OUT" 2 "presence pattern keys: one gap per bullet"
check_contains "$OUT" 'Acceptance criteria: Mechanical bullet "- [match] keep in src/a.sh src/b.sh" names a file the files-affected section does not list: src/b.sh' \
  "presence pattern keys: [match] names only the unlisted path"
check_contains "$OUT" '"- [match-multiline] keep\neval in src/b.sh" names a file the files-affected section does not list: src/b.sh' \
  "presence pattern keys: [match-multiline] gap"

# --- [no-match] on a path absent from the tree ----------------------

run "## Code and instruction Markdown acceptance

### Mechanical

- [no-match] eval in src/b.sh src/missing.sh
- [no-match] eval in src/gone.sh

## Files affected (floor)

- \`src/b.sh\` (update)
- \`src/gone.sh\` (update)"
check "$RC" 3 "absent path: exit 3"
check_lines "$OUT" 2 "absent path: one gap per bullet"
check_contains "$OUT" 'Acceptance criteria: Mechanical bullet "- [no-match] eval in src/b.sh src/missing.sh" names a file absent from the tree that the files-affected section does not list as new: src/missing.sh; nothing was run' "absent path: an unlisted absent path is a gap"
check_contains "$OUT" '"- [no-match] eval in src/gone.sh" names a file absent from the tree that the files-affected section does not list as new: src/gone.sh' "absent path: one listed as update is a gap"

# --- an unkeyed bullet and an unknown key are gaps, and never run -----

run "## Code and instruction Markdown acceptance

### Mechanical

- touch $SANDBOX/pwned1
- \`touch $SANDBOX/pwned2\`
- [run] touch $SANDBOX/pwned3
- [Exists] src/a.sh

$FILES_ALL"
check "$RC" 3 "unkeyed: exit 3"
check_lines "$OUT" 4 "unkeyed: one gap per bullet"
check_contains "$OUT" "\"- touch $SANDBOX/pwned1\" opens with no check key; nothing was run" "unkeyed: a bare command is a gap"
check_contains "$OUT" "opens with an unrecognised check key [run]; nothing was run" "unknown key: a gap"
check_contains "$OUT" '"- [Exists] src/a.sh" opens with no check key' "unknown key: keys are lowercase"
no_marker "unkeyed and unknown"

# --- malformed arguments ----------------------------------------------

run "## Code and instruction Markdown acceptance

### Mechanical

- [exists]
- [exists] src/a.sh src/b.sh
- [max-lines] src/a.sh many
- [no-match] eval
- [no-match] in src/a.sh
- [version-bumped] ../demo
- [match] eval
- [match-multiline] in src/a.sh

$FILES_ALL"
check "$RC" 3 "malformed: exit 3"
check_lines "$OUT" 8 "malformed: one gap per bullet"
check_contains "$OUT" "\"- [match] eval\" is malformed: [match] takes '<ERE> in <path>...'" "malformed: [match] without 'in'"
check_contains "$OUT" "\"- [match-multiline] in src/a.sh\" is malformed: [match-multiline] takes '<regex> in <path>...'" \
  "malformed: [match-multiline] with no regex"
check_contains "$OUT" '"- [max-lines] src/a.sh many" is malformed for [max-lines]' "malformed: a non-integer line count"
check_contains "$OUT" '"- [no-match] eval" is malformed' "malformed: [no-match] without 'in'"
check_contains "$OUT" '"- [version-bumped] ../demo" is malformed for [version-bumped]' "malformed: a plugin name that is a path"

# --- paths that leave the repo, start with '-', or are globs ----------

run "## Code and instruction Markdown acceptance

### Mechanical

- [exists] ../outside/secret
- [no-match] eval in src/../../outside/secret
- [no-match] eval in $SANDBOX/outside/secret
- [no-match] eval in -r
- [no-match] eval in src/a.sh --include=x
- [no-match] eval in link
- [no-match] eval in ldir/secret
- [exists] src/*.sh
- [no-match] eval in src
- [no-match] eval in fifo
- [exists] .
- [match] eval in ../outside/secret
- [match-multiline] eval in link
- [no-match-multiline] eval in ldir/secret

## Files affected (floor)

- \`../outside/secret\` (update)
- \`link\` (update)
- \`fifo\` (update)"
check "$RC" 3 "paths: exit 3"
check_lines "$OUT" 14 "paths: one gap per bullet"
check_contains "$OUT" '"- [match] eval in ../outside/secret" names a path outside the repo root: ../outside/secret; nothing was checked' \
  "paths: [match] refuses a path out of the root even when listed"
check_contains "$OUT" '"- [match-multiline] eval in link" names a path outside the repo root: link; nothing was checked' \
  "paths: [match-multiline] refuses a symlink out of the root even when listed"
check_contains "$OUT" '"- [no-match-multiline] eval in ldir/secret" names a path outside the repo root: ldir/secret; nothing was run' \
  "paths: [no-match-multiline] refuses a symlinked directory out of the root"
check_contains "$OUT" '"- [exists] ../outside/secret" names a path outside the repo root: ../outside/secret; nothing was checked' "paths: '..' out of the root is refused even when listed"
check_contains "$OUT" '"- [no-match] eval in src/../../outside/secret" names a path outside the repo root' "paths: '..' after a component is refused"
check_contains "$OUT" "names a path outside the repo root: $SANDBOX/outside/secret; nothing was run" "paths: an absolute path is refused"
check_contains "$OUT" "\"- [no-match] eval in -r\" names a path starting with '-': -r; nothing was run" "paths: a leading '-' is refused"
check_contains "$OUT" "names a path starting with '-': --include=x" "paths: an option among the paths is refused"
check_contains "$OUT" '"- [no-match] eval in link" names a path outside the repo root: link; nothing was run' "paths: a symlink to a file out of the root is refused even when listed"
check_contains "$OUT" '"- [no-match] eval in ldir/secret" names a path outside the repo root' "paths: a symlinked directory out of the root is refused"
check_contains "$OUT" '"- [exists] src/*.sh" names a glob' "paths: a glob is refused"
check_contains "$OUT" '"- [no-match] eval in src" names a directory' "paths: a directory is refused"
check_contains "$OUT" '"- [no-match] eval in fifo" names neither a regular file nor a directory: fifo; nothing was run' "paths: a FIFO is refused even when listed"
check_contains "$OUT" '"- [exists] ." names the repo root, not a path in it: .; nothing was checked' "paths: the repo root is refused"
case "$OUT" in
  *outside/secret:1*) check "leaked" "" "paths: no file outside the repo was read" ;;
  *) check "" "" "paths: no file outside the repo was read" ;;
esac

# --- a symlink resolving inside the root is checked like any path ---

run "## Code and instruction Markdown acceptance

### Mechanical

- [no-match] eval in inlink
- [no-match] eval in indir/b.sh
- [exists] inlink

## Files affected (floor)

- \`inlink\` (new)"
check "$RC" 3 "in-root symlinks: exit 3"
check_lines "$OUT" 2 "in-root symlinks: one gap per failing bullet"
check_contains "$OUT" '"- [no-match] eval in inlink" matches in a file the files-affected section does not list as update or delete: inlink:1' "in-root symlinks: a symlinked file is grepped"
check_contains "$OUT" '"- [no-match] eval in indir/b.sh" matches in a file the files-affected section does not list as update or delete: indir/b.sh:1' "in-root symlinks: a file under a symlinked directory is grepped"

# --- a hostile ERE is a pattern, never shell text ---------------------

run "## Code and instruction Markdown acceptance

### Mechanical

- [no-match] \$(touch $SANDBOX/pwned4)|\`touch $SANDBOX/pwned5\`|a;b in src/semi.txt
- [no-match] -f/dev/null|x;touch $SANDBOX/pwned6 in src/semi.txt

$FILES_ALL"
check "$RC" 3 "hostile ERE: exit 3"
check_contains "$OUT" 'matches in a file the files-affected section does not list as update or delete: src/semi.txt:1' "hostile ERE: matched by grep -E as a pattern"
check_lines "$OUT" 1 "hostile ERE: an ERE starting with '-' is no option"
no_marker "hostile ERE"

run "## Code and instruction Markdown acceptance

### Mechanical

- [no-match] ( in src/a.sh

$FILES_ALL"
check "$RC" 3 "invalid ERE: exit 3"
check_contains "$OUT" '"- [no-match] ( in src/a.sh" has an ERE grep rejects' "invalid ERE: a gap"

run "## Code and instruction Markdown acceptance

### Mechanical

- [no-match] ( in src/new.sh
- [match] ( in src/a.sh
- [match-multiline] ( in src/a.sh
- [no-match-multiline] ( in src/a.sh
- [no-match-multiline] (?{ system('touch $SANDBOX/pwned15') }) in src/a.sh
- [match-multiline] (?{ system('touch $SANDBOX/pwned16') }) in src/a.sh

$FILES_ALL"
check "$RC" 3 "rejected patterns: exit 3"
check_lines "$OUT" 6 "rejected patterns: one gap per bullet"
check_contains "$OUT" '"- [no-match] ( in src/new.sh" has an ERE grep rejects: ' \
  "rejected patterns: [no-match] is checked when its only file is absent"
check_contains "$OUT" '"- [match] ( in src/a.sh" has an ERE grep rejects: ' "rejected patterns: [match]"
check_contains "$OUT" '"- [match-multiline] ( in src/a.sh" has a regex perl rejects: Unmatched ( in regex' \
  "rejected patterns: [match-multiline] quotes perl's first error line"
check_contains "$OUT" '"- [no-match-multiline] ( in src/a.sh" has a regex perl rejects: Unmatched ( in regex' \
  "rejected patterns: [no-match-multiline] quotes perl's first error line"
check_contains "$OUT" "\"- [no-match-multiline] (?{ system('touch $SANDBOX/pwned15') }) in src/a.sh\" has a regex perl rejects: Eval-group not allowed at runtime" \
  "rejected patterns: a Perl code group is refused, not run"
no_marker "rejected patterns"

# --- a file the pattern tool cannot read is a failure, not a gap ------

printf 'eval w\n' >"$REPO/src/locked.sh"
chmod 000 "$REPO/src/locked.sh"
if [ -r "$REPO/src/locked.sh" ]; then
  echo "SKIP  unreadable file: a failed match is exit 1 (the file stays readable to this user)"
else
  for key in no-match no-match-multiline; do
    run "## Code and instruction Markdown acceptance

### Mechanical

- [$key] eval in src/locked.sh

## Files affected (floor)

- \`src/locked.sh\` (update)"
    check "$RC:$OUT" "1:" "unreadable file: [$key] exits 1 and prints no gap"
    check_contains "$(cat "$SANDBOX/err")" "could not match \"- [$key] eval in src/locked.sh\" against src/locked.sh: " \
      "unreadable file: [$key] names the failed match"
  done
fi
chmod 600 "$REPO/src/locked.sh"
rm -f "$REPO/src/locked.sh"

# --- the grammar: fences, wrapped bullets, sections -------------------

run "## Code and instruction Markdown acceptance

### Semantic

\`\`\`markdown
## Code and instruction Markdown acceptance

### Mechanical

- [run] touch $SANDBOX/pwned7
\`\`\`

- touch $SANDBOX/pwned8

### Mechanical

- [no-match] eval in src/a.sh
  src/b.sh

## Notes

- [run] touch $SANDBOX/pwned9

$FILES_ALL"
check "$RC" 3 "grammar: exit 3"
check "$OUT" 'No unanswered design decisions: Mechanical bullet "- [no-match] eval in src/a.sh\n  src/b.sh" matches in a file the files-affected section does not list as update or delete: src/b.sh:1' "grammar: a wrapped bullet is graded and quoted as written, its line break escaped, and only Mechanical bullets outside a fence are graded"
no_marker "grammar"

run "## Code and instruction Markdown acceptance

### Semantic

\`\`\`markdown
~~~
### Mechanical
- [run] touch $SANDBOX/pwned10
\`\`\`

\`\`\`\`markdown
\`\`\`
### Mechanical
- [run] touch $SANDBOX/pwned11
\`\`\`\`

- anything

### Mechanical

- [no-match] eval in src/b.sh

$FILES_ALL"
check "$RC" 3 "nested fences: exit 3"
check "$OUT" 'No unanswered design decisions: Mechanical bullet "- [no-match] eval in src/b.sh" matches in a file the files-affected section does not list as update or delete: src/b.sh:1' "nested fences: a different or shorter marker does not close a fence"
no_marker "nested fences"

# --- every block under Mechanical is a list item with text ------------

run "## Code and instruction Markdown acceptance

### Mechanical

  [exists] src/indented-first.sh
- [exists] src/a.sh
  continued
* [exists] src/star.sh

-[exists] src/nospace.sh
1. [exists] src/numbered.sh
-
-$SP
Prose about touch $SANDBOX/pwned13.

  [exists] src/indented-after-blank.sh
#### Deeper
\`\`\`
- [run] touch $SANDBOX/pwned14
\`\`\`

$FILES_ALL"
check "$RC" 3 "malformed blocks: exit 3"
check_lines "$OUT" 11 "malformed blocks: one gap line per block that is no bullet and per failing bullet, the two-line bullet quoted on one"
check_contains "$OUT" 'Acceptance criteria: the paragraph on line 9 of the body, under "### Mechanical", is not a bullet; nothing was run' "malformed blocks: an indented line before any item is a paragraph"
check_contains "$OUT" '"- [exists] src/a.sh\n  continued" is malformed for [exists]' "malformed blocks: an indented line after an item is in its source text, as written"
check_contains "$OUT" 'Mechanical bullet "* [exists] src/star.sh" names a file the files-affected section does not list: src/star.sh' "malformed blocks: a '*' item is a bullet, quoted with its marker"
check_contains "$OUT" 'the paragraph on line 14 of the body, under "### Mechanical", is not a bullet' "malformed blocks: '-' with no space is a paragraph"
check_contains "$OUT" 'Mechanical bullet "1. [exists] src/numbered.sh" names a file the files-affected section does not list: src/numbered.sh' "malformed blocks: a numbered item is a bullet"
check_contains "$OUT" 'the list item with no text on line 16 of the body, under "### Mechanical", is not a bullet' "malformed blocks: a bare '-' is no bullet"
check_contains "$OUT" 'the list item with no text on line 17 of the body, under "### Mechanical", is not a bullet' "malformed blocks: a '- ' with no text is no bullet"
check_contains "$OUT" 'the paragraph on line 18 of the body, under "### Mechanical", is not a bullet' "malformed blocks: a prose line"
check_contains "$OUT" 'the paragraph on line 20 of the body, under "### Mechanical", is not a bullet' "malformed blocks: an indented line after a blank line continues nothing"
check_contains "$OUT" 'the heading on line 21 of the body, under "### Mechanical", is not a bullet' "malformed blocks: a deeper heading"
check_contains "$OUT" 'the code block on line 22 of the body, under "### Mechanical", is not a bullet' "malformed blocks: a fenced block is one gap, its content unread"
no_marker "malformed blocks"

# --- an indented code block whose first line looks like a fence --------

# Inside a list item, an indented code block opening with a run of
# backticks is no fence: the parser ends it, and the item, where it
# ends them, so the lines after it are graded.
run "## Code and instruction Markdown acceptance

### Mechanical

- [exists] src/a.sh

        \`\`\`
        code

  [exists] src/inside-item.sh

\`\`\`\`
not a closing line
\`\`\`\`

- [exists] src/after-fence.sh

$FILES_ALL"
check "$RC" 3 "indented fence-like code: exit 3"
check_contains "$OUT" 'Mechanical bullet "- [exists] src/a.sh\n\n        ```\n        code\n\n  [exists] src/inside-item.sh" is malformed for [exists]' "indented fence-like code: the item's source text runs, as written, to the end the parser reports"
check_contains "$OUT" 'the code block on line 16 of the body, under "### Mechanical", is not a bullet' "indented fence-like code: the fenced block after the item is one gap"
check_contains "$OUT" 'Mechanical bullet "- [exists] src/after-fence.sh" names a file the files-affected section does not list: src/after-fence.sh' "indented fence-like code: the bullet after a closed fence is graded, the blank line after the fence ending nothing early"
check_lines "$OUT" 3 "indented fence-like code: one gap line per block, the six-line bullet quoted on one"
no_marker "indented fence-like code"

# --- a nested list item continues the bullet above it -----------------

run "## Code and instruction Markdown acceptance

### Mechanical

- [exists] src/a.sh
  - nested
- [exists] src/a.sh

$FILES_ALL"
check "$RC" 3 "nested item: exit 3"
check "$OUT" 'Acceptance criteria: Mechanical bullet "- [exists] src/a.sh\n  - nested" is malformed for [exists]; nothing was checked' "nested item: one gap line, for the bullet an indented nested item continues, quoted as written"

# --- a table: the paragraph the parser splits off it has no position ---

# cmark-gfm returns the lines above a table's header row as a paragraph
# with no source position, so the bullet's key and the paragraph's line
# are read from where the table that follows it starts.
run "## Code and instruction Markdown acceptance

### Mechanical

- [exists] src/a.sh
  | a | b |
  | - | - |

Prose over a table.
| a | b |
| - | - |

$FILES_ALL"
check "$RC" 3 "table after a bullet: exit 3"
check_contains "$OUT" 'Mechanical bullet "- [exists] src/a.sh\n  | a | b |\n  | - | - |" is malformed for [exists]; nothing was checked' \
  "table after a bullet: the key is read past the marker, not reported missing"
check_contains "$OUT" 'the paragraph on line 13 of the body, under "### Mechanical", is not a bullet' \
  "table after a bullet: the paragraph over a table is reported on its own line"
check_lines "$OUT" 3 "table after a bullet: one gap line each for the bullet, the paragraph and the table"

# --- a pattern holding a line break ---------------------------------

run "## Code and instruction Markdown acceptance

### Mechanical

- [no-match] eval
  y in src/a.sh
- [match-multiline] a
  b in src/a.sh

$FILES_ALL"
check "$OUT" 'Acceptance criteria: Mechanical bullet "- [no-match] eval\n  y in src/a.sh" has a pattern that holds a line break; nothing was run
Acceptance criteria: Mechanical bullet "- [match-multiline] a\n  b in src/a.sh" has a pattern that holds a line break; nothing was run' \
  "a pattern wrapped onto a second line: a gap under an ERE key and a regex key, nothing run"

# --- the file names wrapped onto the next line -------------------------

# Any run of blanks and line breaks separates the key, the pattern, `in`
# and each path, so a bullet whose `in` or paths wrap is graded as the
# same bullet written on one line.
run "## Code and instruction Markdown acceptance

### Mechanical

- [no-match] eval
  in src/b.sh
- [no-match] eval${SP}${SP}
  in
  src/a.sh src/b.sh
- [match-multiline] a
	in src/a.sh
- [match]
  eval in src/a.sh

$FILES_ALL"
check "$RC" 3 "wrapped file names: exit 3"
check "$OUT" 'No unanswered design decisions: Mechanical bullet "- [no-match] eval\n  in src/b.sh" matches in a file the files-affected section does not list as update or delete: src/b.sh:1
No unanswered design decisions: Mechanical bullet "- [no-match] eval  \n  in\n  src/a.sh src/b.sh" matches in a file the files-affected section does not list as update or delete: src/b.sh:1' \
  "wrapped file names: a pattern on the first line is no pattern holding a line break, whether \`in\` wraps with the paths or the paths wrap alone"
no_marker "wrapped file names"

# --- an item with no text is no bullet ------------------------------

for item in "- <!-- only a comment -->" "- \`\`\`
  \`\`\`" "- -" "- ***"; do
  run "## Documentation acceptance

### Semantic

$item

$FILES_ALL"
  check "$RC:$OUT" '3:Acceptance criteria: "## Documentation acceptance" carries no bullet under "### Mechanical" or "### Semantic"' \
    "Semantic: the item '${item%%"$NL"*}' has no text, so no bullet"
  run "## Documentation acceptance

### Mechanical

$item

$FILES_ALL"
  check_contains "$OUT" 'the list item with no text on line 9 of the body, under "### Mechanical", is not a bullet' \
    "Mechanical: the item '${item%%"$NL"*}' has no text, so no bullet"
done

run "## Documentation acceptance

### Semantic

- <div>the guide names the flag</div>

$FILES_ALL"
check "$RC:$OUT" "0:" "Semantic: an item holding an HTML block with text outside comments is a bullet"

# --- a bullet's text past its marker, wherever its first block opens ---

# Five or more blanks, or two tabs, after the marker make the item's
# first block an indented code block that opens before the key; the key
# is still read past the blanks. A bullet whose text opens on the line
# after its marker, and one holding a backslash, are read and quoted as
# written.
TAB=$(printf '\t')
run "## Code and instruction Markdown acceptance

### Mechanical

-      [exists] src/six.sh
-${TAB}${TAB}[exists] src/tabs.sh
-
  [exists] src/next-line.sh
- [match] a\\\\b in src/back.sh
- [no-match] eval in
  src/b.sh

$FILES_ALL"
check "$OUT" "Acceptance criteria: Mechanical bullet \"-      [exists] src/six.sh\" names a file the files-affected section does not list: src/six.sh
Acceptance criteria: Mechanical bullet \"-${TAB}${TAB}[exists] src/tabs.sh\" names a file the files-affected section does not list: src/tabs.sh
Acceptance criteria: Mechanical bullet \"-\\n  [exists] src/next-line.sh\" names a file the files-affected section does not list: src/next-line.sh
Acceptance criteria: Mechanical bullet \"- [match] a\\\\b in src/back.sh\" names a file the files-affected section does not list: src/back.sh
No unanswered design decisions: Mechanical bullet \"- [no-match] eval in\\n  src/b.sh\" matches in a file the files-affected section does not list as update or delete: src/b.sh:1" \
  "bullet text: the key is read past any blanks after the marker, and each bullet is graded and quoted as written"
no_marker "bullet text"

# --- Semantic bullets are the list items the parser returns ------------

for item in "* the guide names the flag" "1. the guide names the flag" " - the guide names the flag" \
  "- [ ] the guide names the flag"; do
  run "## Documentation acceptance

### Semantic

$item

$FILES_ALL"
  check "$RC:$OUT" "0:" "Semantic: the item '$item' is a bullet, whatever its marker"
done

for text in "> - the guide names the flag" "\`\`\`
- the guide names the flag
\`\`\`" "Criteria:
2. the guide names the flag"; do
  run "## Documentation acceptance

### Semantic

$text

$FILES_ALL"
  check "$RC:$OUT" '3:Acceptance criteria: "## Documentation acceptance" carries no bullet under "### Mechanical" or "### Semantic"' \
    "Semantic: '${text%%"$NL"*}' holds no item of a list directly under the heading, so no bullet"
done

# --- a section with only Semantic bullets has no Mechanical line ------

run "## Code and instruction Markdown acceptance

### Semantic

- anything

$FILES_ALL"
check "$RC" 0 "no Mechanical section: exit 0"
check "$OUT" "" "no Mechanical section: no gap line"

# --- both acceptance sections are graded, and `## Acceptance` is not ---

run "## Code and instruction Markdown acceptance

### Mechanical

- [exists] src/code.sh

## Documentation acceptance

### Mechanical

- [exists] docs/guide.md

## Acceptance

### Mechanical

- [run] touch $SANDBOX/pwned12
- [exists] src/retired.sh

$FILES_ALL"
check "$RC" 3 "sections: exit 3"
check_lines "$OUT" 3 "sections: one gap per failing bullet of the two sections, and one for ## Acceptance, whose bullets are not graded"
check_contains "$OUT" 'mechanical: Acceptance criteria: the body carries the forbidden section "## Acceptance"; split its bullets into "## Code and instruction Markdown acceptance" and "## Documentation acceptance"' \
  "sections: ## Acceptance is a mechanical gap"
check_contains "$OUT" '"- [exists] src/code.sh" names a file the files-affected section does not list: src/code.sh' "sections: a failing bullet under the code section is graded"
check_contains "$OUT" '"- [exists] docs/guide.md" names a file the files-affected section does not list: docs/guide.md' "sections: a failing bullet under the documentation section is graded"
no_marker "sections"

run "## Documentation acceptance

### Mechanical

- [no-match] eval in src/b.sh

$FILES_ALL"
check "$RC" 3 "documentation section alone: exit 3"
check "$OUT" 'No unanswered design decisions: Mechanical bullet "- [no-match] eval in src/b.sh" matches in a file the files-affected section does not list as update or delete: src/b.sh:1' "documentation section alone: its [no-match] bullet is executed like the code section's"

# --- section presence -------------------------------------------------

run "## Documentation acceptance

### Semantic

- the guide names the new flag

$FILES_ALL"
check "$RC" 0 "documentation-only body: exit 0"
check "$OUT" "" "documentation-only body: no gap line"

run "## Acceptance

### Mechanical

- [exists] src/a.sh

$FILES_ALL"
check "$RC" 3 "neither section beside ## Acceptance: exit 3"
check_lines "$OUT" 2 "neither section beside ## Acceptance: the forbidden section and the missing headings"
check_contains "$OUT" 'mechanical: Acceptance criteria: the body carries neither "## Code and instruction Markdown acceptance" nor "## Documentation acceptance"' \
  "neither section beside ## Acceptance: the missing headings are a mechanical gap"

run "## Acceptance

### Mechanical

\`\`\`
- [exists] src/a.sh
\`\`\`

$FILES_ALL"
check "$RC" 3 "neither section beside an empty ## Acceptance: exit 3"
check "$OUT" 'mechanical: Acceptance criteria: the body carries the forbidden section "## Acceptance"; split its bullets into "## Code and instruction Markdown acceptance" and "## Documentation acceptance"
Acceptance criteria: the body carries neither "## Code and instruction Markdown acceptance" nor "## Documentation acceptance"' \
  "neither section beside an empty ## Acceptance: the forbidden section is mechanical, the missing headings are not, with no bullet to move"

for item in "* the guide names the flag" "1. the guide names the flag" "2) the guide names the flag" \
  "  - the guide names the flag" "3. the guide names the flag" "- [ ] the guide names the flag" \
  "- <b>the guide</b> names the flag" "- <div>the guide names the flag</div>" \
  "Criteria:

- the guide
    - names the flag"; do
  run "## Acceptance

$item

$FILES_ALL"
  check "$RC" 3 "neither section beside ## Acceptance holding '$item': exit 3"
  check_contains "$OUT" 'mechanical: Acceptance criteria: the body carries neither "## Code and instruction Markdown acceptance" nor "## Documentation acceptance"' \
    "neither section beside ## Acceptance holding '$item': the item counts, so the missing headings are mechanical"
done

# Lines cmark-gfm holds as code or paragraph text are no list items: a
# line indented four under no item is code, and an ordered item not
# numbered 1 cannot interrupt a paragraph, so it continues it.
for text in "    - the guide names the flag" "Criteria:
2. the guide names the flag" "Criteria:
    - the guide names the flag"; do
  run "## Acceptance

$text

$FILES_ALL"
  check "$RC:$OUT" "3:mechanical: Acceptance criteria: the body carries the forbidden section \"## Acceptance\"; split its bullets into \"## Code and instruction Markdown acceptance\" and \"## Documentation acceptance\"
$NEITHER" \
    "neither section beside ## Acceptance holding '$text': no list item, so the missing headings are not mechanical"
done

run "## Design

- prose only

$FILES_ALL"
check "$RC" 3 "neither section: exit 3"
check "$OUT" 'Acceptance criteria: the body carries neither "## Code and instruction Markdown acceptance" nor "## Documentation acceptance"' \
  "neither section: one gap naming both headings, not mechanical with no criteria to move"

# --- the purpose section ----------------------------------------------

ACCEPTANCE_AND_FILES="## Documentation acceptance

### Semantic

- anything

$FILES_ALL"

run "## Purpose

$ACCEPTANCE_AND_FILES"
check "$RC:$OUT" '3:Purpose: the "## Purpose" section carries no text' \
  "an empty purpose section: one unlabelled Purpose gap"

run "## Purpose

<!-- describe the purpose here -->

<!--
  a placeholder
  spanning lines
-->

$ACCEPTANCE_AND_FILES"
check "$RC:$OUT" '3:Purpose: the "## Purpose" section carries no text' \
  "a purpose section holding only HTML comments carries no text"

run "## Purpose

<!-- a note --> I want the demo to keep working.

$ACCEPTANCE_AND_FILES"
check "$RC:$OUT" "0:" "a purpose section with text beside an HTML comment carries text"

run "## Purpose

### Notes

\`\`\`
I want it.
\`\`\`

$ACCEPTANCE_AND_FILES"
check "$RC:$OUT" "0:" "a purpose section whose only text is in a fenced block carries text"

# purpose <label> <want> <section>: runs a body whose purpose section is
# the given lines, and checks the status and output: `text` for exit 0
# with no gap, `empty` for the unlabelled "carries no text" gap.
purpose() {
  run "## Purpose

$3

$ACCEPTANCE_AND_FILES"
  case "$2" in
    text) check "$RC:$OUT" "0:" "$1" ;;
    empty) check "$RC:$OUT" '3:Purpose: the "## Purpose" section carries no text' "$1" ;;
  esac
}

purpose "an empty fenced block is a block, so it carries text" text '```
```'
purpose "a fenced block around blank lines is a block, so it carries text" text "~~~

$SP$SP
~~~"
purpose "a fenced block with only an info string is a block, so it carries text" text '```text
```'
purpose "a paragraph of inline HTML is a block, so it carries text" text '<span></span>'
purpose "a paragraph holding only an image with no alt text is a block, so it carries text" text '![](x.png)'
purpose "an HTML block holding a tag beside a comment carries text" text '<div><!-- a --></div>'
purpose "a fence line inside a comment is comment, and text after the comment counts" text '<!--
```
-->

I want the demo to work.'
purpose "a fence line after a comment that held one opens a fence, whose content counts" text '<!--
```
-->
```

I want the demo to work.
```'
purpose "a fence line inside a comment holding only comment holds no text" empty '<!--
```
I want it.
```
-->'
purpose "a --> on a fence-shaped line inside a comment closes it" text '<!-- note
``` -->
I want the demo to work.'
purpose "a --> on a ### line inside a comment closes it" text '<!-- note
### h -->
Real text here'
purpose "text after --> on a ### line inside a comment counts" text '<!-- note
### h --> I want it.'
purpose "a <!-- on a ### heading opens no comment past the heading, so the next line is text" text '### Notes <!-- a
placeholder -->'
purpose "a ### heading's own text is not text" empty '### Notes'
purpose "a comment opened on a ### heading closes on a later line, and text after it counts" text '### Notes <!-- a
placeholder --> I want it.'
purpose "a <!-- inside a fence is content, and the fence closes" text '```
<!--
```
I want it.'
purpose "a --> inside a fence is content text" text '```
-->
```'
purpose "a comment marker inside a fence is content text" text '```
<!-- -->
```'
purpose "a fence opened after a comment closes on its line holds its content" text '<!-- a -->
```
I want it.
```'
purpose "text before <!-- on a line counts" text 'I want it. <!-- a note'
purpose "text after --> on a line counts" text '<!-- a
note --> I want it.'
purpose "text between two comments on one line counts" text '<!-- a --> I want it. <!-- b -->'
purpose "only comments on one line hold no text" empty '<!-- a --><!-- b -->'
purpose "a heading of each level is not text" empty '# Title
#### Notes
##### More
###### Most
##'
purpose "a thematic break of each character is not text" empty '---
***
_ _ _
 - - - -'
purpose "a section holding only headings and thematic breaks carries no text" empty '### Notes

---

#### Details
***'
purpose "a line of two dashes is text, not a thematic break" text '--'
purpose "a # with no space after it opens no heading, and is text" text '#hashtag'
purpose "a setext heading underlined with = is not text" empty 'Title
==='
purpose "a setext heading underlined with - is not text" empty 'Title
---'
purpose "a setext heading over two lines is not text" empty 'A long
title
  -'
purpose "text above a blank line before a setext heading counts" text 'I want it.

Title
---'
purpose "a line of = with no line above it is text" text '==='
purpose "a list item over a line of - is text beside a thematic break" text '- I want it.
---'
purpose "a block quote over a line of = is text" text '> I want it.
==='
purpose "a list holding only a setext heading underlined with - is a block, so it carries text" text '- Title
  ---'
purpose "a list holding only a setext heading underlined with = is a block, so it carries text" text '- Title
  ==='
purpose "a block quote holding only a setext heading underlined with - is a block, so it carries text" text '> Title
> ---'
purpose "a block quote holding only a setext heading underlined with = is a block, so it carries text" text '> Title
> ==='
purpose "a list and a block quote holding only ATX headings are blocks, so they carry text" text '- ### Notes
> #### More'
purpose "a block quote holding only a thematic break is a block, so it carries text" text '> ***'
purpose "a fenced block inside a list item holds text" text '- ```
  I want it.
  ```'
purpose "an indented line under a paragraph continues it, and is text" text 'I want it.
    still the same paragraph'
purpose "a line opening with inline code opens no fence, and is text" text "\`\`\`code\`\`\` is what I want."
purpose "a backtick fence whose info string holds a backtick opens none" text "\`\`\` a \`b\` c"
purpose "a fence line with an info string inside a fence is content, not its close" text '```
I want it.
```text
```'
purpose "a link reference definition is not text" empty '[a]: https://example.com
  "a title"'
purpose "a line of - under a link reference definition is text, as cmark-gfm renders it" text '[a]: https://example.com
---'
purpose "a line of = under a link reference definition is text, as cmark-gfm renders it" text '[a]: https://example.com
==='
purpose "<!--> is a whole comment, and text after it counts" text '<!--> I want it.'
purpose "<!---> is a whole comment, and text after it counts" text '<!---> I want it.'
purpose "a paragraph after a line holding <!--> is text" text '<!-->
I want it.'

run "## Purpose

I want the demo to keep working.

\`\`\`
never closed

$ACCEPTANCE_AND_FILES"
check "$RC:$OUT" "3:$NEITHER" \
  "a fence open at the end of the body swallows the sections after it, which are absent, and is no gap of its own"

run "## Purpose

\`\`\`
I want it.

$ACCEPTANCE_AND_FILES"
check "$RC:$OUT" "3:$NEITHER" "a fence open at the end of the body is a block, so the purpose it opens in carries text"

run "## Purpose

I want it.

## Design

\`\`\`
never closed

$ACCEPTANCE_AND_FILES"
check "$RC:$OUT" "3:$NEITHER" "a fence open at the end of a later section is no gap of its own"

printf '%s\n' "\`\`\`
never closed

$PURPOSE

$ACCEPTANCE_AND_FILES" >"$SANDBOX/body.md"
OUT=$(cd "$REPO" && PATH="$SANDBOX/bin:$PATH" "$CHECK" 7 "${ALLOW[@]}" 2>"$SANDBOX/err")
check "$?:$OUT" '3:Purpose: the body carries no "## Purpose" section
'"$NEITHER" "a fence opened before any section and left open swallows the purpose section"

run "## Purpose

I want it.

\`\`\`
never closed
sdlc-readiness-check: the end of the body
\`\`\`

$ACCEPTANCE_AND_FILES"
check "$RC:$OUT" "0:" "a closed fence whose last line reads like an end-of-body marker is content: no gap"

run "## Purpose

I want it.

> \`\`\`
> never closed

- \`\`\`
  never closed

$ACCEPTANCE_AND_FILES"
check "$RC:$OUT" "0:" "a fence left open in a block quote or a list item closes with its container: no gap"

run "## Purpose

<!-- never closed

$ACCEPTANCE_AND_FILES"
check "$RC:$OUT" "3:Purpose: the \"## Purpose\" section carries no text
$NEITHER" "an HTML comment left open swallows the sections after it"

run "## Purpose

I want it.

\`\`\`markdown
## Example
\`\`\`

$ACCEPTANCE_AND_FILES"
check "$RC:$OUT" "0:" "a closed purpose fence holding a ## line is block content: no gap"

run "## Purpose

I want it.

\`\`\`
## Example
~~~
\`\`\`

$ACCEPTANCE_AND_FILES"
check "$RC:$OUT" "0:" "a fence line of the other character inside a closed purpose fence holding a ## line is content"

run "## Purpose

I want it.

\`\`\`
## Code and instruction Markdown acceptance

### Mechanical

- [bogus] x

## Design

\`\`\`

$ACCEPTANCE_AND_FILES"
check "$RC:$OUT" "0:" \
  "a purpose fence left open closes at a later section's fence line, and the sections between are swallowed"

run "## Purpose

I want it.

\`\`\`
never closed

## Design

\`\`\`
code
\`\`\`

$ACCEPTANCE_AND_FILES"
check "$RC:$OUT" "3:$NEITHER" \
  "a later section's bare fence line closes the purpose fence, and its closing line opens a fence left open"

run "## Purpose

I want it.

\`\`\`
never closed

## Notes

\`\`\`
- \`src/a.sh\` (update)
\`\`\`

$ACCEPTANCE_AND_FILES"
check "$RC:$OUT" "3:$NEITHER" \
  "a path list behind the fence line that closes the purpose fence is in the purpose section, with no Files affected gap"

run "## Purpose

I want it.

\`\`\`\`
\`\`\`text
\`\`\`

$ACCEPTANCE_AND_FILES"
check "$RC:$OUT" "3:$NEITHER" \
  "a fence line with an info string never closes a fence, and a shorter run never closes a longer one"

run "## Purpose

I want it.

\`\`\`
## Example
\`\`\`text
x
\`\`\`

$ACCEPTANCE_AND_FILES"
check "$RC:$OUT" "0:" "a fence closes at the first line that can close it, after content lines that look like fences"

run "## Purpose

I want it.

- \`\`\`
  open in a list item

$ACCEPTANCE_AND_FILES"
check "$RC:$OUT" "0:" "a fence inside a list item closes with the item"

run "## Purpose

I want it.

<details>
## Code and instruction Markdown acceptance
- [bogus] x

$ACCEPTANCE_AND_FILES"
check "$RC:$OUT" "0:" "a ## line inside an HTML block is block content"

run "## Purpose

I want it.

Documentation acceptance
------------------------

### Semantic

- anything

$FILES_ALL"
check "$RC:$OUT" "3:$NEITHER" "a setext level-2 heading starts a section, and only its exact ATX text names an acceptance section"

for nested in "> ## Documentation acceptance
>
> ### Semantic
>
> - anything" "- ## Documentation acceptance

  ### Semantic

  - anything"; do
  run "## Purpose

I want it.

$nested

$FILES_ALL"
  check "$RC:$OUT" "3:$NEITHER" "a level-2 heading inside a block quote or a list item starts no section: '${nested%%"$NL"*}'"
done

run "$PASSING

$FILES_ALL

> ## Notes
>
> - \`src/a.sh\` (update)

- ## Affected files

  - \`src/b.sh\` (update)"
check "$RC:$OUT" "0:" "a level-2 heading inside a block quote or a list item starts no section, so its path list is not reported"

run "## Code and instruction Markdown acceptance

### Semantic

- anything

> ### Mechanical
>
> - [exists] src/x.sh

$FILES_ALL"
check "$RC:$OUT" "0:" "a level-3 heading inside a block quote switches no sub-section"

# A body written with carriage returns: lone ones, and CRLF pairs.
CR=$(printf '\r')
run "## Purpose${CR}${CR}I want it.${CR}${CR}## Code and instruction Markdown acceptance${CR}${CR}### Mechanical${CR}${CR}- [exists] src/x.sh${CR}${CR}$FILES_ALL"
check "$RC:$OUT" '3:Acceptance criteria: Mechanical bullet "- [exists] src/x.sh" names a file the files-affected section does not list: src/x.sh' \
  "lone carriage returns end lines as cmark-gfm reads them, so each heading is read on its own line"
run "## Purpose${CR}
${CR}
I want it.${CR}
${CR}
$ACCEPTANCE_AND_FILES"
check "$RC:$OUT" "0:" "CRLF line endings are read as line endings"

run "## Design

\`\`\`foo\`\`\` is a word, not a fence.

$ACCEPTANCE_AND_FILES"
check "$RC:$OUT" "0:" "outside the purpose, a line opening with inline code opens no fence"

run "## Design

\`\`\`sh
echo hi
\`\`\`sh
\`\`\`

$ACCEPTANCE_AND_FILES"
check "$RC:$OUT" "0:" "outside the purpose, a fence line with an info string closes no fence"

# run serves PURPOSE before a body with no `## Purpose` heading, so this
# case writes the body and runs the check itself.
printf '%s\n' "$ACCEPTANCE_AND_FILES" >"$SANDBOX/body.md"
OUT=$(cd "$REPO" && PATH="$SANDBOX/bin:$PATH" "$CHECK" 7 "${ALLOW[@]}" 2>"$SANDBOX/err")
check "$?:$OUT" '3:Purpose: the body carries no "## Purpose" section' \
  "no purpose section: one unlabelled Purpose gap"

run "## Purpose

I want the guide to name the flag.

## Outside facts

- \`src/a.sh\` exits 0 — confirmed by the owner

$ACCEPTANCE_AND_FILES"
check "$RC:$OUT" "0:" "a purpose section with text, beside outside facts that list a path: no gap"

# --- a list of paths under a heading the grammar does not name --------

# under <heading> <section>: runs a passing body, its files-affected
# section included, with the section under the heading after it.
under() {
  run "$PASSING

$FILES_ALL

$1

$2"
}
# paths_gap <heading>: the gap line for a list of paths under the heading.
paths_gap() {
  printf 'Files affected: every list item under "%s" lists a path, and only "## Files affected (floor)" holds the files-affected list' "$1"
}

for heading in "## Files likely affected" "## Affected files" "## File affected" "## Files affected" \
  "## Files Affected (Floor)" "## Files affected (floor, not a fence)" "## Notes"; do
  under "$heading" "- \`src/a.sh\` (update)"
  check "$RC:$OUT" "3:$(paths_gap "$heading")" \
    "paths under $heading: one unlabelled gap naming the heading, whatever its text"
done

for negated in "## Files not affected" "## No files affected" "## Files that aren't affected" \
  "## Files that aren$(printf '\342\200\231')t affected"; do
  under "$negated" "- \`src/b.sh\` (update)
- \`docs/c.md\`"
  check "$RC:$OUT" "3:$(paths_gap "$negated")" "paths under a negated files heading, $negated: reported like any other"
done

under "## Files affected" "### Code

- \`src/a.sh\` (update)"
check "$RC:$OUT" "3:$(paths_gap "## Files affected")" "paths under a sub-heading: the section's items are still its items"

under "## Affected files" "- \`Makefile\` (update)"
check "$RC:$OUT" "3:$(paths_gap "## Affected files")" "an extensionless path with a tag lists a path"

under "## Notes" "- the helper script

  that ships with it (update)
- the installer
  - its config (new)"
check "$RC:$OUT" "3:$(paths_gap "## Notes")" "an item whose last block, or nested item, ends in a tag lists a path"

under "## Notes" "- the helper script (update)

  <div>shipped with it</div>"
check "$RC:$OUT" "0:" "an item whose last block is an HTML block with text does not end in a tag: not reported"

under "## Notes" "- the helper script (update)

  <!-- shipped with it -->"
check "$RC:$OUT" "3:$(paths_gap "## Notes")" "an HTML block holding only a comment carries no text, so the block before it ends the item"

under "Notes
-----" "- \`src/a.sh\` (update)"
check "$RC:$OUT" "3:$(paths_gap 'Notes\n-----')" "a setext heading over a list of paths is named by its source text as written, on one line"

under "## Affected files" "* \`src/a.sh\` (update)
1. \`README.md\`
  - \`docs/c.md\`"
check "$RC:$OUT" "3:$(paths_gap "## Affected files")" "'*', numbered and indented items that list a path: reported"

run "## Code and instruction Markdown acceptance

### Mechanical

- [exists] src/a.sh

## Files likely affected

- \`src/a.sh\` (update)"
check "$RC" 3 "paths under another heading beside a graded bullet: exit 3"
check "$OUT" "Acceptance criteria: Mechanical bullet \"- [exists] src/a.sh\" names a file the files-affected section does not list: src/a.sh
$(paths_gap "## Files likely affected")" \
  "paths under another heading beside a graded bullet: its items are not read as the files-affected list"

under "## Files affected" "- \`src/a.sh\` (update)
- the design is prose only"
check "$RC:$OUT" "0:" "a section mixing path and non-path items: not reported"

under "## Notes" "- \`src/a.sh\` (update)
- Title
  -----"
check "$RC:$OUT" "0:" "an item holding a level-2 setext heading stays an item of its section: a mixed section, not reported"

under "## Notes" "- \`src/a.sh\` (update)
- <span>prose</span> only"
check "$RC:$OUT" "0:" "an item opening with an HTML tag is an item: a mixed section, not reported"

under "## Notes" "- \`src/a.sh\` (update)
- <div>prose only</div>"
check "$RC:$OUT" "0:" "an item holding an HTML block is an item: a mixed section, not reported"

under "## Why no files are affected" "Nothing in the tree changes.

- the design is prose only
- Node.js stays as it is"
check "$RC:$OUT" "0:" "a section of prose items: not reported"

under "## Profiles affected" "- \`dev\`
- \`prod\`"
check "$RC:$OUT" "0:" "backticked tokens with no slash and no extension: not reported"

under "## Files affected" "- \`dev\` and \`prod\` keep their profiles
- none."
check "$RC:$OUT" "0:" "backticked tokens that are not paths: not reported"

under "## Files affected" "Prose with no list item."
check "$RC:$OUT" "0:" "a section with no list item: not reported"

run "## Code and instruction Markdown acceptance

### Mechanical

- [exists] src/a.sh

## Files affected (floor)

### Files affected by the code

- \`src/a.sh\` (update)"
check "$RC:$OUT" "0:" "a files heading below level 2 inside the files-affected section: its bullets stay the list"

run "## Code and instruction Markdown acceptance

### Files affected

### Mechanical

- [exists] src/a.sh

$FILES_ALL"
check "$RC:$OUT" "0:" "a files heading below level 2 inside an acceptance section: its Mechanical bullets are still graded"

run "## Code and instruction Markdown acceptance

### Notes

- not a criterion

## Documentation acceptance

### Mechanical

### Semantic

-$SP

$FILES_ALL"
check "$RC" 3 "sections with no bullet: exit 3"
check_lines "$OUT" 2 "sections with no bullet: one gap per section with no bullet"
check_contains "$OUT" 'Acceptance criteria: "## Code and instruction Markdown acceptance" carries no bullet under "### Mechanical" or "### Semantic"' "sections with no bullet: a bullet under another sub-heading does not count"
check_contains "$OUT" 'Acceptance criteria: "## Documentation acceptance" carries no bullet under "### Mechanical" or "### Semantic"' "sections with no bullet: a bullet with no text does not count"

# --- invocation -------------------------------------------------------

printf '' >"$SANDBOX/body.md"
OUT=$(cd "$REPO" && PATH="/usr/bin:/bin" "$CHECK" 7 "${ALLOW[@]}" 2>"$SANDBOX/err")
RC=$?
check "$RC" 1 "no issue-view: exit 1"
check_contains "$(cat "$SANDBOX/err")" "issue-view is not on PATH" "no issue-view: the message names issue-view"

OUT=$(cd "$REPO" && PATH="$SANDBOX/viewonly:/usr/bin:/bin" "$CHECK" 7 "${ALLOW[@]}" 2>"$SANDBOX/err")
RC=$?
check "$RC" 1 "no git-issue-branch: exit 1"
check_contains "$(cat "$SANDBOX/err")" "git-issue-branch is not on PATH" "no git-issue-branch: the message names git-issue-branch"

# The stubs alone on PATH, so no cmark-gfm is found wherever it is
# installed; bash is named by path, since env cannot find it here.
rm -f "$SANDBOX/viewed"
OUT=$(cd "$REPO" && PATH="$SANDBOX/bin" /bin/bash "$CHECK" 7 "${ALLOW[@]}" 2>"$SANDBOX/err")
RC=$?
check "$RC:$OUT" "1:" "no cmark-gfm: exit 1 and no gap line"
check_contains "$(cat "$SANDBOX/err")" "cmark-gfm is not on PATH" "no cmark-gfm: the message names cmark-gfm"
check "$([ -e "$SANDBOX/viewed" ] && echo read)" "" "no cmark-gfm: nothing is read or graded"

# usage <label> <arg>...: the call exits 2 without reading the issue.
usage() {
  local label=$1
  shift
  rm -f "$SANDBOX/viewed"
  OUT=$(cd "$REPO" && PATH="$SANDBOX/bin:$PATH" "$CHECK" "$@" 2>"$SANDBOX/err")
  check "$?" 2 "$label: exit 2"
  check "$([ -e "$SANDBOX/viewed" ] && echo read)" "" "$label: the issue is not read"
}
usage "no argument"
usage "a non-numeric argument" 'x;y' "${ALLOW[@]}"
usage "no --allow-status" 7
check_contains "$(cat "$SANDBOX/err")" "no --allow-status name was given" "no --allow-status: the message says so"
usage "an --allow-status with no name" 7 --allow-status
usage "an empty --allow-status name" 7 --allow-status ''
usage "an unknown option" 7 "${ALLOW[@]}" --allow
usage "two issues" 7 8 "${ALLOW[@]}"
# An empty body is itself a gap, so this case serves a body that passes,
# leaving the '#' as the one thing exit 0 can rest on.
printf '%s\n' "$PASSING" >"$SANDBOX/body.md"
OUT=$(cd "$REPO" && PATH="$SANDBOX/bin:$PATH" "$CHECK" '#7' "${ALLOW[@]}" 2>"$SANDBOX/err")
check "$?" 0 "a leading '#' is accepted"
OUT=$(cd "$REPO" && PATH="$SANDBOX/bin:$PATH" "$CHECK" --allow-status Todo '#7' 2>"$SANDBOX/err")
check "$?" 0 "--allow-status may come before the issue"
for form in 'r#7' 'o/r#7' 'H.example/O/R#7' 'https://h.example/o/r/issues/7'; do
  OUT=$(cd "$REPO" && PATH="$SANDBOX/bin:$PATH" "$CHECK" "$form" "${ALLOW[@]}" 2>"$SANDBOX/err")
  check "$?" 0 "the form $form is accepted"
done
git -C "$REPO" branch ab/issue-7-prefixed
OUT=$(cd "$REPO" && PATH="$SANDBOX/bin:$PATH" "$CHECK" 'h.example/o/r#7' "${ALLOW[@]}" 2>"$SANDBOX/err")
check "$?:$OUT" "4:Local branch: the local branch ab/issue-7-prefixed names issue 7; once no run is using it, delete it with git branch -D ab/issue-7-prefixed" \
  "a full form is refused by number, as its short form is"
git -C "$REPO" branch -q -D ab/issue-7-prefixed
no_marker "invocation"
usage "an issue in another repository" 'other/repo#7' "${ALLOW[@]}"
check_contains "$(cat "$SANDBOX/err")" "is not in this checkout's repository, h.example/o/r" \
  "an issue in another repository: the message names the checkout's repository"
usage "a pull-request URL" 'https://h.example/o/r/pull/7' "${ALLOW[@]}"

echo
if [ "$FAILURES" -eq 0 ]; then
  echo "All cases passed."
else
  echo "$FAILURES case(s) failed."
  exit 1
fi
