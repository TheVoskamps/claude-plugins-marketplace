# shellcheck shell=bash
# Shared code for the scripts in plugins/issues/bin/: the
# .issues/repo-config.md read and its checks, the calls to github-ref that
# parse every reference, the wrappers every API call goes through, node-ID and
# field/option ID resolution, the GraphQL documents, the set-slot write paths,
# and the canonical error catalogue. Every script sources this file and
# nothing else, so each of these is written exactly once.
#
# Runs under bash 3.2 and depends on nothing beyond gh, jq, curl, the
# github-tools plugin's github-ref and the base userland (awk, grep, sed, tr,
# mktemp): no associative arrays, no ${var,,}, no mapfile.

ISS_PROGRAM=${0##*/}

# The current repository, empty until iss_current_repo or iss_try_current_repo
# resolves it.
ISS_HOST=
ISS_OWNER=
ISS_REPO=

# The minimum repo-config schema-version these scripts read. A newer file is
# read as this version; its additions are ignored.
readonly ISS_REPO_CONFIG_SCHEMA=6
# The minimum user-config schema-version every user-config read accepts.
readonly ISS_USER_CONFIG_SCHEMA=1

# Path separator inside a flattened config key: option names carry dots,
# slashes and spaces, never a unit separator.
readonly ISS_SEP=$'\037'

ISS_NEWLINE='
'

# ---------------------------------------------------------------------------
# Error catalogue. Each function prints one canonical wording and exits.
# ---------------------------------------------------------------------------

iss_die() {
  printf '%s: %s\n' "$ISS_PROGRAM" "$1" >&2
  exit "${2:-1}"
}

iss_usage_die() {
  iss_die "$1" 2
}

iss_err_file_missing() {
  iss_die "This repo has no \`.issues/repo-config.md\`. Run \`/repo-config\` to create one."
}

iss_err_schema_absent() {
  iss_die "${1:-}This repo's \`.issues/repo-config.md\` predates schema versioning. Run \`/repo-config\` to migrate."
}

iss_err_schema_stale() {
  iss_die "${3:-}This repo's \`.issues/repo-config.md\` is at schema-version \`$1\`; this skill requires \`$2\`. Run \`/repo-config\` to migrate."
}

iss_err_frontmatter_incomplete() {
  iss_die "${3:-}This repo's \`.issues/repo-config.md\` is at schema-version \`$1\` but is missing the canonical field \`$2\`. Run \`/repo-config\` to regenerate it."
}

iss_err_invalid_default() {
  # $1 slot, $2 the configured default, $3 what the slot accepts, $4 message prefix
  iss_die "${4:-}This repo's \`.issues/repo-config.md\` sets \`$1\`'s \`default:\` to \`$2\`, which is not $3. Run \`/repo-config\` to fix it."
}

iss_err_invalid_range() {
  # $1 slot, $2 min, $3 max, $4 message prefix
  iss_die "${4:-}This repo's \`.issues/repo-config.md\` sets \`$1\`'s range to \`[$2, $3]\`, which is not an integer range with \`min:\` at most \`max:\`. Run \`/repo-config\` to fix it."
}

iss_err_invalid_link_prefix() {
  # $1 the configured prefix, $2 message prefix
  iss_die "${2:-}This repo's \`.issues/repo-config.md\` sets \`issue-link-prefix\` to \`$1\`, which is neither \`#\`, empty, nor at most 100 letters, digits, \`.\`, \`_\` and \`-\`. Run \`/repo-config\` to fix it."
}

iss_err_jira() {
  iss_die "\`issues: Jira\` is configured, and this script serves only the GitHub backend. Follow the Jira backend path in the skill's SKILL.md instead."
}

iss_err_not_found() {
  # $1 host, $2 owner, $3 repo, $4 number
  iss_die "issue \`#$4\` not found in \`$(iss_repo_name "$1" "$2" "$3")\`"
}

iss_err_repo_not_found() {
  # $1 host, $2 owner, $3 repo
  iss_die "repository \`$2/$3\` not found on \`$1\`"
}

iss_err_no_block() {
  # $1 message prefix
  iss_die "${1:-}no \`github-project:\` block in \`repo-config.md\`; run \`/issues:repo-config\` to add it"
}

iss_err_no_issue_types() {
  # $1 message prefix
  iss_die "${1:-}issue-types map missing from \`github-project:\` in \`repo-config.md\`; run \`/repo-config\` to add it"
}

iss_err_no_status_slot() {
  # $1 the status slot's kind, $2 message prefix
  if [ "$1" = skip ]; then
    iss_die "${2:-}no \`status\` slot in \`github-project:\` in \`repo-config.md\`; run \`/issues:repo-config\` to add it"
  fi
  iss_die "${2:-}the \`status\` slot in \`github-project:\` in \`repo-config.md\` is \`kind: $1\`, and listing a board filters on a \`kind: single-select\` board field; run \`/issues:repo-config\` to reconfigure it"
}

iss_err_no_board() {
  # $1 host, empty for gh's default host, $2 owner, $3 project number
  local where="gh's default host"
  [ -z "$1" ] || where="\`$1\`"
  iss_die "no project \`$3\` under \`$2\` on $where"
}

iss_err_board_no_status() {
  # $1 owner, $2 project number
  iss_die "project \`$2\` of \`$1\` has no single-select field named \`Status\`, and listing a board named by \`--project\` or a URL filters on that field"
}

iss_err_owner_needs_project() {
  # $1 the positional, a bare owner
  iss_die "\`$1\` names no repository here, since there is no current repository, and an owner can hold many boards: name one with \`--project <number|url>\` or \`--view <url>\`" 2
}

iss_err_owner_mismatch() {
  # $1 the URL, $2 the owner it names, $3 the owner the positional names
  iss_die "\`$1\` names the owner \`$2\`, which disagrees with the owner \`$3\` the positional names" 2
}

iss_err_project_mismatch() {
  # $1 the view URL, $2 the project it names, $3 the project --project names
  iss_die "\`$1\` names project \`$2\`, which disagrees with \`--project\` naming project \`$3\`" 2
}

iss_err_view_not_found() {
  # $1 the view as named, $2 the board's view names
  iss_die "no view \`$1\` on the project board. Views: \`$2\`"
}

iss_err_unsortable_field() {
  # $1 view name, $2 field name, $3 its dataType
  iss_die "view \`$1\` sorts by \`$2\`, a \`$3\` field, which this verb cannot order by"
}

iss_err_stale_project() {
  # $1 project ID, $2 host, empty for gh's default host
  local where="gh's default host"
  [ -z "$2" ] || where="\`$2\`"
  iss_die "project \`$1\` did not resolve to a board on $where; the cached ID in \`repo-config.md\` may be stale. Run \`/issues:repo-config\` to refresh it."
}

iss_err_no_target_config() {
  # $1 host, $2 owner, $3 repo
  iss_die "\`$(iss_repo_name "$1" "$2" "$3")\` has no \`.issues/repo-config.md\`, and this verb reads its \`github-project:\` block"
}

iss_err_pull_request() {
  # $1 the pull request, as the operand spelled it or as iss_ref prints it.
  # One exit status whether iss_check_operand_syntax finds the pull request in
  # a URL or iss_try_lookup finds it behind a number.
  iss_die "\`$1\` is a pull request; the issue verbs take issues only"
}

iss_err_type_not_known() {
  iss_die "issue type \`$1\` not in repo's \`github-project.issue-types\`. Known types: \`$2\`"
}

iss_err_not_in_options() {
  iss_die "value \`$1\` is not in \`$2\`'s options. Known options: \`$3\`."
}

iss_err_out_of_range() {
  iss_die "value \`$1\` for \`$2\` is out of range. Expected an integer in \`[$3, $4]\`."
}

iss_err_kind_mismatch() {
  # $1 slot, $2 value, $3 kind, $4 known options
  if [ "$3" = label ]; then
    iss_die "\`/issue-set-$1\` was called with \`$2\`, but this repo's \`$1\` is configured as \`kind: label\`. Use one of: \`$4\`. (Or run \`/repo-config\` to reconfigure.)"
  fi
  iss_die "\`/issue-set-$1\` was called with a number, but this repo's \`$1\` is configured as \`kind: $3\`. Use one of: \`$4\`. (Or run \`/repo-config\` to reconfigure.)"
}

iss_err_stale_project_field() {
  iss_die "project field \`$1\` no longer exists on project \`$2\`; the cached IDs in \`repo-config.md\` may be stale. Run \`/repo-config\` to refresh them."
}

iss_err_stale_issue_field() {
  iss_die "native issue field \`$1\` (\`$2\`) no longer exists on \`$3\`; the cached ID in \`repo-config.md\` may be stale. Run \`/repo-config\` to refresh it."
}

iss_err_cannot_set_issue_field() {
  iss_die "cannot set native issue field \`$1\` on issue \`#$2\`: \`viewerCanSetFields\` is false. You may lack write access, or the native-issue-fields preview may not be enabled for this repository."
}

iss_err_write_not_landed() {
  # $1 what was written, $2 issue reference, $3 expected, $4 what the re-read shows
  iss_die "the write did not land: $1 on issue \`$2\` should read \`$3\`, but a re-read shows \`$4\`"
}

iss_err_missing_scope() {
  # $1 host, $2 scope, $3 gh's error
  iss_die "the gh token for \`$1\` lacks the \`$2\` scope this lookup needs: $3"
}

iss_err_user_config_absent() {
  iss_die "\`$1\` predates user-config schema versioning. Run \`$2\` to migrate."
}

iss_err_user_config_stale() {
  iss_die "\`$1\` is at schema-version \`$3\`; this reader requires \`$ISS_USER_CONFIG_SCHEMA\`. Run \`$2\` to migrate."
}

iss_err_branch_prefix_mode() {
  iss_die "\`.issues/repo-config.md\` sets \`issue-branch-naming-prefix\` to \`$1\`, which is not one of \`none\`, \`initials\` or \`name\`. Run \`/issues:repo-config\` to fix it."
}

iss_err_branch_prefix_unset() {
  iss_die "user-config key \`$1\` is unset in both the repo-level and the user-global user-config. Set it with \`/issues:user-config\` (this repo) or \`/issues:global-user-config\` (this machine)."
}

iss_err_branch_prefix_invalid() {
  # $1 key, $2 the resolved value
  iss_die "user-config key \`$1\` resolves to \`$2\`, which contains \`/\` or whitespace; a branch prefix is a single path component. Set it with \`/issues:user-config\` (this repo) or \`/issues:global-user-config\` (this machine)."
}

# ---------------------------------------------------------------------------
# Small helpers.
# ---------------------------------------------------------------------------

iss_lc() {
  printf '%s' "$1" | tr '[:upper:]' '[:lower:]'
}

# A decimal integer, optionally negative.
iss_is_int() {
  case "$1" in
    '' | *[!0-9-]* | ?*-* | -) return 1 ;;
  esac
  return 0
}

iss_is_digits() {
  case "$1" in
    '' | *[!0-9]*) return 1 ;;
  esac
  return 0
}

# Join the lines on stdin with ", ".
iss_join_lines() {
  awk 'BEGIN { s = "" } { s = (NR == 1 ? $0 : s ", " $0) } END { printf "%s", s }'
}

iss_require_tools() {
  command -v gh >/dev/null 2>&1 || iss_die "\`gh\` is not on PATH"
  command -v jq >/dev/null 2>&1 || iss_die "\`jq\` is not on PATH"
  command -v curl >/dev/null 2>&1 || iss_die "\`curl\` is not on PATH"
}

# ---------------------------------------------------------------------------
# Repo-config read.
#
# iss_parse_config_text <text> [<message-prefix>] parses a repo-config's text
# and sets:
#   ISS_ISSUES, ISS_LINK_PREFIX,      front-matter values
#   ISS_BRANCH_PREFIX_MODE
#   ISS_GP                            the github-project: block flattened to
#                                     one "<path><TAB><value>" line per node,
#                                     path components joined by ISS_SEP
#   ISS_HAS_GP                        1 when the block is present, else 0
# It aborts with the canonical repo-config messages, with the fixed Jira
# message when the tracker is Jira — before any gh call — and on a slot the
# config gets wrong (iss_check_slots).
#
# iss_validate_config_text <text> runs the same checks without the Jira
# refusal, and runs iss_check_slots over a jira: block as well: it is what
# repo-config-write accepts before writing a file, and a Jira config is one it
# writes.
# ---------------------------------------------------------------------------

