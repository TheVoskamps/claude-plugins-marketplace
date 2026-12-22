#!/usr/bin/env bash
#
# memory-capture-test.sh -- replay synthetic PreToolUse events against
# plugins/memory-tools/hooks/memory-capture.sh in a sandbox of git repos
# and config directories, and check which calls the hook refuses and with
# what reason, which calls leave a record, where, and what it holds. Needs
# jq and mikefarah yq on PATH.
#
# Usage: memory-capture-test.sh    (exit 0 when every case passes)

set -uo pipefail

TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HOOK="$TEST_DIR/../hooks/memory-capture.sh"
FAILURES=0

SANDBOX="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/memory-capture-test.XXXXXX")" && pwd -P)"
trap 'chmod -R u+w "$SANDBOX"; rm -rf "$SANDBOX"' EXIT

HOME_DIR="$SANDBOX/home"
STATE="$SANDBOX/state"
CFG="$SANDBOX/cfg"
REPO="$SANDBOX/repo"
NO_ORIGIN="$SANDBOX/no-origin"
NOT_A_REPO="$SANDBOX/not-a-repo"
RECORDS="$STATE/memory-tools/github.com/o/r"
mkdir -p "$HOME_DIR/.claude" "$CFG" "$REPO/.claude" "$NO_ORIGIN" "$NOT_A_REPO"

# Git reads a scratch global config and no system or session one, so no
# insteadOf of the caller's rewrites an origin.
export GIT_CONFIG_GLOBAL="$SANDBOX/gitconfig" GIT_CONFIG_NOSYSTEM=1
unset GIT_CONFIG_COUNT GIT_CONFIG_PARAMETERS GIT_CONFIG_SYSTEM
: >"$GIT_CONFIG_GLOBAL"
# The sandbox sits under TMPDIR, which may itself lie inside a checkout.
export GIT_CEILING_DIRECTORIES="$SANDBOX"

git -C "$REPO" init -q -b work
git -C "$REPO" remote add origin git@github.com:o/r.git
git -C "$NO_ORIGIN" init -q -b work

# The stub ssh answers `-G -- <host>` as `ssh -G` does, naming github.com
# for the alias github-work, ssh.github.com for the alias github-443, and
# the host itself for any other, so no run reads the user's ssh config.
mkdir -p "$SANDBOX/bin"
cat >"$SANDBOX/bin/ssh" <<'EOF'
#!/bin/sh
case "$3" in
  github-work) h=github.com ;;
  github-443) h=ssh.github.com ;;
  *) h=$3 ;;
esac
printf 'user git\nhostname %s\nport 22\n' "$h"
EOF
chmod +x "$SANDBOX/bin/ssh"
export PATH="$SANDBOX/bin:$PATH"

# A PATH holding bash and cat and no jq, for the hook's jq check.
NO_JQ="$SANDBOX/no-jq"
mkdir -p "$NO_JQ"
ln -s "$(command -v bash)" "$NO_JQ/bash"
ln -s "$(command -v cat)" "$NO_JQ/cat"

pass() { echo "PASS  $1"; }
fail() {
  echo "FAIL  $1"
  shift
  local line
  for line in "$@"; do echo "      $line"; done
  FAILURES=$((FAILURES + 1))
}

# event <tool> <file-path> <cwd> [<content>] -- print a PreToolUse event.
# A Write carries <content>; an Edit carries an old and a new string.
event() {
  jq -n -c --arg tool "$1" --arg path "$2" --arg cwd "$3" --arg content "${4-}" '{
    session_id: "s-1", cwd: $cwd, hook_event_name: "PreToolUse", tool_name: $tool,
    tool_input: (if $tool == "Write" then {file_path: $path, content: $content}
      else {file_path: $path, old_string: "a", new_string: "b"} end),
    tool_use_id: "toolu_01"
  }'
}

# run_hook <label> <stdin> [<env-argument>…] -- run the hook on <stdin>,
# as run_hook_bytes does.
run_hook() {
  local label=$1
  printf '%s' "$2" >"$SANDBOX/stdin"
  shift 2
  run_hook_bytes "$label" "$@"
}

