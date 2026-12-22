#!/usr/bin/env bash
#
# memory-capture.sh -- PreToolUse hook (matcher: Write|Edit): record a Write
# into a memory directory as one YAML file under
# ${XDG_STATE_HOME:-$HOME/.local/state}/memory-tools/<host>/<owner>/<repo>/,
# named <stamp>-<tool-use-id>.yml, <stamp> being the UTC capture time as
# YYYYMMDDTHHMMSSZ, and rendered by memory-record.jq beside this script, then
# refuse the Write, so the record is the only copy of the memory. An Edit
# into a memory directory is refused and not recorded. The memory
# directories, with <config> being CLAUDE_CONFIG_DIR when set and non-empty
# and ~/.claude otherwise:
#
#   agent-user     <config>/agent-memory/<agent>/
#   auto           <config>/projects/<project>/memory/, or autoMemoryDirectory
#   agent-local    <dir>/.claude/agent-memory-local/<agent>/
#   agent-project  <dir>/.claude/agent-memory/<agent>/
#
# They are matched in that order, so a file under ~/.claude/agent-memory/
# is agent-user although it also has the agent-project shape, with <dir>
# being the home directory.
#
# <host>/<owner>/<repo> comes from the origin remote of the hook's cwd for
# every kind, an ssh origin's host being the one `ssh -G` reports, with
# ssh.github.com as github.com. git runs in cwd and nowhere else, so a memory
# whose directory does not exist is recorded like any other.
#
# The hook exits 0 on every input. It either refuses the call, printing one
# JSON object whose hookSpecificOutput denies it with a reason, or abstains,
# printing nothing. Without jq on PATH, or on input that is not exactly one
# JSON document as RFC 8259 defines it, a raw NUL byte or a byte sequence
# that is not UTF-8 included, it refuses. Otherwise it abstains on a call
# that is neither a Write nor an Edit, a document that is not an object
# included, or whose file_path is not absolute or lies in no memory
# directory, and refuses every other call, a memory Write it could not
# record included.
# Runs under the bash 3.2 macOS ships.
set -u

if ! command -v jq >/dev/null 2>&1; then
  # The input is read, as on every other path, before the hook answers.
  cat >/dev/null 2>&1
  printf '%s\n' '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"memory-tools needs jq on PATH, and refuses every Write and Edit until jq is installed."}}'
  exit 0
fi

hooks_dir=$(dirname "${BASH_SOURCE[0]}")

# refuse <reason> -- print the PreToolUse decision denying the call with
# <reason>, and exit 0. The decision is rendered whole before one printf
# writes it, and when jq cannot render it, a fixed decision denying the
# call is printed instead.
refuse() {
  local decision
  decision=$(jq -n -c --arg reason "$1" \
    '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $reason}}' 2>/dev/null) ||
    decision='{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"memory-tools could not render the reason it refuses this call, and refuses it."}}'
  printf '%s\n' "$decision"
  exit 0
}

# A command substitution drops a NUL byte, so each one is read as U+0001,
# which RFC 8259 allows nowhere raw: input holding a NUL is refused below
# rather than read without it. The substitution also drops trailing
# newlines, which turns no input that is not one JSON document into one.
input=$(LC_ALL=C tr '\000' '\001')

# json-document.jq prints the input back only when it is exactly one JSON
# document, with each byte sequence that is not UTF-8 replaced, so input it
# does not print back unchanged is refused.
document=$(printf '%s' "$input" | jq -n -j --rawfile text /dev/stdin -f "$hooks_dir/json-document.jq" 2>/dev/null) &&
  [ "$document" = "$input" ] ||
  refuse "memory-tools could not read the hook input as one JSON document, so it refuses the call."

# holds <jq-filter> -- succeed when <jq-filter>, run on the hook input,
# yields neither false nor null. The input holds no raw NUL, so a string
# read here is exactly the one the input encodes, an escaped NUL or a
# trailing newline included.
holds() {
  printf '%s' "$input" | jq -e "$1" >/dev/null 2>&1
}

# field <jq-path> -- print the string at <jq-path> in the hook input, or
# nothing when it is absent or not a string.
field() {
  printf '%s' "$input" | jq -j "$1 | strings" 2>/dev/null
}

tool=$(field .tool_name)
file_path=$(field .tool_input.file_path)
cwd=$(field .cwd)
session_id=$(field .session_id)
tool_use_id=$(field .tool_use_id)

case $tool in Write | Edit) ;; *) exit 0 ;; esac
holds '.tool_input.file_path | strings | startswith("/")' || exit 0

config=${CLAUDE_CONFIG_DIR:-${HOME:-}/.claude}
config=${config%/}

# auto_memory_directory -- print the autoMemoryDirectory the first of the
# local, project and user settings files sets, a leading ~ expanded and a
# trailing slash dropped, or nothing when none sets it. With a cwd that is
# not absolute, only the user settings file is read.
auto_memory_directory() {
  local settings value
  local files=("$config/settings.json")
  case $cwd in /*) files=("$cwd/.claude/settings.local.json" "$cwd/.claude/settings.json" "${files[@]}") ;; esac
  for settings in "${files[@]}"; do
    [ -f "$settings" ] || continue
    value=$(jq -j '.autoMemoryDirectory | strings' "$settings" 2>/dev/null)
    [ -n "$value" ] || continue
    case $value in
      \~) value=${HOME:-} ;;
      \~/*) value=${HOME:-}/${value#\~/} ;;
    esac
    printf '%s' "${value%/}"
    return
  done
}

auto_dir=$(auto_memory_directory)

kind=
case $file_path in
  "$config"/agent-memory/?*/?*) kind=agent-user ;;
  "$config"/projects/?*/memory/?*) kind=auto ;;