# iss_frontmatter <text>: print the lines between the opening "---" and the
# next one, skipping blank lines before the opener. Returns non-zero when the
# text opens with anything else or the block never closes.
iss_frontmatter() {
  awk '
    !started { if ($0 ~ /^[ \t]*$/) next; if ($0 == "---") { started = 1; next } exit 2 }
    $0 == "---" { closed = 1; exit 0 }
    { print }
    END { if (!closed) exit 2 }
  ' <<EOF
$1
EOF
}

# iss_body <text>: print everything after the front matter's closing "---".
iss_body() {
  awk '
    !started { if ($0 ~ /^[ \t]*$/) next; if ($0 == "---") { started = 1; next } }
    started == 1 { if ($0 == "---") { started = 2 }; next }
    started == 2 { print }
  ' <<EOF
$1
EOF
}

# iss_flatten_block <block> <body>: flatten a column-0 block of a repo-config
# body -- github-project: or jira: -- with every path rooted at <block>. The
# block starts at a column-0 "<block>:" line and runs to the next column-0
# non-blank line. Mappings nest by indentation; a flow list "[a, b]" or a
# block list of "- a" lines becomes an identity map (a -> a) so every option
# list reads the same way.
iss_flatten_block() {
  awk -v SEP="$ISS_SEP" -v BLK="$1" '
    function trim(s) { sub(/^[ \t]+/, "", s); sub(/[ \t]+$/, "", s); return s }
    function unquote(s) {
      s = trim(s)
      if (s ~ /^".*"$/ || s ~ /^\047.*\047$/) return substr(s, 2, length(s) - 2)
      sub(/[ \t]+#.*$/, "", s)
      return trim(s)
    }
    function path(   p, i) {
      p = BLK
      for (i = 1; i <= sp; i++) p = p SEP skey[i]
      return p
    }
    function emit(p, v) { print p "\t" v }
    function emit_list(p, body,   n, parts, i, item) {
      body = substr(body, 2, length(body) - 2)
      n = split(body, parts, ",")
      for (i = 1; i <= n; i++) {
        item = unquote(parts[i])
        if (item != "") emit(p SEP item, item)
      }
    }
    BEGIN { inblk = 0; sp = 0 }
    $0 ~ "^" BLK ":[ \t]*$" { inblk = 1; sp = 0; print BLK "\t"; next }
    !inblk { next }
    /^[ \t]*$/ { next }
    /^[^ \t]/ { inblk = 0; next }
    /^[ \t]*#/ { next }
    {
      match($0, /^ */); ind = RLENGTH; line = substr($0, ind + 1)
      while (sp > 0 && sind[sp] >= ind) sp--
      if (line ~ /^- /) {
        item = unquote(substr(line, 3))
        emit(path() SEP item, item)
        next
      }
      if (substr(line, 1, 1) == "\"") {
        rest = substr(line, 2); q = index(rest, "\"")
        key = substr(rest, 1, q - 1); rest = substr(rest, q + 1)
        c = index(rest, ":"); rest = substr(rest, c + 1)
      } else {
        c = index(line, ":")
        if (c == 0) next
        key = trim(substr(line, 1, c - 1)); rest = substr(line, c + 1)
      }
      val = trim(rest)
      sp++; skey[sp] = key; sind[sp] = ind
      if (val ~ /^\[.*\]$/) { emit(path(), ""); emit_list(path(), val); next }
      emit(path(), unquote(val))
    }
  ' <<EOF
$2
EOF
}

# iss_fm_get <front-matter> <key>: print a top-level key's value, unquoted,
# with a trailing "# comment" stripped from an unquoted value. Returns 1 when
# the key is absent.
iss_fm_get() {
  awk -v k="$2" '
    {
      c = index($0, ":"); if (c == 0) next
      key = substr($0, 1, c - 1); if (key != k) next
      v = substr($0, c + 1); sub(/^[ \t]+/, "", v); sub(/[ \t]+$/, "", v)
      if (v ~ /^".*"$/ || v ~ /^\047.*\047$/) v = substr(v, 2, length(v) - 2)
      else sub(/[ \t]+#.*$/, "", v)
      print v; found = 1; exit
    }
    END { exit found ? 0 : 1 }
  ' <<EOF
$1
EOF
}

iss_parse_config_text() {
  iss_config_frontmatter "$1" "${2:-}"
  [ "$ISS_ISSUES" != Jira ] || iss_err_jira
  iss_config_github_project "$1" "${2:-}"
}

iss_validate_config_text() {
  iss_config_frontmatter "$1" "${2:-}"
  iss_config_github_project "$1" "${2:-}"
  iss_config_jira "$1" "${2:-}"
}

# iss_config_frontmatter <text> [<message-prefix>]: the schema-version,
# canonical-field and issue-link-prefix checks; sets ISS_ISSUES,
# ISS_LINK_PREFIX and ISS_BRANCH_PREFIX_MODE.
iss_config_frontmatter() {
  local text=$1 prefix=${2:-} fm version field
  if ! fm=$(iss_frontmatter "$text"); then
    iss_err_schema_absent "$prefix"
  fi
  version=$(iss_fm_get "$fm" schema-version) || iss_err_schema_absent "$prefix"
  iss_is_digits "$version" || iss_err_schema_absent "$prefix"
  if [ "$version" -lt "$ISS_REPO_CONFIG_SCHEMA" ]; then
    iss_err_schema_stale "$version" "$ISS_REPO_CONFIG_SCHEMA" "$prefix"
  fi
  for field in source-control issues issue-link-prefix default-issue-source-branch \
    default-pr-target-branch issue-branch-naming-prefix; do
    iss_fm_get "$fm" "$field" >/dev/null || iss_err_frontmatter_incomplete "$version" "$field" "$prefix"
  done
  ISS_ISSUES=$(iss_fm_get "$fm" issues)
  ISS_LINK_PREFIX=$(iss_fm_get "$fm" issue-link-prefix)
  ISS_BRANCH_PREFIX_MODE=$(iss_fm_get "$fm" issue-branch-naming-prefix)
  case "$ISS_ISSUES" in
    GitHub | Jira) ;;
    *) iss_die "${prefix}unsupported \`issues:\` value \`$ISS_ISSUES\` in \`.issues/repo-config.md\`" ;;
  esac
  iss_valid_link_prefix "$ISS_LINK_PREFIX" || iss_err_invalid_link_prefix "$ISS_LINK_PREFIX" "$prefix"
}

# iss_valid_link_prefix <prefix>: whether <prefix> is an issue-link-prefix an
# operand can carry: `#` itself, empty, or a name iss_valid_name accepts. Any
# other could turn a reference issue-create refuses under the default prefix
# into a valid one, and issue-create checks a --parent reference under that
# default before its first gh call, since a target repo's prefix takes a gh
# read. That early check is sound only while no prefix can make a refused
# reference valid, so the charset holds for every repo-config read, the local
# one and a target's alike. Widening it means moving that check after the read.
iss_valid_link_prefix() {
  case "$1" in
    '#' | '') return 0 ;;
  esac
  iss_valid_name "$1"
}

# iss_config_github_project <text> [<message-prefix>]: flatten the
# github-project: block into ISS_GP and ISS_HAS_GP, and check its slots.
iss_config_github_project() {
  ISS_GP=$(iss_flatten_block github-project "$(iss_body "$1")")
  if [ -n "$ISS_GP" ]; then ISS_HAS_GP=1; else ISS_HAS_GP=0; fi
  [ "$ISS_HAS_GP" = 0 ] || iss_check_slots "${2:-}"
}

# iss_config_jira <text> [<message-prefix>]: check the jira: block's slots.
# The accessors read ISS_GP below ISS_CFG_ROOT, so both are shadowed here and
# the github-project: block's flattening survives the call.
iss_config_jira() {
  local ISS_GP ISS_CFG_ROOT=jira
  ISS_GP=$(iss_flatten_block jira "$(iss_body "$1")")
  [ -z "$ISS_GP" ] || iss_check_slots "${2:-}"
}

# iss_check_slots [<message-prefix>]: abort when a kind: number slot's range
# makes no sense, or when a slot's default: is a value the slot itself would
# refuse -- not an integer in min/max for kind: number, not among the options
# for a kind that carries them -- so no script recommends or applies it. A
# slot of kind skip, or of a kind not listed here, is left to the verbs that
# read it.
iss_check_slots() {
  local prefix=${1:-} slot kind value
  while IFS= read -r slot; do
    [ -n "$slot" ] || continue
    value=$(iss_cfg_get fields "$slot" default 2>/dev/null) || value=
    kind=$(iss_slot_kind "$slot")
    case "$kind" in
      number)
        if ! iss_number_check "$slot" "$value" "$prefix" && [ -n "$value" ]; then
          iss_err_invalid_default "$slot" "$value" "an integer in \`[$ISS_NUM_MIN, $ISS_NUM_MAX]\`" "$prefix"
        fi
        ;;
      single-select | label | issue-field | status | custom-field)
        [ -z "$value" ] || iss_resolve_name all "$value" fields "$slot" options >/dev/null ||
          iss_err_invalid_default "$slot" "$value" "one of its options: \`$(iss_slot_options "$slot")\`" "$prefix"
        ;;
    esac
  done <<EOF
$(iss_cfg_children fields)
EOF
}

# iss_number_check <slot> <value> [<message-prefix>]: whether <value> is an
# integer within the kind: number slot's min:/max:, either of which may be
# absent. Aborts, naming the slot, when the bounds themselves make no sense:
# a bound that is not an integer, which test(1) would reject with an error
# that reads as "in range", or min: above max:. Sets ISS_NUM_MIN and
# ISS_NUM_MAX to the bounds as a message prints them, "-inf" and "inf" for an
# absent one.
iss_number_check() {
  local slot=$1 value=$2 min max
  min=$(iss_cfg_get fields "$slot" min 2>/dev/null) || min=
  max=$(iss_cfg_get fields "$slot" max 2>/dev/null) || max=
  ISS_NUM_MIN=${min:--inf}
  ISS_NUM_MAX=${max:-inf}
  if { [ -n "$min" ] && ! iss_is_int "$min"; } ||
    { [ -n "$max" ] && ! iss_is_int "$max"; } ||
    { [ -n "$min" ] && [ -n "$max" ] && [ "$min" -gt "$max" ]; }; then
    iss_err_invalid_range "$slot" "$ISS_NUM_MIN" "$ISS_NUM_MAX" "${3:-}"
  fi
  iss_is_int "$value" || return 1
  [ -z "$min" ] || [ "$value" -ge "$min" ] || return 1
  [ -z "$max" ] || [ "$value" -le "$max" ]
}

# iss_load_config [frontmatter-only]: read the current repo's
# .issues/repo-config.md. With frontmatter-only, only iss_config_frontmatter's
# checks run, so a Jira config is read rather than refused. Its
# issue-link-prefix is also kept in ISS_HERE_LINK_PREFIX, which a later
# iss_load_target_config leaves alone.
iss_load_config() {
  ISS_REPO_ROOT=$(git rev-parse --show-toplevel 2>/dev/null) || iss_die "not inside a git working tree"
  [ -f "$ISS_REPO_ROOT/.issues/repo-config.md" ] || iss_err_file_missing
  if [ "${1:-}" = frontmatter-only ]; then
    iss_config_frontmatter "$(cat "$ISS_REPO_ROOT/.issues/repo-config.md")"
  else
    iss_parse_config_text "$(cat "$ISS_REPO_ROOT/.issues/repo-config.md")"
  fi
  ISS_HERE_LINK_PREFIX=$ISS_LINK_PREFIX
}