# spliced <text> <bytes> -- write <text> to the hook's stdin file with its
# one @X@ replaced by <bytes>, backslash escapes as printf's %b expands them,
# so the input can carry a NUL or a byte sequence that is not UTF-8.
spliced() {
  {
    printf '%s' "${1%%@X@*}"
    printf '%b' "$2"
    printf '%s' "${1#*@X@}"
  } >"$SANDBOX/stdin"
}

# run_hook_bytes <label> [<env-argument>…] -- run the hook on the stdin
# file with HOME and XDG_STATE_HOME pointed into the sandbox and
# CLAUDE_CONFIG_DIR unset, then the env arguments, keeping its stdout in
# OUT, and check it exits 0 with nothing on stderr. The state directory is
# emptied first.
OUT=
run_hook_bytes() {
  local label=$1 status err
  shift
  rm -rf "$STATE"
  OUT=$(env -u CLAUDE_CONFIG_DIR HOME="$HOME_DIR" XDG_STATE_HOME="$STATE" "$@" \
    "$HOOK" <"$SANDBOX/stdin" 2>"$SANDBOX/stderr")
  status=$?
  err=$(<"$SANDBOX/stderr")
  if [ "$status" -ne 0 ] || [ -n "$err" ]; then
    fail "$label: exits 0 with nothing on stderr" "status: $status" "stderr: $err"
  fi
}

# record_files -- print every file under the state directory, one per line.
record_files() {
  [ -d "$STATE" ] || return 0
  find "$STATE" -type f | sort
}

# refusal_reason -- print the last run's reason when its stdout is one JSON
# object whose hookSpecificOutput denies the call on PreToolUse with a
# non-empty reason, and return non-zero otherwise.
refusal_reason() {
  printf '%s' "$OUT" | jq -e -s -j '
    select(length == 1) | .[0].hookSpecificOutput
    | select(.hookEventName == "PreToolUse" and .permissionDecision == "deny")
    | .permissionDecisionReason | strings | select(length > 0)' 2>/dev/null
}

# check_refused <label> <needle>… -- check that the last run refused the
# call with a reason containing every needle. Prints nothing on success; on
# failure records it with fail and returns 1.
check_refused() {
  local label=$1 reason needle
  shift
  if ! reason=$(refusal_reason); then
    fail "$label" "expected a refusal" "stdout: $OUT"
    return 1
  fi
  for needle in "$@"; do
    if [[ $reason != *"$needle"* ]]; then
      fail "$label" "reason lacks: $needle" "reason: $reason"
      return 1
    fi
  done
}

# expect_refused <label> <needle>… -- check that the last run refused the
# call with a reason containing every needle, and left no record.
expect_refused() {
  local label=$1 files
  check_refused "$@" || return
  files=$(record_files)
  if [ -n "$files" ]; then
    fail "$label" "expected no record" "found: $files"
  else
    pass "$label"
  fi
}

# expect_abstained <label> -- check that the last run printed nothing and
# left no record.
expect_abstained() {
  local files
  files=$(record_files)
  if [ -n "$OUT" ]; then
    fail "$1" "expected no output" "stdout: $OUT"
  elif [ -n "$files" ]; then
    fail "$1" "expected no record" "found: $files"
  else
    pass "$1"
  fi
}

