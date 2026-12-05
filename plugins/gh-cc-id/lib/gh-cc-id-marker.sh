# shellcheck shell=bash
#
# gh-cc-id-marker.sh -- what the marker hooks share: reading a Bash tool
# event and finding the pull requests its command names. Sourced after
# gh-cc-id-common.sh, never run. Runs under the bash 3.2 macOS ships, and
# needs mikefarah yq v4 or higher on PATH, and github-ref there by the time
# command_prs is called.

# event <expression> -- the expression's value over the hook event in EVENT.
event() {
  printf '%s' "$EVENT" | json "$1"
}

# read_event -- read the event on stdin into EVENT and the agent's type into
# AGENT; return 1 for an event that names no agent, such as one of the main
# session, and for one yq cannot read.
read_event() {
  EVENT=$(cat)
  case "$EVENT" in
    *'"agent_type"'*) ;;
    *) return 1 ;;
  esac
  AGENT=$(event '.agent_type // ""')
  [ -n "$AGENT" ]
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

# command_prs -- print host|owner|repo|number for each word of the command on
# stdin that is a pull-request reference naming all four. A shorter reference
# is never handed to github-ref, which would fill it from the checkout.
command_prs() {
  local word ref host owner repo number
  command_words | while IFS= read -r word; do
    case "$word" in
      https://*) ;;
      *'#'*)
        case "${word%'#'*}" in
          */*/*/*) continue ;;
          ?*/?*/?*) ;;
          *) continue ;;
        esac
        ;;
      *) continue ;;
    esac
    ref=$(github-ref item --type pr -- "$word" </dev/null) || continue
    IFS='|' read -r host owner repo number _ <<<"$ref"
    # The mint command takes no number with a leading zero.
    case "$number" in
      0*) ;;
      *) printf '%s|%s|%s|%s\n' "$host" "$owner" "$repo" "$number" ;;
    esac
  done
}

# marker_path <host|owner|repo|number> -- print the pull request's marker,
# its host as normal_host prints it, as the gh shim reads a pull-request
# URL's host, and its owner and repository in lower case, as the mint command
# reads them.
marker_path() {
  local host owner repo number
  IFS='|' read -r host owner repo number <<<"$1"
  printf '%s\n' "${XDG_STATE_HOME:-$HOME/.local/state}/gh-cc-id/markers/$(normal_host "$host")/$(lower "$owner/$repo")/pr$number"
}