# iss_load_target_config <host> <owner> <repo>: read a target repo's
# .issues/repo-config.md from its default branch and parse it as
# iss_parse_config_text does, each message prefixed with the target. Reads
# nothing from the current repo's repo-config. Returns 1 when the target has
# no repo-config, with ISS_HAS_GP=0 so every slot reads as unconfigured.
iss_load_target_config() {
  local errf content text err name
  iss_require_tools
  name=$(iss_repo_name "$1" "$2" "$3")
  errf=$(mktemp "${TMPDIR:-/tmp}/$ISS_PROGRAM.XXXXXX")
  if content=$(iss_rest "$1" "repos/$2/$3/contents/.issues/repo-config.md" --jq .content 2>"$errf"); then
    rm -f "$errf"
    text=$(printf '%s' "$content" | tr -d '\n' | base64 --decode) ||
      iss_die "could not decode \`$name\`'s \`.issues/repo-config.md\`"
    iss_parse_config_text "$text" "target repo \`$name\`: "
  elif grep -q 'HTTP 404' "$errf"; then
    rm -f "$errf"
    ISS_HAS_GP=0
    ISS_GP=
    ISS_LINK_PREFIX='#'
    return 1
  else
    err=$(cat "$errf")
    rm -f "$errf"
    iss_die "could not read \`$name\`'s \`.issues/repo-config.md\`: $err"
  fi
}

# ---------------------------------------------------------------------------
# Repositories. A repository is a host, an owner and a name, and every gh
# call that names a repository names its host too: gh resolves a host-less
# name on its own default host, whatever host the checkout's remote is on. An
# empty host stands for that default host; it is what a repository named
# owner/repo gets where there is no current repository.
#
# Every reference is parsed, and each of its parts checked, by github-ref,
# which the github-tools plugin puts on PATH. Its context repository is one of
# the two placeholders below rather than the current repository, so a
# reference is checked before any gh call and its own parts come back
# unchanged. It is parsed under both: a part it names comes back the same
# under each, and a part it leaves out, which iss_take_current fills in, comes
# back as each placeholder's own.
# ---------------------------------------------------------------------------

# The placeholder contexts, which differ in every part. No GitHub host sits
# under the reserved `.invalid` top-level domain. iss_valid_owner names the
# first's repository.
readonly ISS_PH_HOST=context-a.invalid
readonly ISS_PH_OWNER=github-ref-context-a
readonly ISS_PH_REPO=github-ref-context-a
readonly ISS_PH_OTHER=context-b.invalid/github-ref-context-b/github-ref-context-b

# iss_github_ref <github-ref args...>: run github-ref and split the line it
# prints on exit 0 into GR_HOST, GR_OWNER, GR_REPO and GR_NUMBER. Returns 0,
# 2 or 3 as github-ref does, and aborts on any other status, which means
# github-ref did not run.
iss_github_ref() {
  local out rc=0
  out=$(github-ref "$@") || rc=$?
  case "$rc" in
    0) ;;
    2 | 3) return "$rc" ;;
    127) iss_die "\`github-ref\` is not on PATH; the issues plugin needs the github-tools plugin enabled" ;;
    *) iss_die "\`github-ref $1\` failed (exit $rc)" ;;
  esac
  IFS='|' read -r GR_HOST GR_OWNER GR_REPO GR_NUMBER _ <<EOF
$out
EOF
}

# iss_github_ref_parsed <subcommand> <reference> [<github-ref args...>]:
# iss_github_ref on the reference, under each placeholder context, leaving
# GR_HOST, GR_OWNER, GR_REPO and GR_NUMBER as github-ref parsed them under
# ISS_PH_HOST/ISS_PH_OWNER/ISS_PH_REPO, the placeholder context. Sets
# GR_NO_HOST, GR_NO_OWNER and GR_NO_REPO to `yes` for each part the reference
# left out, and to empty for each it named. Returns as github-ref does.
iss_github_ref_parsed() {
  local sub=$1 ref=$2 host owner repo
  shift 2
  iss_github_ref "$sub" "$@" --in "$ISS_PH_OTHER" -- "$ref" || return
  host=$GR_HOST
  owner=$GR_OWNER
  repo=$GR_REPO
  iss_github_ref "$sub" "$@" --in "$ISS_PH_HOST/$ISS_PH_OWNER/$ISS_PH_REPO" -- "$ref" || return
  GR_NO_HOST=
  GR_NO_OWNER=
  GR_NO_REPO=
  [ "$host" = "$GR_HOST" ] || GR_NO_HOST=yes
  [ "$owner" = "$GR_OWNER" ] || GR_NO_OWNER=yes
  [ "$repo" = "$GR_REPO" ] || GR_NO_REPO=yes
}

# iss_current_repo: resolve the current repository, the one the checkout's
# `origin` remote names, with `github-ref origin`. Sets ISS_HOST, ISS_OWNER
# and ISS_REPO, and aborts when it cannot.
iss_current_repo() {
  iss_github_ref origin ||
    iss_die "could not resolve the current GitHub repository from the checkout's \`origin\` remote"
  ISS_CURRENT_TRIED=yes
  ISS_HOST=$GR_HOST
  ISS_OWNER=$GR_OWNER
  ISS_REPO=$GR_REPO
}

# iss_try_current_repo: the same, for a verb that also runs where there is no
# current repository. Outside a git checkout, with no `origin` remote, where
# gh cannot resolve it, or where github-ref refuses a part of the repository gh
# names, it leaves ISS_HOST, ISS_OWNER and ISS_REPO empty and returns 1;
# outside a checkout it makes no gh call. Once either function
# has run, this one makes no gh call and returns the answer already held.
iss_try_current_repo() {
  if [ -n "${ISS_CURRENT_TRIED:-}" ]; then
    [ -n "$ISS_OWNER" ]
    return
  fi
  ISS_CURRENT_TRIED=yes
  ISS_HOST=
  ISS_OWNER=
  ISS_REPO=
  iss_github_ref origin || return 1
  ISS_HOST=$GR_HOST
  ISS_OWNER=$GR_OWNER
  ISS_REPO=$GR_REPO
}

# iss_valid_name <name>: whether github-ref accepts <name> as a repository
# name.
iss_valid_name() {
  iss_github_ref name -- "$1"
}

# iss_valid_owner <owner> [<host>]: whether github-ref accepts <owner> as an
# owner, and <host> as a host when given. github-ref checks an owner only
# inside a repository reference, so the check names a placeholder repository.
iss_valid_owner() {
  iss_github_ref repo -- "${2:-$ISS_PH_HOST}/$1/$ISS_PH_REPO"
}

# iss_valid_login <login>: whether <login> can be a user's login: ASCII
# letters, digits, "-" and "_", not starting with "-". An Enterprise Managed
# User's login holds "_" before its shortcode. The letters are spelled out
# rather than given as a range, because what a range matches follows the
# locale: under a UTF-8 one a range admits letters such as é.
iss_valid_login() {
  case "$1" in
    '' | -* | *[!ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-]*) return 1 ;;
  esac
}

# iss_take_current <reference>: once iss_github_ref_parsed has parsed
# <reference>, take the host it left out from the current
# repository, resolved with iss_try_current_repo, and the owner too when it
# left that out. With no current repository the host is empty, and a
# reference that left out its owner is a usage error.
iss_take_current() {
  local owner=$GR_OWNER repo=$GR_REPO number=$GR_NUMBER no_owner=$GR_NO_OWNER
  [ -n "$GR_NO_HOST" ] || return 0
  # iss_try_current_repo runs github-ref too, so the parsed parts are kept
  # across it.
  iss_try_current_repo || :
  GR_REPO=$repo
  GR_NUMBER=$number
  GR_OWNER=$owner
  if [ -n "$no_owner" ]; then
    [ -n "$ISS_OWNER" ] ||
      iss_usage_die "\`$1\` names a repository under the current repository's owner, and there is no current repository"
    GR_OWNER=$ISS_OWNER
  fi
  GR_HOST=$ISS_HOST
}

# iss_parse_repo <reference>: parse a repository reference, in any form
# `github-ref repo` takes, with one trailing / ignored on every form, into
# GR_HOST, GR_OWNER and GR_REPO, which the next github-ref call replaces. A
# malformed reference is a usage error before any gh call, through
# iss_check_repo_syntax, and the parts it leaves out come from the current
# repository, through iss_take_current.
iss_parse_repo() {
  iss_check_repo_syntax "$1"
  iss_take_current "$1"
}

# iss_check_repo_syntax <reference>: the syntax half of iss_parse_repo, which
# makes no gh call; GR_HOST, GR_OWNER and GR_REPO are left as github-ref
# parsed them under the placeholder context. A reference github-ref refuses
# is a usage error. Every verb taking a repository ignores one trailing / on
# any of its forms, where github-ref ignores one on the URL form alone, so
# that / is dropped here, and a reference ending in two is refused.
iss_check_repo_syntax() {
  local ref=${1%/}
  if [ "${ref%/}" != "$ref" ] || ! iss_github_ref_parsed repo "$ref"; then
    iss_usage_die "\`$1\` is not a repository (expected repo, owner/repo, host/owner/repo or https://host/owner/repo)"
  fi
}

# iss_same_host <host>: whether <host> is the current repository's host.
iss_same_host() {
  [ "$(iss_lc "$1")" = "$(iss_lc "$ISS_HOST")" ]
}

# iss_same_repo <host> <owner> <repo> <host> <owner> <repo>: whether the two
# name one repository; GitHub matches each part without regard to case.
iss_same_repo() {
  [ "$(iss_lc "$1/$2/$3")" = "$(iss_lc "$4/$5/$6")" ]
}

# iss_repo_arg <host> <owner> <repo>: the value of a `gh issue` call's
# --repo, host/owner/repo, or owner/repo for gh's default host.
iss_repo_arg() {
  if [ -n "$1" ]; then printf '%s/%s/%s' "$1" "$2" "$3"; else printf '%s/%s' "$2" "$3"; fi
}

# iss_repo_name <host> <owner> <repo>: a repository as a message names it,
# owner/repo, with its host in front when that is not the current one.
iss_repo_name() {
  if iss_same_host "$1"; then printf '%s/%s' "$2" "$3"; else printf '%s/%s/%s' "$1" "$2" "$3"; fi
}

# iss_init <operand>...: the common opening of every verb that acts on
# existing issues -- tools, the working tree, and the current repository. Each
# operand's syntax is checked with iss_check_operand_syntax once the link
# prefix is known, so a malformed one is refused before iss_load_config's
# checks and any gh call. Only the repo-config of an operand's own repository
# governs the verb on it, so the current repository's is read here, before any
# gh call, only when an operand names no repository of its own
# (iss_names_repo). An operand that does name one is gated by iss_check_repo or
# iss_operand_config once it is parsed.
iss_init() {
  local op
  iss_require_tools
  ISS_REPO_ROOT=$(git rev-parse --show-toplevel 2>/dev/null) || iss_die "not inside a git working tree"
  iss_peek_link_prefix
  for op in "$@"; do
    iss_check_operand_syntax "$op"
  done
  for op in "$@"; do
    iss_names_repo "$op" && continue
    iss_load_config
    break
  done
  iss_current_repo
}

# iss_read_link_prefix: print the current repo-config's issue-link-prefix, read
# from its front matter without iss_load_config's checks and never refused. It
# is '#' outside a git working tree and when the file, its front matter or the
# key is absent.
iss_read_link_prefix() {
  local root=${ISS_REPO_ROOT:-} fm prefix
  [ -n "$root" ] || root=$(git rev-parse --show-toplevel 2>/dev/null) || root=
  if [ -n "$root" ] && [ -f "$root/.issues/repo-config.md" ] &&
    fm=$(iss_frontmatter "$(cat "$root/.issues/repo-config.md")") &&
    prefix=$(iss_fm_get "$fm" issue-link-prefix); then
    printf '%s' "$prefix"
  else
    printf '#'
  fi
}

# iss_peek_link_prefix: set ISS_LINK_PREFIX and ISS_HERE_LINK_PREFIX with
# iss_read_link_prefix, so that iss_names_repo can tell a prefixed N apart
# before any repo-config is gated on. A prefix iss_valid_link_prefix refuses
# aborts here, since it would decide how every operand parses, one naming
# another repository included.
iss_peek_link_prefix() {
  ISS_LINK_PREFIX=$(iss_read_link_prefix)
  ISS_HERE_LINK_PREFIX=$ISS_LINK_PREFIX
  iss_valid_link_prefix "$ISS_LINK_PREFIX" || iss_err_invalid_link_prefix "$ISS_LINK_PREFIX"
}

