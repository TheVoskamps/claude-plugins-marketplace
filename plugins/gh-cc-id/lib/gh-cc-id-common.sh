# shellcheck shell=bash
#
# gh-cc-id-common.sh -- functions the gh-cc-id executables share. Sourced,
# never run: the executable sets PROG, its own name, before sourcing it.
# Runs under the bash 3.2 macOS ships, and calls nothing outside bash
# until a function below needs it, so an executable can source it before
# it checks its tools.

readonly LETTERS=ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz
readonly UPPER=ABCDEFGHIJKLMNOPQRSTUVWXYZ
readonly LOWER=abcdefghijklmnopqrstuvwxyz
readonly DIGITS=0123456789

# die <status> <message> -- print <message> on stderr and exit <status>.
die() {
  printf '%s: %s\n' "$PROG" "$2" >&2
  exit "$1"
}

# flag_value <argument> -- set VALUE to the value of a --<flag>=<value>
# argument, and exit 2 naming the flag when it carries no value.
flag_value() {
  case "$1" in
    *=?*) VALUE=${1#*=} ;;
    *) die 2 "${1%%=*} needs a value" ;;
  esac
}

# lower <text> -- print <text> with its ASCII letters in lower case and every
# other byte as it stands. tr runs in the C locale, since in a UTF-8 one it
# stops at the first byte that is not UTF-8 and drops the rest.
lower() {
  printf '%s' "$1" | LC_ALL=C tr "$UPPER" "$LOWER"
}

# normal_host <host> -- print <host> as gh's repositories carry one: a
# leading www. dropped, then in lower case, so a WWW. stays.
normal_host() {
  lower "${1#www.}"
}

# grant_host <host> -- print the host a grant is compared on: <host> in lower
# case, then, until neither changes it, a leading www. dropped and a host
# under github.com taken as github.com, one under github.localhost as
# github.localhost, and one under ghe.com as its last label before ghe.com
# followed by .ghe.com. Every host normal_host or the gh shim's auth_host
# prints for a host prints here as that host does, so a grant written for a
# pull-request reference and a gh call about that pull request agree on the
# host whichever of the two the gh shim derived.
grant_host() {
  local h before=''
  h=$(lower "$1")
  while [ "$h" != "$before" ]; do
    before=$h
    h=${h#www.}
    case "$h" in
      *.github.com) h=github.com ;;
      *.github.localhost) h=github.localhost ;;
      *.*.ghe.com)
        h=${h%.ghe.com}
        h=${h##*.}.ghe.com
        ;;
    esac
  done
  printf '%s\n' "$h"
}

# valid_label <label> -- whether <label> is ASCII letters, digits and
# hyphens, neither beginning nor ending with a hyphen.
valid_label() {
  case "$1" in
    '' | -* | *- | *[!$LETTERS$DIGITS-]*) return 1 ;;
  esac
  return 0
}

# valid_role <role> -- whether <role> is contributor or approver.
valid_role() {
  case "$1" in
    contributor | approver) return 0 ;;
  esac
  return 1
}

# ref_accepts <repository> -- whether `github-ref repo` accepts
# <repository>. Only its exit 2 is a refusal; on any other failure, such as
# a prerequisite github-ref finds missing, exit 1 below github-ref's
# stderr.
ref_accepts() {
  local rc=0 err
  err=$(github-ref repo -- "$1" 2>&1 >/dev/null) || rc=$?
  case "$rc" in
    0) return 0 ;;
    2) return 1 ;;
  esac
  [ -z "$err" ] || printf '%s\n' "$err" >&2
  die 1 "github-ref repo failed (exit $rc)"
}

