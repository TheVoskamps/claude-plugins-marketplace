#!/usr/bin/env bash
#
# file-guard.sh -- PreToolUse hook on Read, Edit, Write, Grep and
# NotebookEdit: deny the call when the path it names, with symlinks resolved,
# is a protected key, as protected_keys in lib/gh-cc-id-config.sh lists them,
# is the grants directory or a path inside it, or, for Grep, is a directory
# that contains either. A path is the protected one when it is the same file,
# however its name is spelled, as a case-insensitive file system lets it be.
# Grep naming no path names the event's working directory. A relative path is
# taken against the event's working directory, and a relative working
# directory, or a relative XDG_STATE_HOME or XDG_CONFIG_HOME, against the
# hook's own. For every other call it prints nothing and exits 0. Runs under
# the bash 3.2 macOS ships.

set -uo pipefail

readonly PROG=file-guard.sh

root=$(dirname "${BASH_SOURCE[0]}")/..
# shellcheck source=../lib/gh-cc-id-common.sh
. "$root/lib/gh-cc-id-common.sh"
# shellcheck source=../lib/gh-cc-id-config.sh
. "$root/lib/gh-cc-id-config.sh"
# shellcheck source=../lib/gh-cc-id-grant.sh
. "$root/lib/gh-cc-id-grant.sh"

# HOPS counts the symlinks resolve has followed, so a loop of them ends.
HOPS=0

# resolve <path> -- print the path, taken against the hook's working
# directory when it is relative and not empty, with every symlink in it
# resolved, and each empty, . and .. component taken away; a component that
# does not exist is kept as written. The empty path is /, as the walk up from
# an absolute path reaches it.
resolve() {
  local p=$1 parent base link
  case "$p" in
    /* | '') ;;
    *) p=$PWD/$p ;;
  esac
  p=${p%/}
  case "$p" in
    '') printf '/\n' && return 0 ;;
  esac
  parent=$(resolve "${p%/*}")
  base=${p##*/}
  case "$base" in
    '' | .)
      printf '%s\n' "$parent"
      return 0
      ;;
    ..)
      parent=${parent%/*}
      printf '%s\n' "${parent:-/}"
      return 0
      ;;
  esac
  p=${parent%/}/$base
  if [ -L "$p" ] && [ "$HOPS" -lt 40 ]; then
    HOPS=$((HOPS + 1))
    link=$(readlink -- "$p")
    case "$link" in
      /*) ;;
      *) link=${parent%/}/$link ;;
    esac
    resolve "$link"
    return 0
  fi
  printf '%s\n' "$p"
}

# deny <reason> -- print the decision that blocks the call, with <reason>,
# and exit 0.
deny() {
  REASON="$PROG: $1" yq -n -o=json -I=0 \
    '{"hookSpecificOutput": {"hookEventName": "PreToolUse", "permissionDecision": "deny", "permissionDecisionReason": strenv(REASON)}}'
  exit 0
}

read_event
(need_yq) 2>/dev/null || exit 0
tool=$(event '.tool_name // ""')
case "$tool" in
  Read | Edit | Write) path=$(event '.tool_input.file_path // ""') ;;
  NotebookEdit) path=$(event '.tool_input.notebook_path // ""') ;;
  Grep) path=$(event '.tool_input.path // ""') ;;
  *) exit 0 ;;
esac
cwd=$(event '.cwd // ""')
case "$cwd" in
  '') cwd=$PWD ;;
  /*) ;;
  *) cwd=$PWD/$cwd ;;
esac
[ -n "$path" ] || [ "$tool" != Grep ] || path=$cwd
[ -n "$path" ] || exit 0
case "$path" in
  /*) ;;
  *) path=$cwd/$path ;;
esac
path=$(resolve "$path")

protected=("$(resolve "$GRANTS")")
while IFS= read -r key; do
  [ -z "$key" ] || protected+=("$(resolve "$key")")
done <<<"$(protected_keys)"

# same <a> <b> -- whether the resolved paths <a> and <b> name one file: they
# are equal, or <a> exists and is the same file as <b>, as two spellings of
# one name are on a case-insensitive file system such as macOS's APFS.
same() {
  [ "$1" = "$2" ] || { [ -e "$1" ] && [ "$1" -ef "$2" ]; }
}

# within <path> <dir> -- whether a directory above the resolved path <path>
# is <dir>, as same reads them. The walk ends at /, which it compares too.
within() {
  local d=$1
  while :; do
    case "$d" in
      /?*) ;;
      *) return 1 ;;
    esac
    d=${d%/*}
    d=${d:-/}
    ! same "$d" "$2" || return 0
  done
}

for p in "${protected[@]}"; do
  same "$path" "$p" && deny "$path is a gh-cc-id protected key or its grants directory"
  within "$path" "$p" && deny "$path is inside the gh-cc-id grants directory"
  [ "$tool" = Grep ] && within "$p" "$path" &&
    deny "$path contains $p, a gh-cc-id protected key or its grants directory"
done
exit 0