# iss_names_repo <operand>: whether the operand names a repository of its own
# rather than being N, #N or ISS_LINK_PREFIX followed by N. It checks the
# operand with iss_check_operand_syntax first, so a malformed one aborts there.
iss_names_repo() {
  iss_check_operand_syntax "$1"
  ! iss_names_no_repo
}

# iss_names_no_repo: whether the reference iss_github_ref_parsed last parsed
# left out its whole repository.
iss_names_no_repo() {
  [ -n "$GR_NO_REPO" ]
}

# ---------------------------------------------------------------------------
# Flattened-config accessors. Arguments are path components below
# ISS_CFG_ROOT -- github-project unless iss_config_jira sets it -- e.g.
# iss_cfg_get fields status kind.
# ---------------------------------------------------------------------------

iss_cfg_path() {
  local p=${ISS_CFG_ROOT:-github-project} c
  for c in "$@"; do p="$p$ISS_SEP$c"; done
  printf '%s' "$p"
}

# Print the value at a path; returns 1 when the path is absent.
iss_cfg_get() {
  local p
  p=$(iss_cfg_path "$@")
  awk -F'\t' -v p="$p" '$1 == p { print substr($0, length($1) + 2); found = 1; exit } END { exit found ? 0 : 1 }' <<EOF
$ISS_GP
EOF
}

# Print the direct child keys of a path, one per line, in file order.
iss_cfg_children() {
  local p
  p=$(iss_cfg_path "$@")
  awk -F'\t' -v p="$p" -v SEP="$ISS_SEP" '
    index($1, p SEP) == 1 {
      rest = substr($1, length(p) + 2)
      if (index(rest, SEP) == 0) print rest
    }
  ' <<EOF
$ISS_GP
EOF
}

# The kind of a slot, or "skip" when the slot is absent from fields:.
iss_slot_kind() {
  iss_cfg_get fields "$1" kind 2>/dev/null || printf 'skip'
}

# iss_resolve_name <all|skip-default> <name> <path...>: resolve a name
# against the keys under a path, case-insensitively. Prints the canonical
# key; returns non-zero when nothing matches. With skip-default, the key
# "default" never matches.
iss_resolve_name() {
  local mode=$1 want key
  shift
  want=$(iss_lc "$1")
  shift
  while IFS= read -r key; do
    [ -n "$key" ] || continue
    [ "$mode" = skip-default ] && [ "$key" = default ] && continue
    if [ "$(iss_lc "$key")" = "$want" ]; then
      printf '%s' "$key"
      return 0
    fi
  done <<EOF
$(iss_cfg_children "$@")
EOF
  return 1
}

# ---------------------------------------------------------------------------
# Operands.
# ---------------------------------------------------------------------------

# iss_parse_operand <operand> [<host> <owner> <repo>]: parse an issue
# reference, in any form `github-ref item` takes, into OP_HOST, OP_OWNER,
# OP_REPO and OP_NUMBER. N, #N and ISS_LINK_PREFIX followed by N name issue N
# in the given repository, or in the current one when none is given; any
# other form names its own repository, and takes the parts it leaves out
# from the current one, through iss_take_current. Every reference iss_ref
# prints is accepted back. The operand is checked by
# iss_check_operand_syntax first, so a pull request's URL and any malformed
# operand are refused before any gh call.
iss_parse_operand() {
  iss_check_operand_syntax "$1"
  OP_NUMBER=$GR_NUMBER
  if iss_names_no_repo; then
    OP_HOST=${2-$ISS_HOST}
    OP_OWNER=${3-$ISS_OWNER}
    OP_REPO=${4-$ISS_REPO}
    return 0
  fi
  iss_take_current "${1%'#'*}"
  OP_HOST=$GR_HOST
  OP_OWNER=$GR_OWNER
  OP_REPO=$GR_REPO
}

# iss_check_operand_syntax <operand>: the syntax half of iss_parse_operand,
# which makes no gh call; GR_HOST, GR_OWNER, GR_REPO and GR_NUMBER are left as
# github-ref parsed them under the placeholder context. A reference github-ref
# accepts only as a pull request is refused with iss_err_pull_request. Any
# other it refuses is a usage error, naming the part before the last # when
# a number follows that #, and the whole operand otherwise.
iss_check_operand_syntax() {
  local op=$1
  iss_github_ref_parsed item "$op" --type issue --prefix "$ISS_LINK_PREFIX" && return 0
  ! iss_github_ref_parsed item "$op" --type pr --prefix "$ISS_LINK_PREFIX" || iss_err_pull_request "$op"
  case "$op" in
    ?*'#'*)
      iss_is_digits "${op##*'#'}" &&
        iss_usage_die "\`${op%'#'*}\` is not a repository (expected repo, owner/repo, host/owner/repo or https://host/owner/repo)"
      ;;
  esac
  iss_usage_die "\`$op\` is not an issue reference (expected N, #N, repo#N, owner/repo#N, host/owner/repo#N or https://host/owner/repo/issues/N)"
}

# iss_operand <operand>: iss_parse_operand, then iss_check_repo on the
# operand's repository.
iss_operand() {
  iss_parse_operand "$1"
  iss_check_repo "$OP_HOST" "$OP_OWNER" "$OP_REPO"
}

# iss_check_repo <host> <owner> <repo> [<host> <owner> <repo>]: gate the verb
# on the first repository's repo-config. The second repository, when given, is
# one whose repo-config the verb has read already, and passes. Without it, the
# current repository's is read with iss_load_config. Any other repository's
# is read with iss_load_target_config, aborting wherever that does: on a
# repo-config it cannot read or that fails validation, and with the fixed Jira
# message under issues: Jira. That read runs in a subshell, so the repo-config
# the verb itself reads is left as it was. A repository it finds no repo-config
# in passes; iss_load_config instead aborts on a missing one.
iss_check_repo() {
  if [ "$#" -eq 6 ]; then
    iss_same_repo "$@" && return 0
  elif iss_same_repo "$1" "$2" "$3" "$ISS_HOST" "$ISS_OWNER" "$ISS_REPO"; then
    iss_load_config
    return 0
  fi
  (iss_load_target_config "$1" "$2" "$3" || :) || exit 1
}

# iss_operand_config <host> <owner> <repo>: make the repo-config of the
# operand's repository the one the accessors read — the local file for the
# current repository, the repository's own, through iss_load_target_config,
# for any other — and set ISS_CFG_PREFIX to the message prefix naming that
# other repository, empty for the current one. Returns 1 when the other
# repository has no repo-config.
iss_operand_config() {
  if iss_same_repo "$1" "$2" "$3" "$ISS_HOST" "$ISS_OWNER" "$ISS_REPO"; then
    ISS_CFG_PREFIX=
    iss_load_config
  else
    ISS_CFG_PREFIX="target repo \`$(iss_repo_name "$1" "$2" "$3")\`: "
    iss_load_target_config "$1" "$2" "$3"
  fi
}

# iss_operand_board_config: iss_operand_config for OP_HOST, OP_OWNER and
# OP_REPO, for a verb that writes a project-board slot or the issue type, so
# it aborts naming the repository when that has no repo-config or no
# github-project: block.
iss_operand_board_config() {
  iss_operand_config "$OP_HOST" "$OP_OWNER" "$OP_REPO" || iss_err_no_target_config "$OP_HOST" "$OP_OWNER" "$OP_REPO"
  [ "$ISS_HAS_GP" = 1 ] || iss_err_no_block "$ISS_CFG_PREFIX"
}

# iss_ref <host> <owner> <repo> <number>: an issue reference in the shortest
# form an operand in this checkout resolves back to the same issue: #N in the
# current repository, repo#N under its owner on its host, owner/repo#N on its
# host, host/owner/repo#N on another. A repo spelled exactly as this checkout's
# issue-link-prefix takes owner/repo#N under its owner too, so no reference
# printed here opens with the prefix followed by `#`. That prefix is
# ISS_HERE_LINK_PREFIX once iss_peek_link_prefix or iss_load_config has run,
# and iss_read_link_prefix's otherwise.
iss_ref() {
  if ! iss_same_host "$1"; then
    printf '%s/%s/%s#%s' "$1" "$2" "$3" "$4"
  elif [ "$(iss_lc "$2")" != "$(iss_lc "$ISS_OWNER")" ]; then
    printf '%s/%s#%s' "$2" "$3" "$4"
  elif [ "$(iss_lc "$3")" = "$(iss_lc "$ISS_REPO")" ]; then
    printf '#%s' "$4"
  elif [ "$3" = "${ISS_HERE_LINK_PREFIX-$(iss_read_link_prefix)}" ]; then
    printf '%s/%s#%s' "$2" "$3" "$4"
  else
    printf '%s#%s' "$3" "$4"
  fi
}

# iss_ref_nwo <host> <nameWithOwner> <number>: the same, from the
# nameWithOwner a GraphQL read on <host> returns.
iss_ref_nwo() {
  iss_ref "$1" "${2%%/*}" "${2#*/}" "$3"
}

# ---------------------------------------------------------------------------
# The gh api wrappers, the only place this plugin calls `gh api`. Each takes
# the host of the repository the call acts on first and passes it as
# --hostname; an empty host leaves the call on gh's default host. The host
# travels per call rather than as an exported GH_HOST, because one session
# works across several hosts and an environment variable would pick one for
# all of them. Among them, iss_issue_body reads an issue body through curl
# instead of `gh api`.
# ---------------------------------------------------------------------------

# iss_rest <host> <gh api args...>: a REST call, stdout and stderr passed
# through. Returns gh's exit status.
iss_rest() {
  local host=$1
  shift
  if [ -n "$host" ]; then
    gh api --hostname "$host" "$@"
  else
    gh api "$@"
  fi
}

# iss_issue_body <host> <owner> <repo> <number>: print the issue's stored body
# exactly, with no newline added, empty for a null body. Every gh read path
# rewrites a JSON \u00XX control escape into caret notation, a literal
# `\u0001` in the text included, so the read goes through curl to the REST API
# of <host> -- github.com when empty -- with the token `gh auth token` prints
# for that host, passed to curl on stdin rather than as an argument. The token
# call names the repository in GH_REPO, which gh itself ignores there and a
# gh wrapper that picks a credential per repository reads. Aborts on
# a failed token or REST read, and on a response that is not a JSON object.
# Callers run it in a command substitution and exit on a non-zero status,
# which is an abort already reported on stderr.
iss_issue_body() {
  local host=${1:-github.com} api url token json
  case "$(iss_lc "$host")" in
    github.com) api=https://api.github.com ;;
    *.ghe.com) api="https://api.$(iss_lc "$host")" ;;
    *) api="https://$host/api/v3" ;;
  esac
  url="$api/repos/$2/$3/issues/$4"
  token=$(GH_REPO="$host/$2/$3" gh auth token --hostname "$host") ||
    iss_die "\`gh auth token --hostname $host\` failed, so the body of issue \`$(iss_ref "$1" "$2" "$3" "$4")\` could not be read"
  json=$(printf 'Authorization: Bearer %s\n' "$token" |
    curl --silent --show-error --fail -H @- -H 'Accept: application/vnd.github+json' "$url") ||
    iss_die "could not read the body of issue \`$(iss_ref "$1" "$2" "$3" "$4")\` from \`$url\`"
  printf '%s' "$json" | jq -e 'type == "object"' >/dev/null 2>&1 ||
    iss_die "could not read the body of issue \`$(iss_ref "$1" "$2" "$3" "$4")\`: \`$url\` returned no JSON object"
  printf '%s' "$json" | jq -j '.body // ""'
}

