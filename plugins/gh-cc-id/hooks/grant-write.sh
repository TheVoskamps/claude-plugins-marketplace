#!/usr/bin/env bash
#
# grant-write.sh -- PreToolUse hook on Bash: give a listed agent's command
# its role for the one pull request it names. A listed agent is one whose
# agent_type is a key of the config's agent-roles with a role other than
# default-role. Runs under the bash 3.2 macOS ships.
#
# First, on every run, it starts a detached process that revokes and deletes
# each grant marked ended or whose claude process no longer exists, as sweep
# in lib/gh-cc-id-grant.sh does, saying nothing when a revoke fails; the
# command waits for none of it.
# Then, when GH_CC_ID_SESSION and GH_CC_ID_REAL_GH are set, the event's
# agent is listed, and a word of the command is a pull-request reference
# naming its host, owner, repository and number, it runs
# gh-cc-id-app-token-mint --role <the agent's role> for the
# first such reference's repository:
#   - exit 0: it writes a grant and returns the command rewritten to run with
#     GH_CC_ID_GRANT set to the grant's name, and no permission decision;
#     when the grant or the rewritten command cannot be made, it revokes the
#     token, leaves no grant and denies the command, and when the rewritten
#     command cannot be printed, or a signal stops the hook before it is, it
#     revokes the token and leaves no grant. When the mint command prints
#     something other than a token, it revokes each word of it shaped like
#     one and denies the command;
#   - exit 3: it writes no grant and returns nothing;
#   - any other exit: it denies the command, with the mint command's stderr
#     as the reason.
# A grant, as lib/gh-cc-id-grant.sh describes one, gets a random name, the
# hook's parent process as its claude process, the event's agent_id and
# tool_use_id, and whether the call runs in the background, its
# tool_input.run_in_background.
#
# For every other event it writes no grant, prints nothing and exits 0, and
# so it does when the config is absent or invalid, or a tool it needs other
# than github-ref is missing. When find_github_ref finds no github-ref, it
# denies a listed agent's command that has a word github-ref would have to
# read, a URL or <host>/<owner>/<repo>#<n>, saying so; it cannot check the
# config then, so it reads the agent's role from it unchecked. When
# github-ref fails other than by refusing, on a word of the
# command or a key of the config, it denies the command with github-ref's
# error as the reason. The token appears in the grant alone.

set -uo pipefail

# The hook speaks on stdout alone: a denial carries its reason there, a
# failed revoke of the token of a grant it could not write included, and any
# other failure leaves no grant and prints nothing.
exec 2>/dev/null

readonly PROG=grant-write.sh

root=$(dirname "${BASH_SOURCE[0]}")/..
# shellcheck source=../lib/gh-cc-id-common.sh
. "$root/lib/gh-cc-id-common.sh"
# shellcheck source=../lib/gh-cc-id-config.sh
. "$root/lib/gh-cc-id-config.sh"
# shellcheck source=../lib/gh-cc-id-grant.sh
. "$root/lib/gh-cc-id-grant.sh"

# deny <reason> -- print the decision that blocks the command, with <reason>.
deny() {
  REASON=$1 yq -n -o=json -I=0 \
    '{"hookSpecificOutput": {"hookEventName": "PreToolUse", "permissionDecision": "deny", "permissionDecisionReason": strenv(REASON)}}'
}

# is_listed -- whether the config's agent-roles gives $agent a role other
# than default-role, and set role to it. It needs no read_config.
is_listed() {
  [ "$(A=$agent query '.["agent-roles"] | has(strenv(A))')" = true ] || return 1
  role=$(A=$agent query '.["agent-roles"][strenv(A)]')
  [ "$role" != "$(query '.["default-role"]')" ]
}

# write_grant <file> -- write the grant to <file>, the token last.
write_grant() {
  H=$host O=$owner R=$repo N=$number RL=$role P=$PPID \
    A=$(event '.agent_id // ""') T=$(event '.tool_use_id // ""') \
    B=$(event '.tool_input.run_in_background == true') yq -n \
    '.host = strenv(H) | .owner = strenv(O) | .repo = strenv(R) | .number = env(N) | .role = strenv(RL) |
      .["claude-pid"] = env(P) | .["agent-id"] = strenv(A) | .["tool-use-id"] = strenv(T) |
      .background = (strenv(B) == "true") | .ended = false' \
    >"$1" &&
    printf 'token: %s\n' "$token" >>"$1"
}