# expect_record <label> <kind> <source-path> <tool> <content> [<session-id>]
# -- check that the last run left exactly one record, in the o/r directory
# and named <stamp>-toolu_01.yml, <stamp> being the capture time as
# YYYYMMDDTHHMMSSZ, holding every key in order, that each key reads back
# from YAML as the matching argument, session-id as <session-id> or s-1 and
# captured-at as <stamp>'s instant, and that the run refused the call with
# a reason naming the record.
expect_record() {
  local label=$1 kind=$2 source=$3 tool=$4 content=$5 session=${6-s-1} files name stamp captured expected actual read_back
  files=$(record_files)
  name=${files##*/}
  if [ "$files" != "$RECORDS/$name" ]; then
    fail "$label" "expected one record under $RECORDS" "found: ${files:-none}"
    return
  fi
  if ! [[ $name =~ ^([0-9]{8}T[0-9]{6}Z)-toolu_01\.yml$ ]]; then
    fail "$label" "record name: $name"
    return
  fi
  stamp=${BASH_REMATCH[1]}
  check_refused "$label" "$files" "not to be written by any other means" || return
  captured="${stamp:0:4}-${stamp:4:2}-${stamp:6:2}T${stamp:9:2}:${stamp:11:2}:${stamp:13:2}Z"
  expected=$(jq -n -r --arg kind "$kind" --arg source "$source" --arg tool "$tool" --arg session "$session" \
    --arg captured "$captured" --arg content "$content" \
    '[$kind, $source, $tool, $session, $captured, $content] | @json')
  actual=$(yq -o json -I 0 '[.kind, ."source-path", .tool, ."session-id", ."captured-at", .content]' "$files" 2>&1)
  # yq and jq escape DEL, U+2028 and U+2029 differently, so the read-back
  # is re-encoded by jq before the two are compared.
  actual=$(printf '%s' "$actual" | jq -c . 2>/dev/null || printf '%s' "$actual")
  read_back=$(yq -o json -I 0 'keys' "$files" 2>&1)
  if [ "$read_back" != '["kind","source-path","tool","session-id","captured-at","content"]' ]; then
    fail "$label" "keys: $read_back"
  elif [ "$actual" != "$expected" ]; then
    fail "$label" "expected: $expected" "actual:   $actual"
  else
    pass "$label"
  fi
}

MEMORY="$REPO/.claude/agent-memory/issue-developer/MEMORY.md"

# --- jq is not on PATH ----------------------------------------------------------

run_hook "no jq, memory Write" "$(event Write "$MEMORY" "$REPO" x)" PATH="$NO_JQ"
expect_refused "no jq: a memory Write is refused, naming jq" jq
run_hook "no jq, Read" "$(event Read "$REPO/src/a.md" "$REPO")" PATH="$NO_JQ"
expect_refused "no jq: every other call is refused too, naming jq" jq

# --- input that is not exactly one JSON document ----------------------------------

run_hook "malformed" '{"tool_name": "Write", '
expect_refused "malformed JSON is refused" "could not read the hook input"
run_hook "empty" ''
expect_refused "empty input is refused" "could not read the hook input"
run_hook "two documents" '{"tool_name":"Read"}{"a":1}'
expect_refused "two concatenated JSON documents are refused" "could not read the hook input"
run_hook "memory Write twice" "$(event Write "$MEMORY" "$REPO" x)$(event Write "$MEMORY" "$REPO" x)"
expect_refused "a memory Write concatenated with itself is refused, nothing recorded" "could not read the hook input"

# Forms RFC 8259 does not allow, some of which jq parses, each standing for
# the whole input and inside a memory Write.
WRITE=$(event Write "$MEMORY" "$REPO" x | jq -c '.n = "@N@"')
value='"@N@"'
for form in NaN nan -NaN Infinity -Infinity infinity 01 -01 +1 1. .5 1e 0x1 truex '[1,]'; do
  run_hook "$form" "$form"
  expect_refused "the input $form is refused" "could not read the hook input"
  run_hook "memory Write holding $form" "${WRITE/$value/$form}"
  expect_refused "a memory Write holding the value $form is refused, nothing recorded" "could not read the hook input"
done
escape='\x'
run_hook "invalid escape" "${WRITE/@N@/$escape}"
expect_refused "a memory Write holding the escape \\x is refused, nothing recorded" "could not read the hook input"

# Raw bytes, written to the stdin file by spliced: a NUL, which a command
# substitution would drop; a byte order mark; a control character inside a
# string, which RFC 8259 does not allow; and bytes that are not UTF-8, which
# jq's reading would replace.
WRITE=$(event Write "$MEMORY" "$REPO" x | jq -c '.tool_use_id = "ab@X@cd"')
spliced "$WRITE" '\000'
run_hook_bytes "raw NUL in tool_use_id"
expect_refused "a memory Write with a raw NUL inside tool_use_id is refused, nothing recorded" "could not read the hook input"
spliced "$(event Write "$MEMORY" "$REPO" x)@X@" '\000'
run_hook_bytes "raw NUL after the document"
expect_refused "a memory Write followed by a raw NUL is refused, nothing recorded" "could not read the hook input"
spliced "@X@$(event Write "$MEMORY" "$REPO" x)" '\357\273\277'
run_hook_bytes "byte order mark"
expect_refused "a memory Write led by a byte order mark is refused, nothing recorded" "could not read the hook input"
WRITE=$(event Write "$MEMORY" "$REPO" x | jq -c '.tool_input.content = "a@X@b"')
for bytes in '\001' '\t' '\n' '\037'; do
  spliced "$WRITE" "$bytes"
  run_hook_bytes "raw control character $bytes in a string"
  expect_refused "a memory Write whose content holds the raw control character $bytes is refused, nothing recorded" \
    "could not read the hook input"
done
for bytes in '\377' '\200' '\303' '\300\257' '\355\240\200' '\364\220\200\200'; do
  spliced "$WRITE" "$bytes"
  run_hook_bytes "bytes $bytes in a string"
  expect_refused "a memory Write whose content holds the bytes $bytes, not UTF-8, is refused, nothing recorded" \
    "could not read the hook input"
done

# --- JSON documents that are not an object ----------------------------------------

for document in '[]' 5 '"x"' null '[{"tool_name":"Write"}]'; do
  run_hook "document $document" "$document"
  expect_abstained "abstains: the JSON document $document, which is not an object"
done

# --- one JSON document read whole -------------------------------------------------

run_hook "surrounding whitespace" $' \t\r\n'"$(event Write "$MEMORY" "$REPO" $'w\n')"$' \t\r\n\n'
expect_record "a memory Write surrounded by whitespace is recorded" agent-project "$MEMORY" Write $'w\n'
content=$(printf 'é%.0s' $(seq 5000))$'\n'
run_hook "multibyte content past 8 KiB" "$(event Write "$MEMORY" "$REPO" "$content")"
expect_record "a memory Write whose multibyte content runs past 8 KiB is recorded" agent-project "$MEMORY" Write "$content"

# --- a refusal jq cannot render ---------------------------------------------------

# A jq that fails when asked to render a refusal and runs the real jq
# otherwise.
RENDER_FAILS="$SANDBOX/render-fails"
mkdir -p "$RENDER_FAILS"
cat >"$RENDER_FAILS/jq" <<EOF
#!/bin/sh
case "\$*" in *permissionDecisionReason*) exit 5 ;; esac
exec "$(command -v jq)" "\$@"
EOF
chmod +x "$RENDER_FAILS/jq"