# iss_gql <host> <owner> <repo> <gh api graphql args...>: a GraphQL call; sets
# ISS_GQL_OUT and ISS_GQL_ERR. Returns gh's exit status. The call always
# carries -f owner=<owner>, and -f repo=<repo> when <repo> is non-empty, so a
# reader of it can tell which org and repository it acts on even when the
# query names nodes by ID alone; a query declaring $owner or $repo receives
# these values, so no caller passes either field itself. GitHub accepts a
# variable the query does not declare.
iss_gql() {
  local host=$1 errf rc
  set -- "$@" -f owner="$2"
  [ -z "$3" ] || set -- "$@" -f repo="$3"
  shift 3
  errf=$(mktemp "${TMPDIR:-/tmp}/issues-gql.XXXXXX")
  if [ -n "$host" ]; then
    ISS_GQL_OUT=$(gh api --hostname "$host" graphql "$@" 2>"$errf")
  else
    ISS_GQL_OUT=$(gh api graphql "$@" 2>"$errf")
  fi
  rc=$?
  ISS_GQL_ERR=$(cat "$errf")
  rm -f "$errf"
  return $rc
}

# iss_gql_fail [<detail>]: abort with the last call's error, and <detail>
# after it when given.
iss_gql_fail() {
  iss_die "GitHub GraphQL call failed: ${ISS_GQL_ERR:-$ISS_GQL_OUT}${1:+; $1}"
}

# iss_lookup <host> <owner> <repo> <number> <selection>: fetch one issue with
# the given field selection, whose connections are spelled by iss_conn, and
# page each of them to its end. Sets ISS_ISSUE to the issue object's JSON.
# Aborts with the catalogue's not-found wording when the number names nothing,
# and with its pull-request wording when it names a pull request.
iss_lookup() {
  iss_try_lookup "$@" || iss_err_not_found "$1" "$2" "$3" "$4"
}

# Same as iss_lookup, but returns 1 instead of aborting on not-found. The read
# goes through issueOrPullRequest, since issue(number:) reads a pull request's
# number as not-found too.
iss_try_lookup() {
  local doc
  doc="query(\$owner: String!, \$repo: String!, \$number: Int!) {
  repository(owner: \$owner, name: \$repo) {
    issueOrPullRequest(number: \$number) { __typename ... on Issue { $5 } }
  }
}"
  if ! iss_gql "$1" "$2" "$3" -f query="$doc" -F number="$4"; then
    if [ "$(printf '%s' "$ISS_GQL_OUT" | jq -r '.data.repository.issueOrPullRequest == null' 2>/dev/null)" = true ]; then
      return 1
    fi
    iss_gql_fail
  fi
  ISS_ISSUE=$(printf '%s' "$ISS_GQL_OUT" | jq -c '.data.repository.issueOrPullRequest')
  [ "$ISS_ISSUE" != null ] || return 1
  [ "$(iss_jq .__typename)" = Issue ] || iss_err_pull_request "$(iss_ref "$1" "$2" "$3" "$4")"
  ISS_ISSUE=$(printf '%s' "$ISS_ISSUE" | jq -c 'del(.__typename)')
  iss_page_rest "$1" "$2" "$3" "$4"
}

# iss_page_rest <host> <owner> <repo> <number>: page every connection in
# ISS_ISSUE, and every project item's fieldValues, to its end, appending each
# later page's nodes, so no read sees a truncated list.
iss_page_rest() {
  local ref conn doc cursor page i item
  ref=$(iss_ref "$1" "$2" "$3" "$4")
  for conn in $(iss_jq 'to_entries[] | select((.value | type) == "object" and .value.pageInfo.hasNextPage? == true) | .key'); do
    doc="query(\$owner: String!, \$repo: String!, \$number: Int!, \$after: String!) {
  repository(owner: \$owner, name: \$repo) {
    issue(number: \$number) { $(iss_conn "$conn" after) }
  }
}"
    while [ "$(iss_jq --arg c "$conn" ".[\$c].pageInfo.hasNextPage")" = true ]; do
      cursor=$(iss_jq --arg c "$conn" ".[\$c].pageInfo.endCursor")
      iss_gql "$1" "$2" "$3" -f query="$doc" -F number="$4" -f after="$cursor" || iss_gql_fail
      page=$(printf '%s' "$ISS_GQL_OUT" | jq -c --arg c "$conn" '.data.repository.issue[$c] // empty')
      [ -n "$page" ] || iss_die "the next page of \`$conn\` on issue \`$ref\` came back empty"
      ISS_ISSUE=$(printf '%s' "$ISS_ISSUE" |
        jq -c --arg c "$conn" --argjson p "$page" '.[$c].nodes += $p.nodes | .[$c].pageInfo = $p.pageInfo')
    done
  done
  doc="query(\$item: ID!, \$after: String!) {
  node(id: \$item) { ... on ProjectV2Item { $(iss_conn fieldValues after) } }
}"
  for i in $(iss_jq '.projectItems.nodes // [] | to_entries[] | select(.value.fieldValues.pageInfo.hasNextPage == true) | .key'); do
    item=$(iss_jq --argjson i "$i" ".projectItems.nodes[\$i].id")
    while [ "$(iss_jq --argjson i "$i" ".projectItems.nodes[\$i].fieldValues.pageInfo.hasNextPage")" = true ]; do
      cursor=$(iss_jq --argjson i "$i" ".projectItems.nodes[\$i].fieldValues.pageInfo.endCursor")
      iss_gql "$1" "$2" "$3" -f query="$doc" -f item="$item" -f after="$cursor" || iss_gql_fail
      page=$(printf '%s' "$ISS_GQL_OUT" | jq -c '.data.node.fieldValues // empty')
      [ -n "$page" ] || iss_die "the next page of a project item's field values on issue \`$ref\` came back empty"
      ISS_ISSUE=$(printf '%s' "$ISS_ISSUE" | jq -c --argjson i "$i" --argjson p "$page" \
        '.projectItems.nodes[$i].fieldValues.nodes += $p.nodes | .projectItems.nodes[$i].fieldValues.pageInfo = $p.pageInfo')
    done
  done
}

# iss_jq <jq args...>: run `jq -r` over whatever ISS_ISSUE currently holds.
iss_jq() {
  printf '%s' "$ISS_ISSUE" | jq -r "$@"
}

# The page size of every connection read; 100 is GitHub's maximum.
readonly ISS_PAGE_SIZE=100

readonly ISS_FIELD_VALUE_NODES='__typename
    ... on ProjectV2ItemFieldNumberValue { field { ... on ProjectV2FieldCommon { id } } number }
    ... on ProjectV2ItemFieldSingleSelectValue { field { ... on ProjectV2FieldCommon { id } } name optionId }
    ... on ProjectV2ItemFieldTextValue { field { ... on ProjectV2FieldCommon { id } } text }
    ... on ProjectV2ItemFieldDateValue { field { ... on ProjectV2FieldCommon { id } } date }
    ... on ProjectV2ItemFieldIterationValue { field { ... on ProjectV2FieldCommon { id } } startDate }'

# iss_conn_nodes <connection>: the node selection read from each connection.
iss_conn_nodes() {
  case "$1" in
    labels) printf 'name' ;;
    assignees) printf 'login' ;;
    subIssues | blockedBy | blocking) printf 'id number title state repository { nameWithOwner }' ;;
    closedByPullRequestsReferences) printf 'number state repository { nameWithOwner }' ;;
    projectItems) printf 'id project { id } %s' "$(iss_conn fieldValues)" ;;
    fieldValues) printf '%s' "$ISS_FIELD_VALUE_NODES" ;;
    issueFieldValues)
      printf '%s' '__typename
    ... on IssueFieldSingleSelectValue { name optionId field { ... on IssueFieldSingleSelect { id } } }'
      ;;
    *) iss_die "no node selection is defined for the connection \`$1\`" ;;
  esac
}

# iss_conn <connection> [after]: the connection's selection, carrying the
# pageInfo iss_page_rest follows. With "after", it reads the page after $after.
# closedByPullRequestsReferences leaves closed and merged pull requests out
# unless asked for them, so it is asked.
iss_conn() {
  local args="first: $ISS_PAGE_SIZE"
  [ "${2:-}" = after ] && args="$args, after: \$after"
  [ "$1" = closedByPullRequestsReferences ] && args="$args, includeClosedPrs: true"
  printf '%s(%s) {\n  pageInfo { hasNextPage endCursor }\n  nodes {\n    %s\n  }\n}' "$1" "$args" "$(iss_conn_nodes "$1")"
}

ISS_SEL_PROJECT_ITEMS=$(iss_conn projectItems)
ISS_SEL_ISSUE_FIELDS=$(iss_conn issueFieldValues)
ISS_SEL_LABELS=$(iss_conn labels)
readonly ISS_SEL_PROJECT_ITEMS ISS_SEL_ISSUE_FIELDS ISS_SEL_LABELS

readonly ISS_DOC_ADD_PROJECT_ITEM="mutation(\$projectId: ID!, \$contentId: ID!) {
  addProjectV2ItemById(input: { projectId: \$projectId, contentId: \$contentId }) { item { id } }
}"

readonly ISS_DOC_SET_NUMBER="mutation(\$projectId: ID!, \$itemId: ID!, \$fieldId: ID!, \$value: Float!) {
  updateProjectV2ItemFieldValue(input: {
    projectId: \$projectId, itemId: \$itemId, fieldId: \$fieldId, value: { number: \$value }
  }) { projectV2Item { id } }
}"

readonly ISS_DOC_SET_SINGLE_SELECT="mutation(\$projectId: ID!, \$itemId: ID!, \$fieldId: ID!, \$optionId: String!) {
  updateProjectV2ItemFieldValue(input: {
    projectId: \$projectId, itemId: \$itemId, fieldId: \$fieldId, value: { singleSelectOptionId: \$optionId }
  }) { projectV2Item { id } }
}"

readonly ISS_DOC_SET_ISSUE_FIELD="mutation(\$issueId: ID!, \$fieldId: ID!, \$optionId: ID!) {
  setIssueFieldValue(input: {
    issueId: \$issueId, issueFields: [{ fieldId: \$fieldId, singleSelectOptionId: \$optionId }]
  }) { issue { id } }
}"

readonly ISS_DOC_SET_TYPE="mutation(\$issueId: ID!, \$issueTypeId: ID!) {
  updateIssueIssueType(input: { issueId: \$issueId, issueTypeId: \$issueTypeId }) { issue { id } }
}"

readonly ISS_DOC_ADD_SUB_ISSUE="mutation(\$parentId: ID!, \$childId: ID!) {
  addSubIssue(input: { issueId: \$parentId, subIssueId: \$childId }) { issue { id } }
}"

readonly ISS_DOC_REMOVE_SUB_ISSUE="mutation(\$parentId: ID!, \$childId: ID!) {
  removeSubIssue(input: { issueId: \$parentId, subIssueId: \$childId }) { issue { id } }
}"

readonly ISS_DOC_ADD_BLOCKED_BY="mutation(\$issueId: ID!, \$blockingIssueId: ID!) {
  addBlockedBy(input: { issueId: \$issueId, blockingIssueId: \$blockingIssueId }) { issue { id } }
}"

readonly ISS_DOC_REMOVE_BLOCKED_BY="mutation(\$issueId: ID!, \$blockingIssueId: ID!) {
  removeBlockedBy(input: { issueId: \$issueId, blockingIssueId: \$blockingIssueId }) { issue { id } }
}"

# The issues-discover lookups, each printing its document: an owner's boards,
# one board, one board's fields, and a repository's native issue fields and
# issue types. Each paged connection reads the page after $after.
iss_doc_discover_projects() {
  printf '%s' "query(\$owner: String!, \$after: String) {
  repositoryOwner(login: \$owner) {
    ... on ProjectV2Owner {
      projectsV2(first: $ISS_PAGE_SIZE, after: \$after) { pageInfo { hasNextPage endCursor } nodes { number title id } }
    }
  }
}"
}

iss_doc_discover_project() {
  printf '%s' "query(\$owner: String!, \$number: Int!) {
  repositoryOwner(login: \$owner) {
    ... on ProjectV2Owner { projectV2(number: \$number) { number title id } }
  }
}"
}