read_event
(need_yq) || exit 0
# The sweep runs detached, so a revoke that cannot reach GitHub holds up no
# Bash call; it has nothing to say, since this hook's stderr goes nowhere.
(sweep PreToolUse '' '' </dev/null >/dev/null 2>&1 &)
[ -n "${GH_CC_ID_SESSION-}" ] && [ -n "${GH_CC_ID_REAL_GH-}" ] || exit 0
agent=$(event '.agent_type // ""')
[ -n "$agent" ] || exit 0
command=$(event '.tool_input.command // ""')
if ! find_github_ref "$root"; then
  is_listed || exit 0
  [ -n "$(printf '%s' "$command" | ref_words)" ] || exit 0
  deny "$PROG: cannot find github-ref, so the command's pull request cannot be read and $agent cannot be given its role $role; install or enable the github-tools plugin; the command was not run"
  exit 0
fi
# command_prs writes to stderr only when it fails, and then nothing to
# stdout, so one capture holds either the references or why it failed.
prs=$(printf '%s' "$command" | command_prs 2>&1) || {
  deny "$prs"
  exit 0
}
pr=${prs%%$'\n'*}
[ -n "$pr" ] || exit 0
IFS='|' read -r host owner repo number <<<"$pr"

rc=0
err=$(read_config 2>&1 >/dev/null) || rc=$?
case "$rc" in
  0) ;;
  4) exit 0 ;;
  *)
    deny "$err"
    exit 0
    ;;
esac
is_listed || exit 0

umask 077
work=$(mktemp -d "${TMPDIR:-/tmp}/grant-write.XXXXXX") || exit 0
trap 'rm -rf "$work"' EXIT

# From the mint's return until the rewritten command is printed, every way
# out but that one revokes the token and leaves no grant: abandon removes the
# temporary file and the grant, whichever exists, and revokes each word of
# what the mint command printed that is shaped like a token, setting revoked
# to say how that went. A signal runs it too, and the print ignores SIGPIPE,
# so a write to a closed stdout fails rather than killing the hook.
tmp='' grant='' token=''
abandon() {
  local word
  [ -z "$tmp" ] || rm -f "$tmp"
  [ -z "$grant" ] || rm -f "$grant"
  revoked='; its token is revoked'
  set -f
  for word in $token; do
    case "$word" in
      *[!${LETTERS}${DIGITS}_]*) ;;
      *) revoke_token "$host" "$word" || revoked='; revoking its token failed too' ;;
    esac
  done
  set +f
}
trap 'abandon; exit 0' HUP INT TERM

token=$("$root/bin/gh-cc-id-app-token-mint" --role "$role" "$host" "$owner" "$repo" </dev/null 2>"$work/err")
case $? in
  0) ;;
  3) exit 0 ;;
  *)
    deny "$(cat "$work/err")"
    exit 0
    ;;
esac

case "$token" in
  '' | *[!${LETTERS}${DIGITS}_]*)
    abandon
    deny "$PROG: gh-cc-id-app-token-mint printed no token for $host/$owner/$repo#$number"
    exit 0
    ;;
esac

# The rewritten command is made before the grant is written, so the grant is
# renamed into place only once all that is left is to print it. The
# temporary file's name carries this hook's process ID, so should the hook be
# killed before the rename, a later sweep revokes the token it holds.
if ! { name=$(openssl rand -hex 16) && [ -n "$name" ] &&
  rewritten=$(printf '%s' "$EVENT" | N=$name yq -p=json -o=json -I=0 \
    '{"hookSpecificOutput": {"hookEventName": "PreToolUse", "updatedInput": (.tool_input | .command = "export GH_CC_ID_GRANT=" + strenv(N) + "\n" + .command)}}') &&
  [ -n "$rewritten" ] && mkdir -p "$GRANTS" && tmp=$(mktemp "$GRANTS/.grant.$$.XXXXXX") &&
  write_grant "$tmp" && grant=$GRANTS/$name && mv -f "$tmp" "$grant"; }; then
  abandon
  deny "$PROG: could not write a grant in $GRANTS for $host/$owner/$repo#$number$revoked"
  exit 0
fi
tmp=''
# The print runs in a subshell: when bash's printf fails to write, it keeps
# what it could not write buffered, and every command substitution after it
# would print that too, abandon's included.
(
  trap '' PIPE
  printf '%s\n' "$rewritten"
) || abandon
trap - HUP INT TERM