# valid_owner <host> <owner> -- whether github-ref accepts <host> and
# <owner>, which it checks only alongside a repository name; exits as
# ref_accepts does.
valid_owner() {
  case "$1$2" in
    '' | */*) return 1 ;;
  esac
  ref_accepts "$1/$2/x"
}

# need <tool>... -- exit 1 naming the first tool absent from PATH.
need() {
  local tool
  for tool in "$@"; do
    command -v "$tool" >/dev/null 2>&1 || die 1 "$tool is not on PATH"
  done
}

# path_without_shim <shim-dir> -- print PATH without each directory holding
# a gh-cc-id shim: one with an executable gh in it and a gh-cc-id-session-env
# in the bin/ beside it, whichever installed version it belongs to, and one
# whose gh or git is the same file as <shim-dir>'s, such as a link to it.
path_without_shim() {
  local rest=$PATH: dir out=
  while [ -n "$rest" ]; do
    dir=${rest%%:*}
    rest=${rest#*:}
    [ -x "$dir/gh" ] && [ -x "$dir/../bin/gh-cc-id-session-env" ] && continue
    [ "$dir/gh" -ef "$1/gh" ] || [ "$dir/git" -ef "$1/git" ] && continue
    out=$out:$dir
  done
  printf '%s\n' "${out#:}"
}

# find_github_ref <plugin-root> -- when github-ref is not on PATH, append to
# PATH the bin/ of the github-tools plugin this plugin goes with, or return
# 1 when it finds none there.
# Claude Code puts a plugin's bin/ on the Bash tool's PATH alone, so a hook
# and a command run before the session exists find it this way. The
# layouts are a marketplace checkout's, <plugins>/<plugin>, the plugin
# cache's, <plugins>/cache/<marketplace>/<plugin>/<version>, and a plugin
# override set's, <set>/<plugin>, where each plugin's folder holds the marker
# .cr-plugin-override.yml that cc-tools' cr-plugin-override writes. An
# override takes the github-tools of its set, and when the set holds none,
# the one in the cache of the marketplace thevoskamps under
# ${CLAUDE_CONFIG_DIR:-$HOME/.claude}/plugins. The cache can
# hold several versions, so there the version is the one
# <plugins>/installed_plugins.json records for github-tools@<marketplace>:
# that of the entry whose projectPath is the working directory or holds it,
# the longest such path first, else that of the user-scope entry. Needs yq
# for the cache only.
find_github_ref() {
  local mkt cache file line scope path version best='' best_len=-1 len
  command -v github-ref >/dev/null 2>&1 && return 0
  if [ -x "$1/../github-tools/bin/github-ref" ]; then
    PATH=$PATH:$1/../github-tools/bin
    return 0
  fi
  if [ -e "$1/.cr-plugin-override.yml" ]; then
    [ ! -e "$1/../github-tools" ] || return 1
    mkt=thevoskamps
    file=${CLAUDE_CONFIG_DIR:-$HOME/.claude}/plugins/installed_plugins.json
    cache=${file%/*}/cache/$mkt
  else
    file=$1/../../../../installed_plugins.json
    cache=$1/../..
    mkt=$(cd "$cache" 2>/dev/null && pwd) || return 1
    mkt=${mkt##*/}
  fi
  [ -f "$file" ] && command -v yq >/dev/null 2>&1 || return 1
  while IFS= read -r line; do
    scope=${line%%|*}
    line=${line#*|}
    path=${line%|*}
    version=${line##*|}
    if [ "$scope" = user ]; then
      len=0
    else
      case "$path" in
        '') continue ;;
      esac
      case "$PWD/" in
        "${path%/}/"*) len=$((${#path} + 1)) ;;
        *) continue ;;
      esac
    fi
    [ "$len" -gt "$best_len" ] || continue
    best=$version
    best_len=$len
  done <<<"$(K="github-tools@$mkt" yq eval -p=json \
    '.plugins[strenv(K)] // [] | .[] | (.scope // "") + "|" + (.projectPath // "") + "|" + (.version // "")' \
    "$file" 2>/dev/null)"
  case "$best" in
    '' | . | .. | */*) return 1 ;;
  esac
  [ -x "$cache/github-tools/$best/bin/github-ref" ] || return 1
  PATH=$PATH:$cache/github-tools/$best/bin
}

# ref_path <plugin-root> -- set PATH to PATH without the directories
# path_without_shim drops for the shim/ of <plugin-root>, and put github-ref
# on it; return 1 when there is none. With GH_CC_ID_GITHUB_REF_DIR set, the
# github-ref is the one in that directory, which goes first on PATH unless
# github-ref already resolves to it. Otherwise github-ref is looked up as
# find_github_ref does, and GH_CC_ID_GITHUB_REF_DIR is exported as the
# absolute directory it was found in. The shims and the mint command each
# call this, so a program either shim starts, directly or through git, uses
# the github-ref the shim found, whatever its working directory, rather than
# running find_github_ref again.
ref_path() {
  local found
  PATH=$(path_without_shim "$1/shim")
  if [ -n "${GH_CC_ID_GITHUB_REF_DIR-}" ]; then
    [ -x "$GH_CC_ID_GITHUB_REF_DIR/github-ref" ] || return 1
    [ "$(command -v github-ref)" -ef "$GH_CC_ID_GITHUB_REF_DIR/github-ref" ] ||
      PATH=$GH_CC_ID_GITHUB_REF_DIR:$PATH
    return 0
  fi
  find_github_ref "$1" || return 1
  found=$(command -v github-ref)
  case "$found" in
    */*) found=${found%/*} ;;
    *) found=. ;;
  esac
  GH_CC_ID_GITHUB_REF_DIR=$(CDPATH='' cd -- "$found" 2>/dev/null && pwd) || return 1
  export GH_CC_ID_GITHUB_REF_DIR
}

# retry_wait <n> -- sleep before the <n>th retry, from 1, of a call that
# failed for a transient cause: 2, 4 and 8 seconds. Return 1 with no wait
# when <n> is past the last retry.
retry_wait() {
  [ "$1" -le 3 ] || return 1
  sleep $((1 << $1))
}

# transient <file> -- whether the stderr in <file> names a transient cause:
# a connection error, a timeout, an HTTP 5xx or 429 status, or a rate limit.
# Each pattern is a phrase git, ssh, curl or gh prints for one, never a word
# alone, so a failure whose stderr merely quotes such a word, as a pathspec
# or a count can, is not one. An HTTP status counts only after HTTP, as gh
# and git's `RPC failed; HTTP 502` print it, or after curl's `The requested
# URL returned error:`.
transient() {
  grep -Eiq \
    -e 'connection (refused|reset|timed out|was reset|closed by)|could not resolve host|couldn.t connect to server' \
    -e 'failed to connect to|error connecting to|network is unreachable|unexpected disconnect while reading sideband' \
    -e 'remote end hung up unexpectedly|(^|[^a-z])early eof|tls handshake timeout' \
    -e '(operation|request) timed out|i/o timeout|context deadline exceeded|client\.timeout exceeded|gateway time-?out' \
    -e '(^|[^a-z0-9_])http(/[0-9.]+)? (5[0-9][0-9]|429)([^0-9]|$)|requested url returned error: (5[0-9][0-9]|429)([^0-9]|$)' \
    -e '(api|secondary) rate limit|rate limit exceeded' \
    "$1"
}

# attempt <stderr-file> <command>... -- run <command> with the caller's stdin
# and stdout and its stderr in <stderr-file>, then print that file on stderr,
# and return the command's exit status. The stderr reaches the caller once the
# command exits rather than as it is written: a pipe to the caller would keep
# this waiting for every process the command leaves holding its stderr, such
# as an ssh ControlPersist master. ATTEMPT_ERR names <stderr-file> while the
# command runs, for relay_on_signal.
attempt() {
  local rc
  ATTEMPT_ERR=$1
  shift
  "$@" 2>"$ATTEMPT_ERR"
  rc=$?
  cat "$ATTEMPT_ERR" >&2
  ATTEMPT_ERR=
  return "$rc"
}

# relay_on_signal -- on SIGHUP, SIGINT or SIGTERM, print the stderr of the
# command an attempt is running, then die by that signal. Bash runs the trap
# once that command exits, so the caller gets what it wrote and a status of
# 128 plus the signal's number.
relay_on_signal() {
  trap 'relay_signal HUP' HUP
  trap 'relay_signal INT' INT
  trap 'relay_signal TERM' TERM
}

# relay_signal <signal> -- relay_on_signal's trap for <signal>.
relay_signal() {
  [ -z "${ATTEMPT_ERR-}" ] || cat "$ATTEMPT_ERR" >&2
  ATTEMPT_ERR=
  trap - "$1"
  kill -"$1" "$$"
}

# session_cache <kind> <text> -- print the path of the file of mode 600 that
# holds this session's <kind> lookup of <text>, named by the text's SHA-256
# under
# ${XDG_STATE_HOME:-$HOME/.local/state}/gh-cc-id/<kind>/<GH_CC_ID_SESSION>/,
# and return 1 when openssl cannot hash it.
session_cache() {
  local key
  key=$(printf '%s' "$2" | openssl dgst -sha256 -r) || return 1
  printf '%s\n' "${XDG_STATE_HOME:-$HOME/.local/state}/gh-cc-id/$1/$GH_CC_ID_SESSION/${key%% *}"
}

# cache_write <file> <line> -- write <line> to <file>, mode 600, through a
# temporary file renamed over it, so a reader never sees a partial one. When
# the write or the rename fails, the temporary file is removed.
cache_write() {
  (
    umask 077
    mkdir -p "${1%/*}" &&
      tmp=$(mktemp "${1%/*}/.cache.XXXXXX") || exit 1
    if ! { printf '%s\n' "$2" >"$tmp" && mv -f "$tmp" "$1"; }; then
      rm -f "$tmp"
      exit 1
    fi
  ) 2>/dev/null
}

# need_yq -- exit 1 unless the yq on PATH is mikefarah yq v4 or higher.
need_yq() {
  local version
  command -v yq >/dev/null 2>&1 || die 1 "yq is not on PATH; mikefarah yq v4 or higher is needed"
  version=$(yq --version 2>&1)
  [[ $version =~ mikefarah/yq.*version\ v?([4-9]|[1-9][0-9]+)\. ]] ||
    die 1 "the yq on PATH is not mikefarah yq v4 or higher: $version"
}

# json <expression> -- the expression's value over the JSON on stdin,
# empty when yq cannot evaluate it.
json() {
  yq eval -p=json "$1" - 2>/dev/null
}

# api_base <host> -- set API to the REST API base for <host>, and exit 1
# for a host that is neither github.com nor a <slug>.ghe.com tenant.
api_base() {
  case "$1" in
    github.com) API=https://api.github.com ;;
    *.ghe.com)
      case "${1%.ghe.com}" in
        *.*) die 1 "no API base is known for the host $1" ;;
      esac
      API=https://api.$1
      ;;
    *) die 1 "no API base is known for the host $1" ;;
  esac
}

# b64url -- stdin as unpadded base64url, the encoding of each part of a JWT.
b64url() {
  openssl base64 -A | tr '+/' '-_' | tr -d '='
}

# sign_jwt <app-id> <key-file> -- set JWT to a JWT for the App, valid for
# nine minutes, and exit 1 when openssl cannot sign with <key-file>.
sign_jwt() {
  local now header payload sig
  now=$(date +%s)
  header=$(printf '{"alg":"RS256","typ":"JWT"}' | b64url)
  payload=$(printf '{"iat":%d,"exp":%d,"iss":"%s"}' $((now - 60)) $((now + 540)) "$1" | b64url)
  sig=$(printf '%s.%s' "$header" "$payload" | openssl dgst -sha256 -sign "$2" 2>/dev/null | b64url)
  [ -n "$sig" ] || die 1 "openssl could not sign with the private key $2"
  JWT=$header.$payload.$sig
}

# api_call <method> <path> [<json body>] -- call $API<path>, sending <json
# body> when given, with JWT as the bearer token when it is set, leaving the
# body in BODY and the HTTP status in STATUS, and exit 1 when curl itself
# fails, a call that has not finished in 30 seconds included. The URL and the
# token travel on curl's stdin, so neither appears in an argument list; the
# body carries neither.
api_call() {
  local out data=()
  [ -z "${3-}" ] || data=(-H "Content-Type: application/json" --data "$3")
  out=$(
    {
      [ -z "${JWT-}" ] || printf 'header = "Authorization: Bearer %s"\n' "$JWT"
      printf 'url = "%s%s"\n' "$API" "$2"
    } | curl -sS -K - -X "$1" --connect-timeout 10 --max-time 30 \
      -H "Accept: application/vnd.github+json" \
      -H "X-GitHub-Api-Version: 2022-11-28" \
      ${data[@]+"${data[@]}"} \
      -w '\n%{http_code}' 2>/dev/null
  ) || die 1 "the API call $1 $API$2 failed"
  STATUS=${out##*$'\n'}
  BODY=${out%$'\n'*}
}

# api_failure <call> -- print `<call> answered <STATUS>: <message>`, with
# GitHub's error message from BODY, never the body itself.
api_failure() {
  printf '%s answered %s: %s' "$1" "$STATUS" "$(printf '%s' "$BODY" | json '.message // ""')"
}

# read_app <app-dir> -- read the App directory's app.yml into APP_ID, HOST,
# ORG, ENTERPRISE, KIND, LABEL, ROLE, NAME, SLUG and CLIENT_ID, and set
# KEY_FILE to its private key's path; exit 1 when a field the App needs is
# absent or the key file is missing.
read_app() {
  local file=$1/app.yml field var
  [ -f "$file" ] || die 1 "$file is missing"
  [ "$(yq eval '.["schema-version"]' "$file" 2>/dev/null)" = 1 ] ||
    die 1 "$file is not an app.yml of schema-version 1"
  for field in app-id:APP_ID host:HOST org:ORG enterprise:ENTERPRISE kind:KIND label:LABEL \
    role:ROLE name:NAME slug:SLUG client-id:CLIENT_ID private-key:KEY_FILE; do
    var=${field#*:}
    VALUE=$(F=${field%%:*} yq eval '.[strenv(F)] // ""' "$file" 2>/dev/null)
    printf -v "$var" '%s' "$VALUE"
  done
  case "$APP_ID" in
    '' | 0* | *[!$DIGITS]*) die 1 "$file has no decimal integer app-id" ;;
  esac
  valid_owner "$HOST" "$ORG" || die 1 "$file has no valid host and org"
  case "$KIND" in
    org) ;;
    enterprise) valid_owner "$HOST" "$ENTERPRISE" || die 1 "$file has kind enterprise and no valid enterprise" ;;
    *) die 1 "$file has a kind other than org or enterprise" ;;
  esac
  valid_role "$ROLE" || die 1 "$file has a role other than contributor or approver"
  [ -z "$LABEL" ] || valid_label "$LABEL" || die 1 "$file has an invalid label $LABEL"
  case "$KEY_FILE" in
    '' | */*) die 1 "$file names no private-key file beside it" ;;
  esac
  KEY_FILE=$1/$KEY_FILE
  [ -f "$KEY_FILE" ] && [ -r "$KEY_FILE" ] || die 1 "the private key $KEY_FILE is missing or unreadable"
}

