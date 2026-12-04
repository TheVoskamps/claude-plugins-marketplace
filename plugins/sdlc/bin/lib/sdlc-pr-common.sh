# shellcheck shell=bash
#
# sdlc-pr-common.sh -- sourced by the sdlc scripts that read a PR's
# reviews and comments, by sdlc-pr-post-theorem-records, which posts the
# review detail, by sdlc-agent-result-persist, which writes the
# review-round marker and keeps the independent-review marker out of the
# review it renders, by sdlc-decision, which puts a decision to the
# human, and by sdlc-final-review-persist, which stores the independent
# passes. It spells the markers sdlc writes, parses the
# PR or issue reference those scripts take, makes the one `gh` read
# they share, and holds the failure exits, so a marker, a reference and
# an exit status mean the same thing in every one of them. It also
# holds the state root's repository layout, which sdlc-agent-result-persist,
# sdlc-decision and sdlc-final-review-persist write under.
# sdlc-agent-result-persist takes only those two markers and the layout: its
# own ERR trap replaces this file's. Runs under the bash 3.2 macOS ships.
#
# Exit statuses, shared by the scripts that report through it:
#   0  the script did what it says
#   1  a command the script ran failed; the tool's own stderr is passed
#      through above the script's line
#   2  a usage error; nothing was read
#   3  the script's own negative outcome, which its contract names
# sdlc-pr-post-theorem-records shares 0 and 2, widens 1 to any
# unexpected failure, including ones no command reported, and names its
# own exits from 3 on, in its header. A script that calls a layout
# function below also exits 1, on that function's message alone, when the
# function returns 1, and when it returns 3 unless the script refuses that
# case by a status of its own.

SP_PROGRAM=${0##*/}

# The first line of a brief to issue-fixer.
SP_FIXER_BRIEF_MARKER='<!-- sdlc:fixer-brief -->'
# The first line of one chunk of the review detail pr-finalizer posts,
# <!-- sdlc:theorem-records <first>-<last> <i>/<N> -->, as a jq regex
# capturing the chain's rounds as `first` and `last`, the chunk's
# position as `i` and the chain's total as `n`. It also matches the old
# form, <!-- sdlc:theorem-records <i>/<N> -->, capturing `first` and
# `last` as null.
SP_RECORDS_MARKER_RE='^<!-- sdlc:theorem-records (?:(?<first>[0-9]+)-(?<last>[0-9]+) )?(?<i>[0-9]+)/(?<n>[0-9]+) -->$'

# sp_records_marker <first> <last> <i> <N> -- print the marker for chunk
# <i> of <N> of a chain holding rounds <first> to <last>, without a
# newline, for the script that writes it.
sp_records_marker() {
  printf '<!-- sdlc:theorem-records %s-%s %s/%s -->' "$1" "$2" "$3" "$4"
}

# A line of the body sdlc-agent-result-persist --mode summary renders for
# a pipeline review, <!-- sdlc:review-round <n> -->, naming the round the
# review posts, as a jq regex capturing the round as `n`. It need not be
# the body's first line: pr-review-submit puts a verdict line above it.
SP_REVIEW_ROUND_MARKER_RE='^<!-- sdlc:review-round (?<n>[0-9]+) -->$'

# sp_review_round_marker <n> -- print the same marker for round <n>,
# without a newline, for the script that writes it.
sp_review_round_marker() {
  printf '<!-- sdlc:review-round %s -->' "$1"
}

# A line of the body skill-pr-reviewer posts for one reviewer of an
# independent pass, <!-- sdlc:independent-review <k> <position>:<entry> -->,
# naming the pass and the reviewer, as a jq regex capturing them as
# `pass` and `reviewer`. It is never the body's first line: the body
# opens with the reviewer's PASS or FAIL line, and pr-review-submit puts
# its own verdict line above that.
SP_INDEPENDENT_REVIEW_MARKER_RE='^<!-- sdlc:independent-review (?<pass>[0-9]+) (?<reviewer>[0-9]+:[^ ]+) -->$'

# A line of a PR comment marking a CHANGES_REQUESTED review handled once
# each of its requests is fixed or ruled on,
# <!-- sdlc:requested-changes <review url> -->, as a jq regex capturing
# the review's URL as `url`.
SP_REQUESTED_CHANGES_MARKER_RE='^<!-- sdlc:requested-changes (?<url>[^ ]+) -->$'

# sp_fail <status> <message> -- print <message>, prefixed with the
# script's name, and exit with <status>.
sp_fail() {
  printf '%s: %s\n' "$SP_PROGRAM" "$2" >&2
  exit "$1"
}

# sp_usage_error <message> -- the exit-2 failure. When the script
# defines a `usage` function, its synopsis follows the message.
sp_usage_error() {
  printf '%s: %s\n' "$SP_PROGRAM" "$1" >&2
  if command -v usage >/dev/null 2>&1; then
    usage >&2
  fi
  exit 2
}

# A command that fails where the script does not handle it exits 1
# naming the command, never with the tool's own status. `set -E` carries
# the trap into functions and command substitutions; a substitution whose
# failure the script handles ends in `|| exit` inside it, so the trap
# stays quiet in the substitution's own shell.
set -E
trap 'sp_fail 1 "\`$BASH_COMMAND\` failed (exit $?)"' ERR

# sp_parse_pr <ref> [issue] -- parse a PR reference, or an issue
# reference when the second argument is `issue`, in any form
# `github-ref item` accepts for that type, setting SP_REF to the canonical
# <host>/<owner>/<repo>#<n>, SP_REPO to <host>/<owner>/<repo> and SP_PR to
# <n>. github-ref, which the github-tools plugin puts on PATH, parses it,
# checks each part and takes a part the reference leaves out from the
# checkout's origin repository, so a short form and its full form set the
# same values. A reference it refuses is a usage error, and one whose
# missing parts the checkout cannot supply exits 1.
sp_parse_pr() {
  local type=${2:-pr} line rc=0 host owner repo n
  line=$(github-ref item --type "$type" -- "$1" || exit) || rc=$?
  case "$rc" in
    0) ;;
    2) sp_err_not_ref "$1" "$type" ;;
    3) sp_fail 1 "\`$1\` leaves out its repository, and the checkout's origin resolves to none" ;;
    *) sp_fail 1 "github-ref item failed (exit $rc); sdlc needs the github-tools plugin enabled" ;;
  esac
  IFS='|' read -r host owner repo n _ <<<"$line"
  SP_REF=$host/$owner/$repo#$n
  SP_REPO=$host/$owner/$repo
  SP_PR=$n
}

