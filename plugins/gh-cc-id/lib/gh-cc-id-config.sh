# shellcheck shell=bash
#
# gh-cc-id-config.sh -- read and validate the per-machine config, whose
# format gh-cc-id-app-token-mint describes. Sourced after
# gh-cc-id-common.sh, never run. Runs under the bash 3.2 macOS ships, and
# needs mikefarah yq v4 or higher on PATH, and github-ref there by the time
# read_config is called.

readonly SCHEMA_PIN=2
readonly ROLES="contributor approver"

config_dir=${XDG_CONFIG_HOME:-$HOME/.config}/gh-cc-id
config=$config_dir/config.yml

# bad <message> -- exit 4 naming the config.
bad() {
  die 4 "$config: $1"
}

# query <expression> -- the expression's value over the config, empty when
# yq cannot evaluate it, as when the config is absent or does not parse.
query() {
  yq eval "$1" "$config" 2>/dev/null
}

# file_value <file> <expression> -- set VALUE to the expression's value over
# <file>, empty when yq cannot evaluate it, keeping the value's own trailing
# newlines. The x stops command substitution from stripping them along with
# the one yq prints after every value, so a value such as "contributor\n" is
# never read as contributor.
file_value() {
  VALUE=$(
    yq eval "$2" "$1" 2>/dev/null
    printf x
  )
  VALUE=${VALUE%x}
  VALUE=${VALUE%$'\n'}
}

# query_value <expression> -- file_value over the config.
query_value() {
  file_value "$config" "$1"
}

# is_defined <role> -- whether <role> is, whole, a role some entry defines.
is_defined() {
  local r
  for r in $defined; do
    [ "$r" = "$1" ] && return 0
  done
  return 1
}

# has_role <index> <role> -- whether the entry at <index> defines <role>.
has_role() {
  [ "$(R=$2 query ".identities | to_entries | .[$1].value | has(strenv(R))")" = true ]
}

# names_apps <index> -- whether the entry at <index> names an App.
names_apps() {
  [ -n "${E_MAP[$1]}" ] && { has_role "$1" contributor || has_role "$1" approver; }
}