esac
if [ -z "$kind" ] && [ -n "$auto_dir" ]; then
  case $file_path in "$auto_dir"/?*) kind=auto ;; esac
fi
if [ -z "$kind" ]; then
  case $file_path in
    */.claude/agent-memory-local/?*/?*) kind=agent-local ;;
    */.claude/agent-memory/?*/?*) kind=agent-project ;;
    *) exit 0 ;;
  esac
fi

[ "$tool" = Write ] ||
  refuse "memory-tools refuses every Edit of a memory file, and recorded nothing: a memory is recorded when it is written whole with Write."

not_recorded="memory-tools refuses this Write to the memory file $file_path, and the memory was not recorded"
case $cwd in /*) ;; *) refuse "$not_recorded: the hook input's cwd is not an absolute path." ;; esac
# The id becomes part of a file name. Its code points are checked, so no
# locale widens A-Za-z.
holds '.tool_use_id | strings | length > 0 and (explode | all(
    (. >= 65 and . <= 90) or (. >= 97 and . <= 122) or (. >= 48 and . <= 57) or . == 95 or . == 45))' ||
  refuse "$not_recorded: the hook input's tool_use_id is empty or holds a character outside A-Za-z0-9_-."
[ "$(printf '%s' "$input" | jq -r '.tool_input.content | type' 2>/dev/null)" = string ] ||
  refuse "$not_recorded: the hook input's tool_input.content is not a string."

url=$(git -C "$cwd" remote get-url origin 2>/dev/null) ||
  refuse "$not_recorded: the origin remote of $cwd could not be read."
unreducible="$not_recorded: the origin URL $url of $cwd does not reduce to a host, an owner and a repository."

# ssh_hostname <host> -- the hostname ssh connects to for <host>, as `ssh -G`
# reports it, with ssh.github.com, in any case, as github.com; <host> itself
# when ssh is not on PATH, fails, or reports no hostname. This is the host
# github-ref gives an ssh remote, so an alias a `Host` block renames keys the
# same directory as the host it reaches, as does an ssh remote a session's
# git shim makes git report as https.
ssh_hostname() {
  local out key value real=
  if command -v ssh >/dev/null 2>&1 && out=$(ssh -G -- "$1" </dev/null 2>/dev/null); then
    while read -r key value; do
      if [ "$key" = hostname ]; then real=$value; fi
    done <<<"$out"
  fi
  case "$real" in
    '') real=$1 ;;
    [Ss][Ss][Hh].[Gg][Ii][Tt][Hh][Uu][Bb].[Cc][Oo][Mm]) real=github.com ;;
  esac
  printf '%s\n' "$real"
}

# Reduce the URL to a host and a path for the https://, ssh:// and
# scp-like user@host:path forms, dropping a user, a port and a trailing
# .git. An ssh URL -- an scp-like one, or one whose scheme is ssh, git+ssh
# or ssh+git -- has its host folded by ssh_hostname.
ssh=
case $url in
  ssh://* | git+ssh://* | ssh+git://*) ssh=1 ;;
esac
case $url in
  *://*)
    rest=${url#*://}
    host=${rest%%/*}
    path=${rest#*/}
    [ "$path" != "$rest" ] || refuse "$unreducible"
    ;;
  *:*)
    host=${url%%:*}
    path=${url#*:}
    ssh=1
    ;;
  *) refuse "$unreducible" ;;
esac
host=${host##*@}
host=${host%%:*}
[ -z "$ssh" ] || host=$(ssh_hostname "$host")
path=${path%/}
path=${path%.git}
case $path in */*) ;; *) refuse "$unreducible" ;; esac
repo=${path##*/}
owner=${path%/*}
owner=${owner##*/}
# Each part becomes a directory name under the state directory.
for part in "$host" "$owner" "$repo"; do
  case $part in '' | . | .. | *[!A-Za-z0-9._-]*) refuse "$unreducible" ;; esac
done

stamp=$(date -u +%Y%m%dT%H%M%SZ)
captured_at="${stamp:0:4}-${stamp:4:2}-${stamp:6:2}T${stamp:9:2}:${stamp:11:2}:${stamp:13:2}Z"

state_dir="${XDG_STATE_HOME:-${HOME:-}/.local/state}/memory-tools/$host/$owner/$repo"
case $state_dir in
  /*) ;;
  *) refuse "$not_recorded: the state directory $state_dir is not an absolute path." ;;
esac
mkdir -p "$state_dir" 2>/dev/null ||
  refuse "$not_recorded: the state directory $state_dir could not be created."
unwritten="$not_recorded: the record could not be written in the state directory $state_dir."
tmp=$(mktemp "$state_dir/.record.XXXXXX" 2>/dev/null) || refuse "$unwritten"
content=$tmp.content
record=$state_dir/$stamp-$tool_use_id.yml

if printf '%s' "$input" | jq -j '.tool_input.content' >"$content" 2>/dev/null &&
  jq -n -j \
    --arg kind "$kind" \
    --arg source_path "$file_path" \
    --arg tool "$tool" \
    --arg session_id "$session_id" \
    --arg captured_at "$captured_at" \
    --rawfile content "$content" \
    -f "$hooks_dir/memory-record.jq" >"$tmp" 2>/dev/null &&
  mv -f "$tmp" "$record" 2>/dev/null; then
  rm -f "$content"
  refuse "memory-tools recorded this memory at $record, and refuses the Write: the memory file is not to be written by any other means."
fi
rm -f "$tmp" "$content"
refuse "$unwritten"
