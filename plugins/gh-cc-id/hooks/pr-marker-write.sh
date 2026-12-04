#!/usr/bin/env bash
#
# pr-marker-write.sh -- PreToolUse hook on Bash: when the event's agent is a
# key of the config's agent-roles, write a marker giving that agent's role to
# each pull request a word of its command names by host, owner, repository
# and number. A marker expires 10 minutes after it is written; its path and
# format are the ones gh-cc-id-app-token-mint describes. Runs under the bash
# 3.2 macOS ships.
#
# Prints nothing on stdout and exits 0 for every event, so it takes no part
# in whether the command runs. For an agent's command, it writes no marker
# and says why on stderr when github-ref is missing, and, where the command
# names a pull request, when the config is absent or invalid. With yq absent
# it cannot read the event's agent, so it writes no marker and says nothing.

set -uo pipefail

readonly PROG=pr-marker-write.sh

root=$(dirname "${BASH_SOURCE[0]}")/..

# write_markers -- write the event's markers. Any die in it ends the subshell
# it is run in, and so does an unset variable the libraries it sources
# expand, such as HOME.
write_markers() {
  local prs pr role marker dir tmp
  # shellcheck source=../lib/gh-cc-id-common.sh
  . "$root/lib/gh-cc-id-common.sh"
  # shellcheck source=../lib/gh-cc-id-config.sh
  . "$root/lib/gh-cc-id-config.sh"
  # shellcheck source=../lib/gh-cc-id-marker.sh
  . "$root/lib/gh-cc-id-marker.sh"
  read_event || return 0
  find_github_ref "$root" || die 1 "github-ref is not on PATH; enable the github-tools plugin"
  prs=$(event '.tool_input.command // ""' | command_prs)
  [ -n "$prs" ] || return 0
  need_yq
  read_config
  [ "$(A=$AGENT query '.["agent-roles"] | has(strenv(A))')" = true ] || return 0
  role=$(A=$AGENT query '.["agent-roles"][strenv(A)]')
  umask 077
  while IFS= read -r pr; do
    marker=$(marker_path "$pr")
    dir=${marker%/*}
    # Written to a temporary file and renamed, so the mint command never
    # reads a partial marker.
    if ! { mkdir -p "$dir" &&
      tmp=$(mktemp "$dir/.marker.XXXXXX") &&
      printf 'role: %s\nexpires-at: %s\n' "$role" $(($(date +%s) + 600)) >"$tmp" &&
      mv -f "$tmp" "$marker"; }; then
      die 1 "could not write the marker $marker"
    fi
  done <<<"$prs"
}

(write_markers) >/dev/null
exit 0