iss_doc_discover_fields() {
  printf '%s' "query(\$owner: String!, \$number: Int!, \$after: String) {
  repositoryOwner(login: \$owner) {
    ... on ProjectV2Owner {
      projectV2(number: \$number) {
        fields(first: $ISS_PAGE_SIZE, after: \$after) {
          pageInfo { hasNextPage endCursor }
          nodes {
            ... on ProjectV2Field             { id name dataType }
            ... on ProjectV2SingleSelectField { id name dataType options { id name } }
            ... on ProjectV2IterationField    { id name dataType }
          }
        }
      }
    }
  }
}"
}

iss_doc_discover_issue_fields() {
  printf '%s' "query(\$owner: String!, \$repo: String!, \$after: String) {
  repository(owner: \$owner, name: \$repo) {
    issueFields(first: $ISS_PAGE_SIZE, after: \$after) {
      pageInfo { hasNextPage endCursor }
      nodes {
        __typename
        ... on IssueFieldCommon { name dataType }
        ... on IssueFieldSingleSelect { id options { id name } }
      }
    }
  }
}"
}

iss_doc_discover_issue_types() {
  printf '%s' "query(\$owner: String!, \$repo: String!, \$after: String) {
  repository(owner: \$owner, name: \$repo) {
    issueTypes(first: $ISS_PAGE_SIZE, after: \$after) { pageInfo { hasNextPage endCursor } nodes { id name isEnabled } }
  }
}"
}

# ---------------------------------------------------------------------------
# Set-slot. One routine serves /issue-set-priority, /issue-set-size,
# /issue-set-status and /issue-create's slot flags.
# ---------------------------------------------------------------------------

# iss_slot_options <slot>: the slot's option names, comma-separated, in file
# order.
iss_slot_options() {
  iss_cfg_children fields "$1" options | iss_join_lines
}

# iss_slot_resolve <slot> <value>: validate a value against the slot's kind
# and set SLOT_KIND and SLOT_VALUE (the canonical option name, or the integer
# for kind: number). Aborts with the catalogue wording on a bad value. The
# caller has already handled kind: skip and an absent slot.
iss_slot_resolve() {
  local slot=$1 value=$2 canonical
  SLOT_KIND=$(iss_slot_kind "$slot")
  case "$SLOT_KIND" in
    number)
      iss_number_check "$slot" "$value" ||
        iss_err_out_of_range "${value:-<empty>}" "$slot" "$ISS_NUM_MIN" "$ISS_NUM_MAX"
      SLOT_VALUE=$value
      ;;
    single-select | label | issue-field)
      if canonical=$(iss_resolve_name all "$value" fields "$slot" options); then
        SLOT_VALUE=$canonical
      elif iss_is_int "$value"; then
        iss_err_kind_mismatch "$slot" "$value" "$SLOT_KIND" "$(iss_slot_options "$slot")"
      else
        iss_err_not_in_options "$value" "$slot" "$(iss_slot_options "$slot")"
      fi
      ;;
    *)
      iss_die "\`$slot\` has unknown \`kind: $SLOT_KIND\` in \`repo-config.md\`; run \`/repo-config\` to regenerate it"
      ;;
  esac
}

# The project item on the configured board, from ISS_ISSUE; empty when the
# issue is not on it.
iss_project_item() {
  iss_jq --arg p "$(iss_cfg_get project-id)" "[.projectItems.nodes[] | select(.project.id == \$p)][0].id // empty"
}

# A board's auto-add workflow can put the issue on the board between the read
# that found it absent and the add, which GitHub then refuses with this error.
readonly ISS_ALREADY_ON_BOARD='Content already exists in this project'
readonly ISS_BOARD_RETRIES=5 ISS_BOARD_RETRY_WAIT=5

# iss_project_add <host> <owner> <repo> <number> <issue-id>: add the issue to
# the configured board and set ISS_PROJECT_ITEM to its project item's ID. When
# the add is refused as already on the board, re-read the issue up to
# ISS_BOARD_RETRIES times, each after ISS_BOARD_RETRY_WAIT seconds, and take
# the item from the first read that shows it, leaving that read, with the
# issue's id and url, in ISS_ISSUE. Aborts with the add's error when no read
# shows the item, and on any other failure of the add.
iss_project_add() {
  local host=$1 owner=$2 repo=$3 number=$4 issue_id=$5 add_err i
  if iss_gql "$host" "$owner" "$repo" -f query="$ISS_DOC_ADD_PROJECT_ITEM" -f projectId="$(iss_cfg_get project-id)" \
    -f contentId="$issue_id"; then
    ISS_PROJECT_ITEM=$(printf '%s' "$ISS_GQL_OUT" | jq -r '.data.addProjectV2ItemById.item.id')
    return 0
  fi
  case "$ISS_GQL_ERR $ISS_GQL_OUT" in
    *"$ISS_ALREADY_ON_BOARD"*) ;;
    *) iss_gql_fail ;;
  esac
  add_err=${ISS_GQL_ERR:-$ISS_GQL_OUT}
  i=0
  while [ "$i" -lt "$ISS_BOARD_RETRIES" ]; do
    i=$((i + 1))
    sleep "$ISS_BOARD_RETRY_WAIT"
    iss_lookup "$host" "$owner" "$repo" "$number" "id url $ISS_SEL_PROJECT_ITEMS"
    ISS_PROJECT_ITEM=$(iss_project_item)
    [ -z "$ISS_PROJECT_ITEM" ] || return 0
  done
  ISS_GQL_ERR=$add_err
  iss_gql_fail "issue \`$(iss_ref "$host" "$owner" "$repo" "$number")\` is reported as already on the board, but its project item never became visible after $ISS_BOARD_RETRIES lookups"
}

# Whether the last failed iss_gql call's message reads as a node ID that no
# longer resolves, the symptom of an ID cached in repo-config going stale.
iss_is_stale_id_error() {
  case "$(iss_lc "$ISS_GQL_ERR $ISS_GQL_OUT")" in
    *"could not resolve to a node"* | *"not found"* | *"does not exist"*) return 0 ;;
  esac
  return 1
}

# iss_slot_read <slot> <kind>: the slot's current value from ISS_ISSUE, which
# must carry the selection the kind reads. Prints the canonical value, or
# nothing when unset.
iss_slot_read() {
  local slot=$1 kind=$2 fid ns
  case "$kind" in
    number)
      fid=$(iss_cfg_get fields "$slot" id)
      iss_jq --arg p "$(iss_cfg_get project-id)" --arg f "$fid" \
        "[.projectItems.nodes[] | select(.project.id == \$p) | .fieldValues.nodes[] | select(.field.id? == \$f) | .number][0]
         | if . == null then empty elif . == floor then floor else . end"
      ;;
    single-select)
      fid=$(iss_cfg_get fields "$slot" id)
      iss_jq --arg p "$(iss_cfg_get project-id)" --arg f "$fid" \
        "[.projectItems.nodes[] | select(.project.id == \$p) | .fieldValues.nodes[] | select(.field.id? == \$f) | .name][0] // empty"
      ;;
    issue-field)
      fid=$(iss_cfg_get fields "$slot" field-id)
      iss_jq --arg f "$fid" "[.issueFieldValues.nodes[] | select(.field.id? == \$f) | .name][0] // empty"
      ;;
    label)
      ns=$(iss_cfg_get fields "$slot" namespace)
      iss_slot_labels_present "$slot" "$ns" | iss_join_lines
      ;;
  esac
}

# The slot's own option labels currently on the issue in ISS_ISSUE, one
# canonical option name per line.
iss_slot_labels_present() {
  local slot=$1 ns=$2 opt labels
  labels=$(iss_jq '.labels.nodes[].name' | tr '[:upper:]' '[:lower:]')
  while IFS= read -r opt; do
    [ -n "$opt" ] || continue
    if printf '%s\n' "$labels" | grep -Fxq -- "$(iss_lc "$ns$opt")"; then
      printf '%s\n' "$opt"
    fi
  done <<EOF
$(iss_cfg_children fields "$slot" options)
EOF
}

# iss_slot_write <slot> <host> <owner> <repo> <number> <precheck>: write
# SLOT_VALUE (from iss_slot_resolve) to the slot, then re-read it and abort
# when the re-read does not show it. Sets SLOT_RESULT to "set" or, when
# <precheck> is "precheck", the kind is not number, and the value was already
# there, "noop"; a number slot is always written. Leaves the issue, with its
# url, in ISS_ISSUE.
iss_slot_write() {
  local slot=$1 host=$2 owner=$3 repo=$4 number=$5 precheck=$6
  local kind=$SLOT_KIND sel current item issue_id fid oid ns add remove opt ref repo_arg
  ref=$(iss_ref "$host" "$owner" "$repo" "$number")
  case "$kind" in
    number | single-select) sel="id url $ISS_SEL_PROJECT_ITEMS" ;;
    issue-field) sel="id url viewerCanSetFields $ISS_SEL_ISSUE_FIELDS" ;;
    label) sel="id url $ISS_SEL_LABELS" ;;
  esac
  iss_lookup "$host" "$owner" "$repo" "$number" "$sel"
  issue_id=$(iss_jq .id)
  SLOT_RESULT='set'

  if [ "$kind" = issue-field ] && [ "$(iss_jq .viewerCanSetFields)" != true ]; then
    iss_err_cannot_set_issue_field "$(iss_cfg_get fields "$slot" field-name)" "$number"
  fi

  if [ "$precheck" = precheck ] && [ "$kind" != number ]; then
    current=$(iss_slot_read "$slot" "$kind")
    if [ "$(iss_lc "$current")" = "$(iss_lc "$SLOT_VALUE")" ]; then
      SLOT_RESULT=noop
      return 0
    fi
  fi

  case "$kind" in
    number | single-select)
      fid=$(iss_cfg_get fields "$slot" id)
      item=$(iss_project_item)
      if [ -z "$item" ]; then
        iss_project_add "$host" "$owner" "$repo" "$number" "$issue_id"
        item=$ISS_PROJECT_ITEM
      fi
      if [ "$kind" = number ]; then
        iss_gql "$host" "$owner" "$repo" -f query="$ISS_DOC_SET_NUMBER" -f projectId="$(iss_cfg_get project-id)" \
          -f itemId="$item" -f fieldId="$fid" -F value="$SLOT_VALUE"
      else
        oid=$(iss_cfg_get fields "$slot" options "$SLOT_VALUE")
        iss_gql "$host" "$owner" "$repo" -f query="$ISS_DOC_SET_SINGLE_SELECT" -f projectId="$(iss_cfg_get project-id)" \
          -f itemId="$item" -f fieldId="$fid" -f optionId="$oid"
      fi || {
        iss_is_stale_id_error && iss_err_stale_project_field "$fid" "$(iss_cfg_get project-id)"
        iss_gql_fail
      }
      ;;
    issue-field)
      fid=$(iss_cfg_get fields "$slot" field-id)
      oid=$(iss_cfg_get fields "$slot" options "$SLOT_VALUE")
      iss_gql "$host" "$owner" "$repo" -f query="$ISS_DOC_SET_ISSUE_FIELD" -f issueId="$issue_id" -f fieldId="$fid" \
        -f optionId="$oid" || {
          iss_is_stale_id_error &&
            iss_err_stale_issue_field "$(iss_cfg_get fields "$slot" field-name)" "$fid" \
              "$(iss_repo_name "$host" "$owner" "$repo")"
          iss_gql_fail
        }
      ;;
    label)
      ns=$(iss_cfg_get fields "$slot" namespace)
      add=
      remove=
      current=$(iss_slot_labels_present "$slot" "$ns")
      while IFS= read -r opt; do
        [ -n "$opt" ] || continue
        [ "$opt" = "$SLOT_VALUE" ] || remove="$remove$ns$opt$ISS_NEWLINE"
      done <<EOF
