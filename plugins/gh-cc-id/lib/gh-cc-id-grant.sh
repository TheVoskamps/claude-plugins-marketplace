# shellcheck shell=bash
#
# gh-cc-id-grant.sh -- grants, and what the grant hooks share: reading a hook
# event, finding the pull requests a Bash command names, and revoking
# grants. Sourced after gh-cc-id-common.sh, never run. Runs under the bash
# 3.2 macOS ships, and needs mikefarah yq v4 or higher on PATH, github-ref
# there by the time command_prs is called, and curl by the time a grant is
# revoked.
#
# A grant is a file of mode 600 in GRANTS, named by letters and digits: a
# YAML map of the pull request's host, owner, repo and number, the role, the
# token, claude-pid, the process ID of the session's claude process,
# agent-id and tool-use-id, those of the event it was written for,
# background, which is true when that call runs its command in the
# background, and ended, which is true once a revoke of its token has failed.
#
# grant-write.sh writes a grant to a temporary file in GRANTS named
# .grant.<the hook's process ID>.<random letters and digits>, and renames it
# into place.

# GRANTS is the directory grants are kept in.
GRANTS=${XDG_STATE_HOME:-$HOME/.local/state}/gh-cc-id/grants

# read_grant <name> -- set G_HOST, G_OWNER, G_REPO, G_NUMBER, G_ROLE,
# G_TOKEN, G_PID, G_BACKGROUND and G_ENDED, each of the last two true or
# false, from the grant <name>, and G_AGENT and G_TOOL_USE, empty when it has
# none; return 1 when <name> is not letters and digits, or when read_grant_file
# returns 1 for its file.
read_grant() {
  case "$1" in '' | *[!$LETTERS$DIGITS]*) return 1 ;; esac
  read_grant_file "$GRANTS/$1"
}

# read_grant_file <file> -- read_grant for the file <file>, whatever its
# name; return 1 when it is not a regular file holding a grant: a YAML map
# whose host, owner, repo, role and token are set, token holding only the
# characters an installation token does, and whose number and claude-pid are
# integers above zero.
read_grant_file() {
  local file=$1 out
  [ -f "$file" ] && [ ! -L "$file" ] || return 1
  out=$(yq '([.host, .owner, .repo, .number, .role, .token, .["claude-pid"], .["agent-id"], .["tool-use-id"]] |
    map(. // "" | tostring | sub("\n"; " "))) + [.background == true | tostring, .ended == true | tostring] |
    join("\n")' "$file" 2>/dev/null) || return 1
  {
    IFS= read -r G_HOST
    IFS= read -r G_OWNER
    IFS= read -r G_REPO
    IFS= read -r G_NUMBER
    IFS= read -r G_ROLE
    IFS= read -r G_TOKEN
    IFS= read -r G_PID
    IFS= read -r G_AGENT
    IFS= read -r G_TOOL_USE
    IFS= read -r G_BACKGROUND
    IFS= read -r G_ENDED
  } <<<"$out" || return 1
  [ -n "$G_HOST" ] && [ -n "$G_OWNER" ] && [ -n "$G_REPO" ] && [ -n "$G_ROLE" ] && [ -n "$G_TOKEN" ] || return 1
  case "$G_TOKEN" in *[!${LETTERS}${DIGITS}_]*) return 1 ;; esac
  case "$G_NUMBER" in '' | 0* | *[!$DIGITS]*) return 1 ;; esac
  case "$G_PID" in '' | 0* | *[!$DIGITS]*) return 1 ;; esac
  case "$G_ENDED" in true | false) ;; *) return 1 ;; esac
}

# read_event -- read the hook event on stdin into EVENT.
read_event() {
  EVENT=$(cat)
}

# event <expression> -- the expression's value over the hook event in EVENT.
event() {
  printf '%s' "$EVENT" | json "$1"
}

# command_words -- print each word of the shell command on stdin on a line of
# its own, with its quoting removed. A word holding a newline is left out,
# and so is a comment.
command_words() {
  awk '
    function flush() {
      if (word != "" && word !~ /\n/) print word
      word = ""
      open = 0
    }
    { text = text $0 "\n" }
    END {
      n = length(text)
      for (i = 1; i <= n; i++) {
        c = substr(text, i, 1)
        if (quote == "\047") {
          if (c == quote) quote = ""; else word = word c
        } else if (quote == "\"") {
          if (c == quote) quote = ""
          else if (c == "\\" && index("\"\\$`\n", substr(text, i + 1, 1))) {
            i++
            if (substr(text, i, 1) != "\n") word = word substr(text, i, 1)
          } else word = word c
        } else if (c == "\047" || c == "\"") {
          quote = c
          open = 1
        } else if (c == "\\") {
          i++
          if (substr(text, i, 1) != "\n") {
            word = word substr(text, i, 1)
            open = 1
          }
        } else if (index(" \t\n;&|()<>`", c)) flush()
        else if (c == "#" && !open) {
          while (i < n && substr(text, i + 1, 1) != "\n") i++
        } else {
          word = word c
          open = 1
        }
      }
      flush()
    }'
}

# ref_words -- print each word of the command on stdin that can be a
# pull-request reference naming its host, owner, repository and number: a
# URL, or <host>/<owner>/<repo>#<n>. It needs no github-ref.
ref_words() {
  local word
  command_words | while IFS= read -r word; do
    case "$word" in
      https://* | http://*) ;;
      *'#'*)
        case "${word%'#'*}" in
          */*/*/*) continue ;;
          ?*/?*/?*) ;;
          *) continue ;;
        esac
        ;;
      *) continue ;;
    esac
    printf '%s\n' "$word"
  done
}