run_hook "render fails, Edit" "$(event Edit "$MEMORY" "$REPO")" PATH="$RENDER_FAILS:$PATH"
expect_refused "Edit of a memory file whose refusal jq cannot render: still refused" "could not render"
run_hook "render fails, Write" "$(event Write "$MEMORY" "$REPO" x)" PATH="$RENDER_FAILS:$PATH"
check_refused "memory Write whose refusal jq cannot render: still refused" "could not render" &&
  pass "memory Write whose refusal jq cannot render: still refused"

# --- calls the hook abstains on --------------------------------------------------

run_hook "Read" "$(event Write "$MEMORY" "$REPO" x | jq -c '.tool_name = "Read"')"
expect_abstained "abstains: a tool other than Write or Edit"
run_hook "relative file_path" "$(event Write .claude/agent-memory/x/MEMORY.md "$REPO" x)"
expect_abstained "abstains: a file_path that is not absolute"
run_hook "NUL-led file_path" "$(event Write "$MEMORY" "$REPO" x | jq -c --arg p "$REPO/.claude/agent-memory/x/MEMORY.md" \
  '.tool_input.file_path = "\u0000" + $p')"
expect_abstained "abstains: a file_path that opens with a NUL"
run_hook "outside, Write" "$(event Write "$REPO/src/notes.md" "$REPO" x)"
expect_abstained "abstains: a Write outside every memory directory"
run_hook "outside, Edit" "$(event Edit "$REPO/src/notes.md" "$REPO")"
expect_abstained "abstains: an Edit outside every memory directory"

# --- Edit -----------------------------------------------------------------------

run_hook "Edit" "$(event Edit "$MEMORY" "$REPO")"
expect_refused "Edit of a memory file: refused, nothing recorded" "written whole with Write"

# --- a Write refused before anything is recorded -------------------------------------

run_hook "relative cwd" "$(event Write "$MEMORY" repo x)"
expect_refused "Write with a cwd that is not absolute: refused, nothing recorded" cwd "not recorded"