# sp_err_not_ref <ref> <type> -- the usage error for a reference
# sp_parse_pr refuses.
sp_err_not_ref() {
  local what="a PR" url=pull
  [ "$2" = pr ] || what="an issue" url=issues
  sp_usage_error "\`$1\` is not $what reference. Pass <n>, #<n>, <repo>#<n>, <owner>/<repo>#<n>, <host>/<owner>/<repo>#<n> or https://<host>/<owner>/<repo>/$url/<n>."
}

# The state root's repository layout. A repository's state directory is
# <host>/<owner>/<repo> under the state root, and carries repo.yml naming
# the repository it holds, so a reader identifies the directory from the
# file rather than from its path. Each layout function that can fail,
# sp_write_repo_yml and sp_migrate_old_layout, prints its message,
# prefixed with the script's name, and returns 1, for the caller to exit
# with its own failure status; sp_migrate_old_layout returns 3 instead
# when it finds state at both paths, for a caller that refuses that case
# by a status of its own.

# sp_state_error <message> -- print a layout function's failure message.
sp_state_error() {
  printf '%s: %s\n' "$SP_PROGRAM" "$1" >&2
}

# sp_is_old_layout <dir> -- whether a directory two levels below the
# state root is a repository's state from before the host was part of
# the path. Such a directory is <owner>/<repo> by position, carries no
# repo.yml, and holds its pr<n> directories directly. A <host>/<owner>
# directory of the current layout sits at the same depth and holds
# repositories, so it is never old, with or without a repo.yml beneath it.
sp_is_old_layout() {
  local found
  [ -d "$1" ] || return 1
  [ -e "$1/repo.yml" ] && return 1
  for found in "$1"/*/repo.yml; do
    [ -e "$found" ] && return 1
  done
  for found in "$1"/pr*; do
    case "${found##*/}" in
      pr | pr*[!0-9]*) continue ;;
    esac
    [ -d "$found" ] && return 0
  done
  return 1
}

# sp_write_repo_yml <repo-dir> <host> <owner> <repo> -- write repo.yml
# into a repository's state directory that lacks one.
sp_write_repo_yml() {
  [ -e "$1/repo.yml" ] && return 0
  if printf 'schema-version: 1\nhost: %s\nowner: %s\nrepo: %s\n' "$2" "$3" "$4" >"$1/repo.yml.partial-$$" &&
    mv -- "$1/repo.yml.partial-$$" "$1/repo.yml"; then
    return 0
  fi
  sp_state_error "could not write $1/repo.yml"
  return 1
}