# item_title <kind> <host> <prefix> <label> <role> -- print the title of
# the 1Password item an App is kept in: <kind>:<host>/<prefix>-<label>-<role>,
# or without -<label> for an empty <label>, in lower case.
item_title() {
  lower "$1:$2/$3-${4:+$4-}$5"
}

# op_account <value> -- set OP_USER to the user ID of the one account
# `op account list` reports whose user ID is <value>, or failing that whose
# URL or email matches <value> ignoring case; exit 1 naming the rows when
# none or more than one does.
op_account() {
  local rows matches
  rows=$(op account list --format=json 2>/dev/null) || die 1 "op account list failed"
  matches=$(printf '%s' "$rows" | V=$1 json '.[] | select(.user_uuid == strenv(V)) | .user_uuid + " " + .url + " " + .email')
  [ -n "$matches" ] || matches=$(printf '%s' "$rows" | L=$(lower "$1") json \
    '.[] | select((.url | downcase) == strenv(L) or (.email | downcase) == strenv(L)) | .user_uuid + " " + .url + " " + .email')
  case "$matches" in
    '') die 1 "--account $1 matches no account op reports: $(printf '%s' "$rows" | json '[.[] | .user_uuid + " " + .url + " " + .email] | join(", ")')" ;;
    *$'\n'*) die 1 "--account $1 matches more than one account: $(printf '%s' "$matches" | tr '\n' ';')" ;;
  esac
  OP_USER=${matches%% *}
}

