#!/usr/bin/env bash
#
# pr-marker-remove.sh -- remove the marker of each pull request a Bash
# command of a listed agent names, once that command has ended. It finds them
# as pr-marker-write.sh does. Runs under the bash 3.2 macOS ships.
#
# A Bash command ends in one of several events, so hooks.json registers this
# on each: PostToolUse when it succeeds, PostToolUseFailure when it fails,
# PermissionDenied when the auto mode classifier denies it, and
# PostToolBatch, once every call of a batch has resolved, since a denial by a
# person, a deny rule or another hook fires none of the others. PostToolBatch
# carries the batch's calls in tool_calls, and the others one in tool_input.
# A command a person cancels can end in none of them, and its marker then
# stays until it expires.
#
# Prints nothing on stdout and exits 0 for every event. The config is not
# validated, so a marker does not outlive its command because the config
# became invalid meanwhile; only an agent the config's agent-roles is known
# to leave out removes nothing.

set -uo pipefail

readonly PROG=pr-marker-remove.sh

root=$(dirname "${BASH_SOURCE[0]}")/..

# remove_markers -- remove the event's markers. Any die in it ends the
# subshell it is run in, and so does an unset variable the libraries it
# sources expand, such as HOME.
remove_markers() {
  local calls n i=0 pr
  # shellcheck source=../lib/gh-cc-id-common.sh
  . "$root/lib/gh-cc-id-common.sh"
  # shellcheck source=../lib/gh-cc-id-config.sh
  . "$root/lib/gh-cc-id-config.sh"
  # shellcheck source=../lib/gh-cc-id-marker.sh
  . "$root/lib/gh-cc-id-marker.sh"
  read_event || return 0
  [ "$(A=$AGENT query '.["agent-roles"] | has(strenv(A))')" != false ] || return 0
  find_github_ref "$root" || die 1 "github-ref is not on PATH; enable the github-tools plugin"
  calls='[.tool_input, (.tool_calls // [] | .[] | select(.tool_name == "Bash") | .tool_input)]'
  n=$(event "$calls | length")
  while [ "$i" -lt "${n:-0}" ]; do
    event "$calls | .[$i].command // \"\"" | command_prs | while IFS= read -r pr; do
      rm -f "$(marker_path "$pr")"
    done
    i=$((i + 1))
  done
}

(remove_markers) >/dev/null
exit 0