run_hook "empty tool_use_id" "$(event Write "$MEMORY" "$REPO" x | jq -c '.tool_use_id = ""')"
expect_refused "Write with an empty tool_use_id: refused, nothing recorded" tool_use_id
run_hook "bad tool_use_id" "$(event Write "$MEMORY" "$REPO" x | jq -c '.tool_use_id = "../x"')"
expect_refused "Write with a tool_use_id holding /: refused, nothing recorded" tool_use_id
run_hook "tool_use_id with a trailing newline" "$(event Write "$MEMORY" "$REPO" x | jq -c '.tool_use_id = "toolu_ok\n"')"
expect_refused "Write with a tool_use_id ending in a newline: refused, nothing recorded" tool_use_id
run_hook "tool_use_id with a NUL" "$(event Write "$MEMORY" "$REPO" x | jq -c '.tool_use_id = "tool\u0000u"')"
expect_refused "Write with a tool_use_id holding a NUL: refused, nothing recorded" tool_use_id
for id in é ß toolu_é1; do
  run_hook "tool_use_id $id" "$(event Write "$MEMORY" "$REPO" x | jq -c --arg id "$id" '.tool_use_id = $id')" \
    LC_ALL=en_US.UTF-8
  expect_refused "Write with the non-ASCII tool_use_id $id under en_US.UTF-8: refused, nothing recorded" tool_use_id
done

run_hook "numeric content" "$(event Write "$MEMORY" "$REPO" x | jq -c '.tool_input.content = 5')"
expect_refused "Write whose content is a number: refused, nothing recorded" tool_input.content
run_hook "absent content" "$(event Write "$MEMORY" "$REPO" x | jq -c 'del(.tool_input.content)')"
expect_refused "Write with no content: refused, nothing recorded" tool_input.content

run_hook "no origin, agent-project" "$(event Write "$NO_ORIGIN/.claude/agent-memory/x/MEMORY.md" "$NO_ORIGIN" x)"
expect_refused "agent-project Write in a repo with no origin: refused, nothing recorded" origin "not recorded"
run_hook "no origin, auto" "$(event Write "$HOME_DIR/.claude/projects/-no-origin/memory/MEMORY.md" "$NO_ORIGIN" x)"
expect_refused "auto Write whose cwd has no origin: refused, nothing recorded" origin "not recorded"
run_hook "cwd not a repo" "$(event Write "$MEMORY" "$NOT_A_REPO" x)"
expect_refused "Write whose cwd is in no repo: refused, nothing recorded" origin "not recorded"

for origin in r https://github.com/r https://github.com 'git@github.com:o/r b.git'; do
  git -C "$REPO" remote set-url origin "$origin"
  run_hook "origin $origin" "$(event Write "$MEMORY" "$REPO" x)"
  expect_refused "origin '$origin' reduces to no host, owner and repo: refused, nothing recorded" origin "not recorded"
done
git -C "$REPO" remote set-url origin git@github.com:o/r.git

: >"$SANDBOX/a-file"
run_hook "state directory under a file" "$(event Write "$MEMORY" "$REPO" x)" XDG_STATE_HOME="$SANDBOX/a-file"
expect_refused "Write whose state directory cannot be created: refused" \
  "$SANDBOX/a-file/memory-tools/github.com/o/r" "not recorded"

READ_ONLY="$SANDBOX/read-only"
mkdir -p "$READ_ONLY/memory-tools/github.com/o/r"
chmod 555 "$READ_ONLY/memory-tools/github.com/o/r"
run_hook "read-only state directory" "$(event Write "$MEMORY" "$REPO" x)" XDG_STATE_HOME="$READ_ONLY"
if [ -n "$(find "$READ_ONLY" -type f)" ]; then
  fail "Write whose record cannot be written: refused" "found: $(find "$READ_ONLY" -type f)"
else
  expect_refused "Write whose record cannot be written: refused" \
    "$READ_ONLY/memory-tools/github.com/o/r" "not recorded"
fi
chmod 755 "$READ_ONLY/memory-tools/github.com/o/r"

# --- each kind ----------------------------------------------------------------

run_hook "agent-project" "$(event Write "$MEMORY" "$REPO" $'# Memory\n- one\n')"
expect_record "agent-project: a Write under <dir>/.claude/agent-memory/<agent>/" \
  agent-project "$MEMORY" Write $'# Memory\n- one\n'