$current
EOF
      printf '%s\n' "$current" | grep -Fxq -- "$SLOT_VALUE" || add="$ns$SLOT_VALUE"
      remove=$(printf '%s' "$remove" | LC_ALL=C sort | awk 'NF' | paste -sd, -)
      repo_arg=$(iss_repo_arg "$host" "$owner" "$repo")
      if [ -n "$add" ] && [ -n "$remove" ]; then
        gh issue edit "$number" --repo "$repo_arg" --add-label "$add" --remove-label "$remove" >/dev/null
      elif [ -n "$add" ]; then
        gh issue edit "$number" --repo "$repo_arg" --add-label "$add" >/dev/null
      elif [ -n "$remove" ]; then
        gh issue edit "$number" --repo "$repo_arg" --remove-label "$remove" >/dev/null
      fi || iss_die "\`gh issue edit\` failed on issue \`$ref\`"
      ;;
  esac

  iss_lookup "$host" "$owner" "$repo" "$number" "$sel"
  current=$(iss_slot_read "$slot" "$kind")
  if [ "$kind" = number ]; then
    awk -v a="$current" -v b="$SLOT_VALUE" 'BEGIN { exit (a != "" && a + 0 == b + 0) ? 0 : 1 }' ||
      iss_err_write_not_landed "$slot" "$ref" "$SLOT_VALUE" "${current:-(none)}"
  elif [ "$(iss_lc "$current")" != "$(iss_lc "$SLOT_VALUE")" ]; then
    iss_err_write_not_landed "$slot" "$ref" "$SLOT_VALUE" "${current:-(none)}"
  fi
}

# iss_slot_unconfigured_exit <slot> <host> <owner> <repo>: the "nothing to do"
# warning for a set-slot verb whose slot the operand's repository leaves
# unconfigured, naming that repository when it is not the current one. Exits
# zero.
iss_slot_unconfigured_exit() {
  local name
  if iss_same_repo "$2" "$3" "$4" "$ISS_HOST" "$ISS_OWNER" "$ISS_REPO"; then
    printf "\`/issue-set-%s\` has nothing to do: this repo has no \`%s\` slot configured. (Run \`/repo-config\` to add one.)\n" "$1" "$1"
  else
    name=$(iss_repo_name "$2" "$3" "$4")
    printf "\`/issue-set-%s\` has nothing to do: \`%s\` has no \`%s\` slot configured. (Run \`/repo-config\` in \`%s\` to add one.)\n" "$1" "$name" "$1" "$name"
  fi
  exit 0
}

# The body of /issue-set-priority and /issue-set-size.
iss_set_slot_verb() {
  local slot=$1 ref label
  shift
  [ "$#" -eq 2 ] || iss_usage_die "usage: issue-set-$slot <issue> <value>"
  iss_init "$1"
  iss_parse_operand "$1"
  iss_operand_board_config
  [ "$(iss_slot_kind "$slot")" != skip ] || iss_slot_unconfigured_exit "$slot" "$OP_HOST" "$OP_OWNER" "$OP_REPO"
  iss_slot_resolve "$slot" "$2"
  iss_slot_write "$slot" "$OP_HOST" "$OP_OWNER" "$OP_REPO" "$OP_NUMBER" precheck
  ref=$(iss_ref "$OP_HOST" "$OP_OWNER" "$OP_REPO" "$OP_NUMBER")
  label=
  [ "$SLOT_KIND" = label ] && label=" (via label \`$(iss_cfg_get fields "$slot" namespace)$SLOT_VALUE\`)"
  if [ "$SLOT_RESULT" = noop ]; then
    printf '%s %s already set to %s%s.\n' "$ref" "$slot" "$SLOT_VALUE" "$label"
  else
    printf '%s %s set to %s%s.\n' "$ref" "$slot" "$SLOT_VALUE" "$label"
  fi
}

# iss_type_write <host> <owner> <repo> <number> <issue-id> <type-id>
# <type-name>: set the issue type, then re-read it and abort when the re-read
# does not show it.
iss_type_write() {
  iss_gql "$1" "$2" "$3" -f query="$ISS_DOC_SET_TYPE" -f issueId="$5" -f issueTypeId="$6" || iss_gql_fail
  iss_lookup "$1" "$2" "$3" "$4" "issueType { id name }"
  [ "$(iss_jq '.issueType.id // empty')" = "$6" ] ||
    iss_err_write_not_landed type "$(iss_ref "$1" "$2" "$3" "$4")" "$7" "$(iss_jq '.issueType.name // "(none)"')"
}

# ---------------------------------------------------------------------------
# Relationships.
# ---------------------------------------------------------------------------

# iss_blocked_by_edge <add|remove> <blocked-operand> <blocker-operand>
#                     <blocked|blocker>
# Resolves both operands, reads the edge from the named side, and adds or
# removes it unless it already is in the requested state; then re-reads the
# side and aborts when the edge is not in the requested state. Sets
# EDGE_BLOCKED and EDGE_BLOCKER (display references) and leaves the named
# side, with its url, in ISS_ISSUE. Returns 1 when the edge already was in the
# requested state.
iss_blocked_by_edge() {
  local action=$1 side=$4 bh bo br bn xh xo xr xn blocked_id blocker_id side_sel list want present doc sref
  iss_operand "$2"
  bh=$OP_HOST
  bo=$OP_OWNER
  br=$OP_REPO
  bn=$OP_NUMBER
  iss_operand "$3"
  xh=$OP_HOST
  xo=$OP_OWNER
  xr=$OP_REPO
  xn=$OP_NUMBER
  EDGE_BLOCKED=$(iss_ref "$bh" "$bo" "$br" "$bn")
  EDGE_BLOCKER=$(iss_ref "$xh" "$xo" "$xr" "$xn")
  if [ "$side" = blocked ]; then
    list=blockedBy
    iss_lookup "$xh" "$xo" "$xr" "$xn" id
    blocker_id=$(iss_jq .id)
    side_sel="id url $(iss_conn blockedBy)"
    iss_lookup "$bh" "$bo" "$br" "$bn" "$side_sel"
    blocked_id=$(iss_jq .id)
    want=$blocker_id
  else
    list=blocking
    iss_lookup "$bh" "$bo" "$br" "$bn" id
    blocked_id=$(iss_jq .id)
    side_sel="id url $(iss_conn blocking)"
    iss_lookup "$xh" "$xo" "$xr" "$xn" "$side_sel"
    blocker_id=$(iss_jq .id)
    want=$blocked_id
  fi
  present=$(iss_jq --arg w "$want" --arg l "$list" "any(.[\$l].nodes[]; .id == \$w)")
  if { [ "$action" = add ] && [ "$present" = true ]; } || { [ "$action" = remove ] && [ "$present" != true ]; }; then
    return 1
  fi
  if [ "$action" = add ]; then doc=$ISS_DOC_ADD_BLOCKED_BY; else doc=$ISS_DOC_REMOVE_BLOCKED_BY; fi
  iss_gql "$bh" "$bo" "$br" -f query="$doc" -f issueId="$blocked_id" -f blockingIssueId="$blocker_id" || iss_gql_fail
  if [ "$side" = blocked ]; then
    iss_lookup "$bh" "$bo" "$br" "$bn" "$side_sel"
    sref=$EDGE_BLOCKED
  else
    iss_lookup "$xh" "$xo" "$xr" "$xn" "$side_sel"
    sref=$EDGE_BLOCKER
  fi
  present=$(iss_jq --arg w "$want" --arg l "$list" "any(.[\$l].nodes[]; .id == \$w)")
  if [ "$action" = add ] && [ "$present" != true ]; then
    iss_err_write_not_landed "the blocked-by edge" "$sref" "blocked by $EDGE_BLOCKER" "no such edge"
  fi
  if [ "$action" = remove ] && [ "$present" = true ]; then
    iss_err_write_not_landed "the blocked-by edge" "$sref" "not blocked by $EDGE_BLOCKER" "the edge still present"
  fi
}

readonly ISS_SEL_PARENT='id url parent { id number url repository { nameWithOwner } }'

# iss_add_sub_issue <parent-operand> <child-operand>: the body of
# /issue-set-parent and /issue-set-child. Prints the verb's output.
iss_add_sub_issue() {
  local ph po pr pn ch co cr cn parent_id parent_url child_id cur_id cur_num cur_nwo cref pref
  iss_operand "$1"
  ph=$OP_HOST
  po=$OP_OWNER
  pr=$OP_REPO
  pn=$OP_NUMBER
  iss_operand "$2"
  ch=$OP_HOST
  co=$OP_OWNER
  cr=$OP_REPO
  cn=$OP_NUMBER
  pref=$(iss_ref "$ph" "$po" "$pr" "$pn")
  cref=$(iss_ref "$ch" "$co" "$cr" "$cn")
  iss_lookup "$ph" "$po" "$pr" "$pn" "id url"
  parent_id=$(iss_jq .id)
  parent_url=$(iss_jq .url)
  iss_lookup "$ch" "$co" "$cr" "$cn" "$ISS_SEL_PARENT"
  child_id=$(iss_jq .id)
  cur_id=$(iss_jq '.parent.id // empty')
  if [ "$cur_id" = "$parent_id" ]; then
    printf 'Issue %s is already a sub-issue of %s; no change.\n' "$cref" "$pref"
    return 0
  fi
  if [ -n "$cur_id" ]; then
    cur_num=$(iss_jq .parent.number)
    cur_nwo=$(iss_jq .parent.repository.nameWithOwner)
    iss_die "issue \`$cref\` already has parent \`$(iss_ref_nwo "$ch" "$cur_nwo" "$cur_num")\`; remove it first with \`/issue-unset-parent $cref\` before setting a new parent"
  fi
  iss_gql "$ch" "$po" "$pr" -f query="$ISS_DOC_ADD_SUB_ISSUE" -f parentId="$parent_id" -f childId="$child_id" || iss_gql_fail
  iss_lookup "$ch" "$co" "$cr" "$cn" "$ISS_SEL_PARENT"
  cur_id=$(iss_jq '.parent.id // empty')
  [ "$cur_id" = "$parent_id" ] || iss_err_write_not_landed "the parent" "$cref" "$pref" "${cur_id:-(none)}"
  printf 'Linked issue %s as a sub-issue of %s.\n%s\n' "$cref" "$pref" "$parent_url"
}

# iss_remove_sub_issue <host> <owner> <repo> <child-number> <child-id>
# <parent-id> <child-ref> <parent-ref> <parent-owner>/<parent-repo>: remove
# the edge, then re-read the child and abort when it still has that parent.
iss_remove_sub_issue() {
  local cur_id
  iss_gql "$1" "${9%%/*}" "${9#*/}" -f query="$ISS_DOC_REMOVE_SUB_ISSUE" -f parentId="$6" -f childId="$5" || iss_gql_fail
  iss_lookup "$1" "$2" "$3" "$4" "$ISS_SEL_PARENT"
  cur_id=$(iss_jq '.parent.id // empty')
  [ "$cur_id" != "$6" ] || iss_err_write_not_landed "the parent" "$7" "(none)" "$8"
}

# ---------------------------------------------------------------------------
# Board listing: /issue-list's reads of a board -- the configured one, or one
# named by owner and number -- and its views, fields and items.
# ---------------------------------------------------------------------------

# The issue fields a board listing reads from each item's content: what
# iss_slot_read reads for every slot kind but the board's own, which come from
# the item, and each blocker's state.
ISS_SEL_LIST_ISSUE="number title state repository { nameWithOwner }
$ISS_SEL_LABELS
$(iss_conn assignees)
$(iss_conn blockedBy)
$ISS_SEL_ISSUE_FIELDS"
readonly ISS_SEL_LIST_ISSUE

# The board-listing lookups, each printing its document: one board's views with
# their filter and sort fields, and the board's items that $search selects.
# Each paged connection reads the page after $after.
iss_doc_board_views() {
  printf '%s' "query(\$project: ID!, \$after: String) {
  node(id: \$project) {
    ... on ProjectV2 {
      views(first: $ISS_PAGE_SIZE, after: \$after) {
        pageInfo { hasNextPage endCursor }
        nodes {
          number name filter
          sortByFields(first: $ISS_PAGE_SIZE) {
            nodes {
              direction
              field {
                ... on ProjectV2FieldCommon { id name dataType }
                ... on ProjectV2SingleSelectField { options { id } }
              }
            }
          }
        }
      }
    }
  }
}"
}