# command_prs -- print host|owner|repo|number for each word of the command on
# stdin that is a pull-request reference naming all four, in the order the
# words come. A shorter reference is never handed to github-ref, which would
# fill it from the checkout through gh. A word github-ref refuses, exit 2, is
# no reference; on any other failure of github-ref it prints nothing on
# stdout and returns 1, with github-ref's stderr and a line naming the word
# on stderr.
command_prs() {
  local word ref host owner repo number rc out=''
  ref_words | {
    while IFS= read -r word; do
      # A reference naming every part makes github-ref call nothing, so it
      # writes to stderr only when it fails other than by refusing, and then
      # nothing to stdout: one capture holds either its line or its error.
      rc=0
      ref=$(github-ref item --type pr -- "$word" </dev/null 2>&1) || rc=$?
      case "$rc" in
        0) ;;
        2) continue ;;
        *)
          [ -z "$ref" ] || printf '%s\n' "$ref" >&2
          printf '%s: github-ref item failed (exit %s) on %s\n' "$PROG" "$rc" "$word" >&2
          return 1
          ;;
      esac
      IFS='|' read -r host owner repo number _ <<<"$ref"
      case "$number" in
        '' | 0* | *[!$DIGITS]*) ;;
        *) out="$out$host|$owner|$repo|$number"$'\n' ;;
      esac
    done
    printf '%s' "$out"
  }
}

# revoke <name> -- revoke the token of the grant <name> and delete it once
# GitHub has revoked the token or answers that it is no longer valid. On any
# other failure say so on stderr and leave the grant, marked ended, for a
# later run to try again. A file that holds no grant is deleted, since it
# holds no token to revoke.
revoke() {
  revoke_file "$GRANTS/$1"
}

# revoke_file <file> -- revoke for the file <file>, whatever its name, as
# read_grant_file reads it.
revoke_file() {
  local file=$1
  if ! read_grant_file "$file"; then
    rm -f "$file"
    return 0
  fi
  if revoke_token "$G_HOST" "$G_TOKEN"; then
    rm -f "$file"
    return 0
  fi
  printf '%s: could not revoke the token of the grant %s; it stays, marked ended, for the next hook run to revoke\n' \
    "$PROG" "$file" >&2
  [ "$G_ENDED" = true ] || (
    umask 077
    yq -i '.ended = true' "$file"
  ) 2>/dev/null
}

# revoke_token <host> <token> -- revoke the installation token <token> on
# <host>, as grant_host prints it, so a host written in another case or with
# a www. reaches its API; return 0 once GitHub has revoked it or answers that
# it is no longer valid, and otherwise say why on stderr and return 1.
revoke_token() {
  local answer
  # The call runs in a subshell, since api_base and api_call exit on a
  # failure; the token is the bearer, and travels on curl's stdin. Bash 3.2
  # cannot parse a case inside a command substitution, hence the test.
  answer=$(
    api_base "$(grant_host "$1")"
    need curl
    JWT=$2 api_call DELETE /installation/token
    [ "$STATUS" = 204 ] || [ "$STATUS" = 401 ] ||
      printf '%s: %s\n' "$PROG" "$(api_failure "DELETE /installation/token")" >&2
    printf '%s' "$STATUS"
  )
  case "$answer" in
    204 | 401) return 0 ;;
  esac
  return 1
}

# sweep <event> <tool-use-id> <agent-id> -- revoke each grant that is marked
# ended, whose claude process no longer exists, or that the hook event
# <event> ends: a PostToolUse or PostToolUseFailure carrying the grant's
# tool-use-id, unless the grant is for a call run in the background, whose
# PostToolUse comes as the command starts; a SubagentStop carrying its
# agent-id; or a SessionEnd whose hook's parent process is the grant's claude
# process. A temporary file grant-write.sh writes a grant to is revoked as a
# grant, or deleted when it holds none yet, once the process its name holds
# no longer exists; one with any other name beginning with . is left. Any other
# regular file in GRANTS that holds no grant is deleted, as revoke deletes
# one. A dangling symlink is skipped, and a directory survives revoke's rm -f.
sweep() {
  local file name ends writer
  [ -d "$GRANTS" ] || return 0
  for file in "$GRANTS"/.grant.*; do
    [ -f "$file" ] && [ ! -L "$file" ] || continue
    writer=${file##*/.grant.}
    writer=${writer%%.*}
    case "$writer" in '' | 0* | *[!$DIGITS]*) continue ;; esac
    kill -0 "$writer" 2>/dev/null || revoke_file "$file"
  done
  for file in "$GRANTS"/*; do
    [ -e "$file" ] || continue
    name=${file##*/}
    if read_grant "$name"; then
      ends=
      case "$1" in
        PostToolUse | PostToolUseFailure)
          [ "$G_BACKGROUND" = true ] || [ -z "$2" ] || [ "$G_TOOL_USE" != "$2" ] || ends=1
          ;;
        SubagentStop) [ -z "$3" ] || [ "$G_AGENT" != "$3" ] || ends=1 ;;
        SessionEnd) [ "$G_PID" != "$PPID" ] || ends=1 ;;
      esac
      [ "$G_ENDED" = true ] || ! kill -0 "$G_PID" 2>/dev/null || [ -n "$ends" ] || continue
    fi
    revoke "$name"
  done
}