path="$REPO/.claude/agent-memory-local/style-checker/notes.md"
run_hook "agent-local" "$(event Write "$path" "$REPO" $'local\n')"
expect_record "agent-local: a Write under <dir>/.claude/agent-memory-local/<agent>/" \
  agent-local "$path" Write $'local\n'

path="$HOME_DIR/.claude/agent-memory/docs-writer/MEMORY.md"
run_hook "agent-user" "$(event Write "$path" "$REPO" $'user\n')"
expect_record "agent-user: a Write under ~/.claude/agent-memory/<agent>/" \
  agent-user "$path" Write $'user\n'

path="$HOME_DIR/.claude/projects/-repo/memory/MEMORY.md"
run_hook "auto" "$(event Write "$path" "$REPO" $'auto\n')"
expect_record "auto: a Write under ~/.claude/projects/<project>/memory/" \
  auto "$path" Write $'auto\n'

# --- memory directories that do not exist, in no repo -----------------------------

path="$SANDBOX/elsewhere/.claude/agent-memory/x/MEMORY.md"
run_hook "agent-project elsewhere" "$(event Write "$path" "$REPO" $'e\n')"
expect_record "agent-project: a Write to a directory that does not exist is filed under cwd's origin" \
  agent-project "$path" Write $'e\n'

path="$SANDBOX/elsewhere/.claude/agent-memory-local/x/notes.md"
run_hook "agent-local elsewhere" "$(event Write "$path" "$REPO" $'e\n')"
expect_record "agent-local: a Write to a directory that does not exist is filed under cwd's origin" \
  agent-local "$path" Write $'e\n'

# --- CLAUDE_CONFIG_DIR ---------------------------------------------------------

path="$CFG/agent-memory/docs-writer/MEMORY.md"
run_hook "agent-user under CLAUDE_CONFIG_DIR" "$(event Write "$path" "$REPO" $'cfg user\n')" CLAUDE_CONFIG_DIR="$CFG"
expect_record "agent-user: matched under a CLAUDE_CONFIG_DIR other than ~/.claude" \
  agent-user "$path" Write $'cfg user\n'

path="$CFG/projects/-repo/memory/MEMORY.md"
run_hook "auto under CLAUDE_CONFIG_DIR" "$(event Write "$path" "$REPO" $'cfg auto\n')" CLAUDE_CONFIG_DIR="$CFG"
expect_record "auto: matched under a CLAUDE_CONFIG_DIR other than ~/.claude" \
  auto "$path" Write $'cfg auto\n'

path="$HOME_DIR/.claude/projects/-repo/memory/MEMORY.md"
run_hook "auto under ~/.claude with CLAUDE_CONFIG_DIR set" "$(event Write "$path" "$REPO" x)" CLAUDE_CONFIG_DIR="$CFG"
expect_abstained "auto: ~/.claude/projects is no memory directory once CLAUDE_CONFIG_DIR names another"

# --- autoMemoryDirectory --------------------------------------------------------

LOCAL_SETTINGS="$REPO/.claude/settings.local.json"
PROJECT_SETTINGS="$REPO/.claude/settings.json"
USER_SETTINGS="$HOME_DIR/.claude/settings.json"

# settings <local-dir> <project-dir> <user-dir> -- set autoMemoryDirectory
# in the local, project and user settings files; an empty value leaves
# that file without the key.
settings() {
  local file value i=0
  for file in "$LOCAL_SETTINGS" "$PROJECT_SETTINGS" "$USER_SETTINGS"; do
    i=$((i + 1))
    value=${!i}
    if [ -n "$value" ]; then
      jq -n --arg dir "$value" '{autoMemoryDirectory: $dir}' >"$file"
    else
      echo '{"model": "opus"}' >"$file"
    fi
  done
}

settings "$SANDBOX/mem-local" "" ""
path="$SANDBOX/mem-local/a.md"
run_hook "autoMemoryDirectory in settings.local.json" "$(event Write "$path" "$REPO" $'l\n')"
expect_record "auto: under an autoMemoryDirectory set in <cwd>/.claude/settings.local.json" \
  auto "$path" Write $'l\n'