# read_config -- validate the config, exiting 4 when it is absent, malformed
# or invalid, and 1 where ref_accepts does, and set default_role, count, the
# number of identities entries, and the E_ arrays.
#
# Every entry is read by its index, so no key is ever spliced into a yq
# expression. The E_ arrays hold each entry's key, kind, host and owner in
# lower case, repository, and whether it is a role map. defined collects
# each role some entry defines, as a list of role names separated by
# spaces.
read_config() {
  local schema i j n key kind rest ref shape entry role
  [ -f "$config" ] || bad "no config file"
  [ -r "$config" ] || bad "cannot read the config file"
  [ "$(yq eval-all '[.] | length' "$config" 2>/dev/null)" = 1 ] || bad "malformed YAML, or not one document"
  [ "$(query tag)" = '!!map' ] || bad "malformed: the top level is not a map"

  [ "$(query '.["schema-version"] | tag')" = '!!int' ] || bad "schema-version is absent or not an integer"
  schema=$(query '.["schema-version"]')
  # The !!int tag also admits hex, octal and _-grouped notation, which -ge
  # cannot compare.
  [[ $schema =~ ^-?(0|[1-9][0-9]*)$ ]] || bad "schema-version $schema is not a decimal integer"
  # yq tags a decimal up to 2^64-1 !!int, but test's arithmetic stops at
  # 2^63-1 and fails both comparisons on a larger one.
  if ! [ "$schema" -ge "$SCHEMA_PIN" ] 2>/dev/null; then
    [ "$schema" -lt "$SCHEMA_PIN" ] 2>/dev/null &&
      bad "schema-version $schema is lower than $SCHEMA_PIN, the lowest this reader understands"
    bad "schema-version $schema is too large for this reader to compare"
  fi

  [ "$(query '.["default-role"] | tag')" = '!!str' ] || bad "default-role is absent or not a string"
  query_value '.["default-role"]'
  default_role=$VALUE

  case "$(query '.identities | tag')" in
    '!!map') ;;
    '!!null') ;;
    *) bad "identities is not a map" ;;
  esac
  case "$(query '.["agent-roles"] | tag')" in
    '!!map' | '!!null') ;;
    *) bad "agent-roles is not a map" ;;
  esac

  defined=
  count=$(query '.identities | length')
  i=0
  while [ "$i" -lt "$count" ]; do
    query_value ".identities | to_entries | .[$i].key"
    key=$VALUE
    shape="identities key $key is not repo:<host>/<owner>/<repo>, org:<host>/<owner> or enterprise:<host>/<enterprise>"
    case "$key" in
      *$'\n'*) bad "$shape" ;;
    esac
    kind=${key%%:*}
    rest=${key#*:}
    # An org: or enterprise: key is checked as the repository
    # <host>/<owner>/x, since github-ref checks a host and an owner only
    # alongside a name.
    case "$kind:$rest" in
      repo:*/*/*/*) bad "$shape" ;;
      repo:*/*/*) ref=$rest ;;
      org:*/*/* | enterprise:*/*/*) bad "$shape" ;;
      org:*/* | enterprise:*/*) ref=$rest/x ;;
      *) bad "$shape" ;;
    esac
    ref_accepts "$ref" || bad "$shape"
    E_KEY[i]=$key
    E_KIND[i]=$kind
    E_HOST[i]=$(lower "${rest%%/*}")
    rest=${rest#*/}
    E_OWNER[i]=$(lower "${rest%%/*}")
    E_REPO[i]=
    [ "$kind" = repo ] && E_REPO[i]=${rest#*/}
    j=0
    while [ "$j" -lt "$i" ]; do
      [ "${E_KIND[j]}:${E_HOST[j]}/${E_OWNER[j]}/${E_REPO[j]}" = "$kind:${E_HOST[i]}/${E_OWNER[i]}/${E_REPO[i]}" ] &&
        bad "identities keys ${E_KEY[j]} and $key name the same $kind ignoring case"
      j=$((j + 1))
    done
    entry=".identities | to_entries | .[$i].value"
    E_MAP[i]=
    case "$(query "$entry | tag")" in
      '!!str')
        query_value "$entry"
        [ "$VALUE" = user ] || bad "identities.$key is neither a role map nor user"
        ;;
      '!!map')
        [ "$(query "[$entry | keys | .[] | select(. != \"contributor\" and . != \"approver\")] | length")" = 0 ] ||
          bad "identities.$key is neither a role map nor user: a role is contributor or approver"
        [ "$(query "[$entry | .[] | tag | select(. != \"!!map\")] | length")" = 0 ] ||
          bad "identities.$key is neither a role map nor user: a role's value is not a map"
        for role in $ROLES; do
          [ "$(query "$entry | has(\"$role\")")" = true ] && defined="$defined $role"
        done
        E_MAP[i]=1
        ;;
      *) bad "identities.$key is neither a role map nor user" ;;
    esac
    i=$((i + 1))
  done

  is_defined "$default_role" || bad "default-role $default_role is defined by no identity"
  n=$(query '.["agent-roles"] | length')
  i=0
  while [ "$i" -lt "$n" ]; do
    query_value ".[\"agent-roles\"] | to_entries | .[$i].value"
    role=$VALUE
    is_defined "$role" ||
      bad "agent-roles.$(query ".[\"agent-roles\"] | to_entries | .[$i].key") names $role, which no identity defines"
    i=$((i + 1))
  done
}

# protected_keys -- print the path of each protected key, one per line: the
# private-key file of each role other than default-role that an identities
# entry defines. It needs no read_config, so that a config failing
# validation still has its keys protected; with no string default-role it
# prints nothing.
protected_keys() {
  [ "$(query '.["default-role"] | tag')" = '!!str' ] || return 0
  D=$(query '.["default-role"]') query \
    '.identities[] | select(tag == "!!map") | to_entries | .[] | select(.key != strenv(D)) | select(.value | tag == "!!map") | .value["private-key"] | select(tag == "!!str")' |
    while IFS= read -r key; do
      [ -z "$key" ] || printf '%s/%s\n' "$config_dir" "$key"
    done
}

# app_key <index> <role> -- set app_id to the App the entry at <index> names
# for <role>, and key_file to its private key's path; exit 1 when app-id or
# private-key is unusable.
app_key() {
  local app=".identities | to_entries | .[$1].value[strenv(R)]" name="identities.${E_KEY[$1]}.$2"
  [ "$(R=$2 query "$app | .[\"app-id\"] | tag")" = '!!int' ] ||
    die 1 "$name has no decimal integer app-id"
  app_id=$(R=$2 query "$app | .[\"app-id\"]")
  # The !!int tag also admits hex, octal and _-grouped notation, which
  # would reach the JWT's iss as written.
  case "$app_id" in
    '' | 0* | *[!0123456789]*) die 1 "$name has no decimal integer app-id" ;;
  esac
  # A decimal above 2^63-1 is still tagged !!int, and test fails it.
  [ "$app_id" -gt 0 ] 2>/dev/null || die 1 "$name app-id $app_id is too large for this reader"
  [ "$(R=$2 query "$app | .[\"private-key\"] | tag")" = '!!str' ] || die 1 "$name has no private-key"
  R=$2 query_value "$app | .[\"private-key\"]"
  key_file=$config_dir/$VALUE
  [ -f "$key_file" ] || die 1 "the private key $key_file is missing"
  [ -r "$key_file" ] || die 1 "the private key $key_file is unreadable"
}

# load_app <index> <role> -- app_key, then set API to the entry's host's API
# base, and JWT to a JWT signed with the private key; exit 1 where app_key
# does, when the host has no known API base, or when openssl or curl is
# missing.
load_app() {
  local key_file
  app_key "$1" "$2"
  api_base "${E_HOST[$1]}"
  need openssl curl
  sign_jwt "$app_id" "$key_file"
}