# sp_migrate_old_layout <state-root> <host> <owner> <repo> -- move state
# written before the host was part of the path, at <owner>/<repo> under
# the state root, to the repository's directory, and write its repo.yml.
# Each script that writes under the state root runs it before it creates
# the repository's directory, so no script splits a repository's state
# across both paths.
sp_migrate_old_layout() {
  local old="$1/$3/$4" new="$1/$2/$3/$4"
  sp_is_old_layout "$old" || return 0
  if [ -e "$new" ]; then
    sp_state_error "state for $2/$3/$4 is at both $old and $new; move one aside before running again"
    return 3
  fi
  if ! mkdir -p -- "${new%/*}"; then
    sp_state_error "could not create ${new%/*}"
    return 1
  fi
  if ! mv -- "$old" "$new"; then
    # A failed move removes <host>/<owner> and then <host> when each is
    # empty; one that rmdir fails to remove is reported and left in place.
    sp_remove_if_empty "${new%/*}"
    sp_remove_if_empty "$1/$2"
    sp_state_error "could not move state for $2/$3/$4 from $old to $new"
    return 1
  fi
  sp_remove_if_empty "$1/$3"
  sp_write_repo_yml "$new" "$2" "$3" "$4"
}

# sp_remove_if_empty <dir> -- remove <dir> when it holds nothing, leaving
# a directory that holds anything in place. A failure to remove an empty
# one is reported and leaves it in place too: an empty directory there is
# never read as state, so the caller's own work stands.
sp_remove_if_empty() {
  local entry
  [ -d "$1" ] || return 0
  for entry in "$1"/* "$1"/.[!.]* "$1"/..?*; do
    if [ -e "$entry" ] || [ -L "$entry" ]; then
      return 0
    fi
  done
  if ! rmdir -- "$1"; then
    sp_state_error "could not remove the empty directory $1; it is left in place"
  fi
  return 0
}

# sp_pr_view <fields> -- the PR's JSON for those `gh pr view --json`
# fields, which for reviews and comments gh pages to the end. Call it as
# `json=$(sp_pr_view ...) || exit $?`, since an exit inside a command
# substitution leaves only its own shell.
sp_pr_view() {
  local rc=0
  gh pr view "$SP_PR" --repo "$SP_REPO" --json "$1" || rc=$?
  [ "$rc" -eq 0 ] || sp_fail 1 "gh pr view of $SP_REF failed (exit $rc)"
}

# sp_jq_prelude -- print the text a jq filter over PR comments or reviews
# starts with. It defines `first_line`, a comment body's first line
# without the trailing carriage return a body posted from GitHub's web
# form carries, and `body_lines`, a body's lines each without it, and
# binds the markers above as $brief, $records, $review_round,
# $independent_review and $requested_changes. Over a
# review it defines `review_round`, the highest round the
# review's stamp lines name, or null when it carries none,
# `independent_pass_review`, whether a line of the review's body is the
# independent-review marker, and `pipeline_review`, whether the review is
# one a review round posted: one that is no independent-pass review and
# is stamped or, from before the stamp existed, whose body has both a
# `## Verdicts` line and a `## Review method` line. A marker line rules a
# review out of `pipeline_review` whatever else
# it holds, since an independent pass's review can carry a stamp line or
# both headings in the detail it transcribes. Call it as
# `jq "$(sp_jq_prelude)"'<filter>'`.
sp_jq_prelude() {
  printf '%s' 'def first_line: (split("\n") | .[0] // "") | rtrimstr("\r"); '
  printf '%s' 'def body_lines: (.body // "") | split("\n") | map(rtrimstr("\r")); '
  sp_jq_string "$SP_FIXER_BRIEF_MARKER"
  printf '%s' " as \$brief | "
  sp_jq_string "$SP_RECORDS_MARKER_RE"
  printf '%s' " as \$records | "
  sp_jq_string "$SP_REVIEW_ROUND_MARKER_RE"
  printf '%s' " as \$review_round | "
  sp_jq_string "$SP_INDEPENDENT_REVIEW_MARKER_RE"
  printf '%s' " as \$independent_review | "
  sp_jq_string "$SP_REQUESTED_CHANGES_MARKER_RE"
  printf '%s' " as \$requested_changes | "
  printf '%s' "def review_round: [body_lines[] | capture(\$review_round).n | tonumber] | max; "
  printf '%s' "def independent_pass_review: body_lines | any(.[]; test(\$independent_review)); "
  printf '%s' "def pipeline_review: (independent_pass_review | not)"
  printf '%s' ' and (review_round != null'
  printf '%s' ' or (body_lines | index(["## Verdicts"]) != null and index(["## Review method"]) != null)); '
}

# sp_jq_string <text> -- print <text> as a jq string literal.
sp_jq_string() {
  local s=${1//\\/\\\\}
  printf '"%s"' "${s//\"/\\\"}"
}
