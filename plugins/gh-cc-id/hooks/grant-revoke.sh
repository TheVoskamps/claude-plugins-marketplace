#!/usr/bin/env bash
#
# grant-revoke.sh -- hook on PostToolUse and PostToolUseFailure for Bash,
# and on SubagentStop and SessionEnd: revoke the token of, and delete, each
# grant that one of these holds for:
#   - the event is a PostToolUse or PostToolUseFailure carrying the grant's
#     tool-use-id, and the grant's call does not run its command in the
#     background, since that call's PostToolUse comes as the command starts;
#   - the event is a SubagentStop carrying the grant's agent-id;
#   - the event is a SessionEnd, and the hook's parent claude process is the
#     grant's;
#   - the grant is marked ended, or its claude process no longer exists,
#     whatever the event and whichever session the hook runs in.
# It revokes as well the token in a temporary grant file whose grant-write.sh
# process no longer exists, as sweep in lib/gh-cc-id-grant.sh reads one.
# A grant is deleted once GitHub has revoked its token or answers that the
# token is no longer valid; on any other failure the failure is on stderr,
# and the grant stays, marked ended, for a later run to revoke. Runs under
# the bash 3.2 macOS ships. Prints nothing on stdout and exits 0.

set -uo pipefail

readonly PROG=grant-revoke.sh

root=$(dirname "${BASH_SOURCE[0]}")/..
# shellcheck source=../lib/gh-cc-id-common.sh
. "$root/lib/gh-cc-id-common.sh"
# shellcheck source=../lib/gh-cc-id-grant.sh
. "$root/lib/gh-cc-id-grant.sh"

read_event
(need_yq) 2>/dev/null || exit 0
[ -d "$GRANTS" ] || exit 0
sweep "$(event '.hook_event_name // ""')" "$(event '.tool_use_id // ""')" "$(event '.agent_id // ""')" >/dev/null
exit 0
