# shellcheck shell=bash
#
# cr-common.sh -- sourced by bin/cr and bin/cr-plugin-override: the account
# name rule, the prerequisite check, the plugin override paths and the read
# of an account's gh token. Nothing here prints on stderr or exits, so each
# script words its own refusal. Runs under the bash 3.2 macOS ships.

# valid_account <name> -- whether <name> can name an account. `default`
# names the override set of a launch without --as, and `backup` would make
# ~/.claude.backup an account. The letters are spelled out because a bracket
# range can follow the locale's collation. hooks/cr-resolver and
# bin/cr-account-links apply the same rule, so a change here belongs there
# too.
valid_account() {
  case "$1" in
    '' | backup | default | *[!abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-]*) return 1 ;;
  esac
  return 0
}

# missing_prerequisites <tool>… -- set MISSING to what is missing, each
# followed by `; `: HOME when it is unset or empty, each <tool> not on PATH,
# and mikefarah yq v4 or higher when the yq on PATH is another. Empty when
# nothing is. hooks/cr-resolver makes the same checks with the same wording,
# so a change here belongs there too.
missing_prerequisites() {
  local tool version re='mikefarah.* version v?([0-9]+)'
  MISSING=
  [ -n "${HOME-}" ] || MISSING="HOME is not set; "
  for tool in "$@"; do
    command -v "$tool" >/dev/null 2>&1 || MISSING="$MISSING$tool is not on PATH; "
  done
  if command -v yq >/dev/null 2>&1; then
    version=$(yq --version 2>&1)
    if ! [[ $version =~ $re ]] || [ "${BASH_REMATCH[1]}" -lt 4 ]; then
      MISSING="${MISSING}yq is not mikefarah yq v4 or higher: $version; "
    fi
  fi
}

# overrides_path <account> -- print the plugin override set of <account>,
# `default`'s when it is empty. hooks/cr-resolver builds the same path, so a
# change here belongs there too.
overrides_path() {
  printf '%s\n' "${XDG_STATE_HOME:-$HOME/.local/state}/cc-tools/plugin-overrides/${1:-default}"
}

# overrides_cache_path <account> -- print the directory holding the cache
# repositories of <account>, `default`'s when it is empty.
overrides_cache_path() {
  printf '%s\n' "${XDG_STATE_HOME:-$HOME/.local/state}/cc-tools/plugin-overrides-cache/${1:-default}"
}

# account_gh_token <account> -- when <account> has a gh keychain, export the
# token in it as GH_TOKEN, which gh takes over an inherited GITHUB_TOKEN.
# Returns 2, changing no token, when it has none, and 1 when the read fails
# or yields an empty token. Sets KEYCHAIN to the keychain's path either way.
account_gh_token() {
  local token
  KEYCHAIN="$HOME/.claude.$1/gh/$1.keychain-db"
  [ -e "$KEYCHAIN" ] || return 2
  token=$(security find-generic-password -s cr-gh:github.com -a "$1" -w "$KEYCHAIN" 2>/dev/null) || return 1
  [ -n "$token" ] || return 1
  export GH_TOKEN="$token"
}