# op_list_accounts -- print the user ID, URL and email of each account `op
# account list` reports, separated by spaces, one account per line; exit 1
# when op fails. The user ID is the value op_account resolves to that one
# account however the URLs and emails overlap.
op_list_accounts() {
  local rows
  rows=$(op account list --format=json 2>/dev/null) || die 1 "op account list failed"
  printf '%s' "$rows" | json '.[] | .user_uuid + " " + .url + " " + .email'
}

# op_list_vaults -- print the ID and name of each vault of OP_USER's
# account, separated by a space, one vault per line; exit 1 when op fails.
# The ID is the value op_vault resolves to that one vault however the names
# repeat.
op_list_vaults() {
  local rows
  rows=$(op vault list --account "$OP_USER" --format=json 2>/dev/null) || die 1 "op vault list failed"
  printf '%s' "$rows" | json '.[] | .id + " " + .name'
}

# op_vault <value> -- set OP_VAULT to the ID of the one vault of OP_USER's
# account whose ID is <value>, or failing that whose name is <value>; exit 1
# naming the vaults when none or more than one is.
op_vault() {
  local rows matches
  rows=$(op vault list --account "$OP_USER" --format=json 2>/dev/null) || die 1 "op vault list failed"
  matches=$(printf '%s' "$rows" | V=$1 json '.[] | select(.id == strenv(V)) | .id')
  [ -n "$matches" ] || matches=$(printf '%s' "$rows" | V=$1 json '.[] | select(.name == strenv(V)) | .id')
  case "$matches" in
    '') die 1 "--vault $1 is not a vault of the account: $(printf '%s' "$rows" | json '[.[] | .id + " " + .name] | join(", ")')" ;;
    *$'\n'*) die 1 "--vault $1 names more than one vault: $(printf '%s' "$matches" | tr '\n' ' ')" ;;
  esac
  OP_VAULT=$matches
}

# op_items -- print the JSON list of the gh-cc-id items in OP_VAULT, and
# exit 1 when op cannot list them.
op_items() {
  op item list --account "$OP_USER" --vault "$OP_VAULT" --tags gh-cc-id --format=json 2>/dev/null ||
    die 1 "op item list failed for the vault $OP_VAULT"
}

# poll <timeout> <command>... -- run <command> every five seconds until it
# returns 0, and return 3 once <timeout> seconds have passed without that.
# <command> runs at least once, and a die inside it ends the executable.
poll() {
  local deadline
  deadline=$(($(date +%s) + $1))
  shift
  while :; do
    "$@" && return 0
    [ $(($(date +%s) + 5)) -le "$deadline" ] || return 3
    sleep 5
  done
}