settings "" "$SANDBOX/mem-project/" ""
path="$SANDBOX/mem-project/a.md"
run_hook "autoMemoryDirectory in settings.json" "$(event Write "$path" "$REPO" $'p\n')"
expect_record "auto: under an autoMemoryDirectory set in <cwd>/.claude/settings.json, trailing slash and all" \
  auto "$path" Write $'p\n'

settings "" "" \~/mem-user
path="$HOME_DIR/mem-user/a.md"
run_hook "autoMemoryDirectory in the user settings" "$(event Write "$path" "$REPO" $'u\n')"
expect_record "auto: under an autoMemoryDirectory set in <config>/settings.json, ~ expanded" \
  auto "$path" Write $'u\n'

settings "$SANDBOX/mem-local" "$SANDBOX/mem-project" \~/mem-user
path="$SANDBOX/mem-local/a.md"
run_hook "local beats project and user" "$(event Write "$path" "$REPO" $'l\n')"
expect_record "auto: settings.local.json wins over settings.json and the user settings" \
  auto "$path" Write $'l\n'
run_hook "project loses to local" "$(event Write "$SANDBOX/mem-project/a.md" "$REPO" x)"
expect_abstained "auto: the directory settings.json names is ignored when settings.local.json names another"
run_hook "user loses to local" "$(event Write "$HOME_DIR/mem-user/a.md" "$REPO" x)"
expect_abstained "auto: the directory the user settings name is ignored when settings.local.json names another"
run_hook "user settings with a relative cwd" "$(event Write "$HOME_DIR/mem-user/a.md" repo x)"
expect_refused "auto: with a cwd that is not absolute, the user settings alone name the directory" cwd

settings "" "$SANDBOX/mem-project" \~/mem-user
path="$SANDBOX/mem-project/a.md"
run_hook "project beats user" "$(event Write "$path" "$REPO" $'p\n')"
expect_record "auto: settings.json wins over the user settings" auto "$path" Write $'p\n'
run_hook "user loses to project" "$(event Write "$HOME_DIR/mem-user/a.md" "$REPO" x)"
expect_abstained "auto: the directory the user settings name is ignored when settings.json names another"

rm -f "$LOCAL_SETTINGS" "$PROJECT_SETTINGS" "$USER_SETTINGS"

# --- content the double-quoted scalar has to carry exactly -------------------------

for content in "no trailing newline" $'two trailing\n\n' $'  leading spaces\nthen none\n' \
  $'\tleading tab\nthen none\n' $'\t\n\ttab-only first line\n' $'x\n\ttab-led second line\n' \
  $'\n\nleading blank lines\n' $'\n' $'key: value # not a comment\n' "" \
  $'crlf\r\nline\r\n' $'bell\a and escape\e\n' $'del\x7f\n' $'next line\xc2\x85here\n' \
  $'line\xe2\x80\xa8separator\n' $'paragraph\xe2\x80\xa9separator\n' $'c1\xc2\x9acontrol\n'; do
  run_hook "content $(jq -n -c --arg c "$content" '$c')" "$(event Write "$MEMORY" "$REPO" "$content")"
  expect_record "content $(jq -n -c --arg c "$content" '$c') reads back unchanged" \
    agent-project "$MEMORY" Write "$content"
done

# --- session ids YAML would read as something other than a string ------------------

for session in 0x1F 0o17 0b101 1_000 1e3 +1 2026-11-27 yes Null; do
  run_hook "session-id $session" "$(event Write "$MEMORY" "$REPO" $'s\n' | jq -c --arg s "$session" '.session_id = $s')"
  expect_record "session-id $session reads back as a string" agent-project "$MEMORY" Write $'s\n' "$session"
done

# --- the origin's host ------------------------------------------------------------

for origin in https://github.com/o/r.git github-work:o/r.git ssh://git@github-443/o/r \
  ssh://git@ssh.github.com:443/o/r.git git+ssh://git@github-work/o/r.git; do
  git -C "$REPO" remote set-url origin "$origin"
  run_hook "origin $origin" "$(event Write "$MEMORY" "$REPO" $'h\n')"
  expect_record "origin $origin: the record lands in the github.com/o/r directory" \
    agent-project "$MEMORY" Write $'h\n'
done
git -C "$REPO" remote set-url origin git@github.com:o/r.git

echo
if [ "$FAILURES" -eq 0 ]; then
  echo "all passed"
else
  echo "$FAILURES failed"
  exit 1
fi