iss_doc_board_items() {
  printf '%s' "query(\$project: ID!, \$search: String!, \$after: String) {
  node(id: \$project) {
    ... on ProjectV2 {
      items(first: $ISS_PAGE_SIZE, after: \$after, query: \$search) {
        pageInfo { hasNextPage endCursor }
        nodes {
          id
          $(iss_conn fieldValues)
          content { __typename ... on Issue { $ISS_SEL_LIST_ISSUE } }
        }
      }
    }
  }
}"
}

readonly ISS_DOC_BOARD_FIELD="query(\$field: ID!) {
  node(id: \$field) { ... on ProjectV2FieldCommon { name } }
}"

# iss_node_not_found: whether the last failed iss_gql call failed because the
# ID its top-level node(id:) named resolves to nothing -- GitHub's NOT_FOUND on
# the path ["node"]. Any other failure, whatever its message says, is not.
iss_node_not_found() {
  [ "$(printf '%s' "$ISS_GQL_OUT" | jq -r 'any(.errors[]?; .type == "NOT_FOUND" and .path == ["node"])' 2>/dev/null)" = true ]
}

# iss_board_field_key <host> <board-owner> <project-id> <field-id>: print the
# key the board's filter grammar names the field by: its name on the board,
# lowercased, each space a "-". GitHub's items(query:) matches such a key
# without regard to case, and matches no item on the name spelled with its
# spaces, quoted or not. Aborts when the call fails or the field no longer
# resolves. Callers run it in a command substitution and exit on a non-zero
# status, which is an abort already reported on stderr.
iss_board_field_key() {
  local name
  if ! iss_gql "$1" "$2" '' -f query="$ISS_DOC_BOARD_FIELD" -f field="$4"; then
    iss_node_not_found && iss_err_stale_project_field "$4" "$3"
    iss_gql_fail
  fi
  name=$(printf '%s' "$ISS_GQL_OUT" | jq -r '.data.node.name // empty')
  [ -n "$name" ] || iss_err_stale_project_field "$4" "$3"
  printf '%s' "$name" | jq -Rr 'ascii_downcase | gsub(" "; "-")'
}

# iss_board_nodes <host> <board-owner> <project-id> <doc> <connection>
# [<gh args...>]: run <doc> against the board, page its <connection> to the
# end, and set ISS_BOARD_NODES to every node, in the order the pages return
# them, as one JSON array. Aborts when a call fails or the board does not
# resolve.
iss_board_nodes() {
  local host=$1 owner=$2 project=$3 doc=$4 conn=$5 page cursor=
  shift 5
  ISS_BOARD_NODES=[]
  while :; do
    if [ -n "$cursor" ]; then
      iss_gql "$host" "$owner" '' -f query="$doc" -f project="$project" "$@" -f after="$cursor"
    else
      iss_gql "$host" "$owner" '' -f query="$doc" -f project="$project" "$@"
    fi || {
      iss_node_not_found && iss_err_stale_project "$project" "$host"
      iss_gql_fail
    }
    page=$(printf '%s' "$ISS_GQL_OUT" | jq -c --arg c "$conn" '.data.node[$c] // empty')
    [ -n "$page" ] || iss_err_stale_project "$project" "$host"
    # Through stdin rather than --argjson: a large board outgrows the
    # argument-length limit.
    ISS_BOARD_NODES=$(printf '%s\n%s\n' "$ISS_BOARD_NODES" "$page" | jq -cs '.[0] + .[1].nodes')
    [ "$(printf '%s' "$page" | jq -r .pageInfo.hasNextPage)" = true ] || return 0
    cursor=$(printf '%s' "$page" | jq -r .pageInfo.endCursor)
  done
}

# iss_board_by_number <host> <owner> <number>: resolve board <number> of
# <owner>, an organization or a user, setting ISS_BOARD_ID to its node ID and
# ISS_BOARD_FIELDS to every field it has, as a JSON array of { id, name,
# dataType }, a single-select field's carrying its options too. Aborts when no
# such board exists or a call fails.
iss_board_by_number() {
  local host=$1 owner=$2 number=$3 page cursor=
  if ! iss_gql "$host" "$owner" '' -f query="$(iss_doc_discover_project)" -F number="$number"; then
    [ "$(printf '%s' "$ISS_GQL_OUT" | jq -r 'any(.errors[]?; .type == "NOT_FOUND")' 2>/dev/null)" != true ] ||
      iss_err_no_board "$host" "$owner" "$number"
    iss_gql_fail
  fi
  ISS_BOARD_ID=$(printf '%s' "$ISS_GQL_OUT" | jq -r '.data.repositoryOwner.projectV2.id // empty')
  [ -n "$ISS_BOARD_ID" ] || iss_err_no_board "$host" "$owner" "$number"
  ISS_BOARD_FIELDS=[]
  while :; do
    if [ -n "$cursor" ]; then
      iss_gql "$host" "$owner" '' -f query="$(iss_doc_discover_fields)" -F number="$number" -f after="$cursor"
    else
      iss_gql "$host" "$owner" '' -f query="$(iss_doc_discover_fields)" -F number="$number"
    fi || iss_gql_fail
    page=$(printf '%s' "$ISS_GQL_OUT" | jq -c '.data.repositoryOwner.projectV2.fields // empty')
    [ -n "$page" ] || iss_die "the fields of project \`$number\` of \`$owner\` came back empty"
    ISS_BOARD_FIELDS=$(printf '%s\n%s\n' "$ISS_BOARD_FIELDS" "$page" | jq -cs '.[0] + .[1].nodes')
    [ "$(printf '%s' "$page" | jq -r .pageInfo.hasNextPage)" = true ] || return 0
    cursor=$(printf '%s' "$page" | jq -r .pageInfo.endCursor)
  done
}

# iss_board_views <host> <board-owner> <project-id>: set ISS_BOARD_NODES to
# every view of the board, as a JSON array of { number, name, filter,
# sortByFields }.
iss_board_views() {
  iss_board_nodes "$1" "$2" "$3" "$(iss_doc_board_views)" views
}

# iss_board_items <host> <board-owner> <project-id> <query>: set
# ISS_BOARD_ITEMS to the board's items that <query> selects, in the order the
# items connection returns them, as a JSON array of issue objects shaped as
# iss_lookup leaves ISS_ISSUE, so iss_slot_read reads them: the item's content,
# with the item itself as its one project item. An item whose content or field
# values run past one page is read again whole with iss_lookup, so no list is
# truncated.
iss_board_items() {
  local host=$1 project=$3 i nwo number
  iss_board_nodes "$host" "$2" "$project" "$(iss_doc_board_items)" items -f search="$4"
  ISS_BOARD_ITEMS=$(printf '%s' "$ISS_BOARD_NODES" | jq -c --arg p "$project" \
    '[.[] | . as $it | ($it.content // {}) + {projectItems: {nodes: [{id: $it.id, project: {id: $p}, fieldValues: $it.fieldValues}]}}]')
  for i in $(printf '%s' "$ISS_BOARD_ITEMS" | jq -r '
    to_entries[]
    | select([.value.labels, .value.assignees, .value.blockedBy, .value.issueFieldValues,
              .value.projectItems.nodes[0].fieldValues] | any(.pageInfo.hasNextPage? == true))
    | .key'); do
    nwo=$(printf '%s' "$ISS_BOARD_ITEMS" | jq -r --argjson i "$i" '.[$i].repository.nameWithOwner')
    number=$(printf '%s' "$ISS_BOARD_ITEMS" | jq -r --argjson i "$i" '.[$i].number')
    iss_lookup "$host" "${nwo%%/*}" "${nwo#*/}" "$number" "$ISS_SEL_LIST_ISSUE $ISS_SEL_PROJECT_ITEMS"
    ISS_BOARD_ITEMS=$(printf '%s\n%s\n' "$ISS_BOARD_ITEMS" "$ISS_ISSUE" | jq -cs --argjson i "$i" '.[1] as $issue | .[0] | .[$i] = $issue')
  done
}

# ---------------------------------------------------------------------------
# User-config reads.
# ---------------------------------------------------------------------------

# iss_user_config_get <path> <writer-skill> <key>: print the key's value from
# a user-config file. Returns 3 when the file or the key is absent; aborts on
# a file that predates versioning or is stale. Callers run it in a command
# substitution, where that abort arrives as exit status 1.
iss_user_config_get() {
  local path=$1 skill=$2 key=$3 text fm version
  [ -f "$path" ] || return 3
  text=$(cat "$path")
  fm=$(iss_frontmatter "$text") || iss_err_user_config_absent "$path" "$skill"
  version=$(iss_fm_get "$fm" schema-version) || iss_err_user_config_absent "$path" "$skill"
  iss_is_digits "$version" || iss_err_user_config_absent "$path" "$skill"
  [ "$version" -ge "$ISS_USER_CONFIG_SCHEMA" ] || iss_err_user_config_stale "$path" "$skill" "$version"
  iss_fm_get "$fm" "$key" || return 3
}

# iss_user_config_value <key> [global-only]: print the key's value from the
# repo-level user-config, else from the user-global one; a file that sets the
# key to an empty value counts as not setting it. The repo-level file is read
# only when ISS_REPO_ROOT is set, and not at all with global-only. Returns 3
# when neither file sets the key. Callers run it in a command substitution
# and exit on any other non-zero status, which is an abort already reported
# on stderr.
iss_user_config_value() {
  local key=$1 v rc
  if [ "${2:-}" != global-only ] && [ -n "${ISS_REPO_ROOT:-}" ]; then
    v=$(iss_user_config_get "$ISS_REPO_ROOT/.issues/user-config.md" /user-config "$key")
    rc=$?
    [ "$rc" -eq 0 ] || [ "$rc" -eq 3 ] || exit 1
    if [ "$rc" -eq 0 ] && [ -n "$v" ]; then
      printf '%s' "$v"
      return 0
    fi
  fi
  v=$(iss_user_config_get "${XDG_CONFIG_HOME:-$HOME/.config}/issues/user-config.md" /global-user-config "$key")
  rc=$?
  [ "$rc" -eq 0 ] || [ "$rc" -eq 3 ] || exit 1
  if [ "$rc" -eq 0 ] && [ -n "$v" ]; then
    printf '%s' "$v"
    return 0
  fi
  return 3
}

# iss_default_assignee <host> [global-only]: default-assignee as
# iss_user_config_value resolves it, else the user gh is authenticated as on
# <host>. Callers run it in a command substitution and exit on a non-zero
# status, which is an abort already reported on stderr.
iss_default_assignee() {
  local v rc
  v=$(iss_user_config_value default-assignee "${2:-}")
  rc=$?
  case "$rc" in
    0)
      printf '%s' "$v"
      return 0
      ;;
    3) ;;
    *) exit 1 ;;
  esac
  iss_viewer_login "$1"
}

# iss_branch_prefix: print the "mode:" and "prefix:" lines for
# ISS_BRANCH_PREFIX_MODE, taking the prefix from the user-config key the mode
# names as iss_user_config_value resolves it. Aborts on a mode outside
# none/initials/name, and on a key that is unset or whose value contains "/"
# or whitespace.
iss_branch_prefix() {
  local mode=$ISS_BRANCH_PREFIX_MODE key value
  case "$mode" in
    none)
      printf 'mode: none\nprefix:\n'
      return 0
      ;;
    initials) key=branch-prefix-initials ;;
    name) key=branch-prefix-name ;;
    *) iss_err_branch_prefix_mode "$mode" ;;
  esac
  value=$(iss_user_config_value "$key")
  case "$?" in
    0) ;;
    3) iss_err_branch_prefix_unset "$key" ;;
    *) exit 1 ;;
  esac
  case "$value" in
    */* | *[[:space:]]*) iss_err_branch_prefix_invalid "$key" "$value" ;;
  esac
  printf 'mode: %s\nprefix: %s/\n' "$mode" "$value"
}

# iss_viewer_login <host>: print the login of the user gh is authenticated as
# on <host>. Callers run it in a command substitution and exit on a non-zero
# status, which is an abort already reported on stderr.
iss_viewer_login() {
  local login
  { login=$(iss_rest "$1" user --jq .login) && [ -n "$login" ]; } ||
    iss_die "could not resolve the authenticated GitHub user${1:+ on \`$1\`}"
  printf '%s' "$login"
}
