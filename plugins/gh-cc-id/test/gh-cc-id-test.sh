#!/usr/bin/env bash
#
# gh-cc-id-test.sh -- drive plugins/gh-cc-id/bin/gh-cc-id-app-token-mint and
# gh-cc-id-app-git-credential-helper under the bash 3.2 macOS ships, against
# a stub curl that plays the GitHub API: every exit status, entry precedence,
# `user` entries, markers live and expired, the ghe.com API base, the cache,
# and the credential helper's answers.
#
# Needs mikefarah yq v4 or higher and openssl on PATH, and
# plugins/github-tools/bin/github-ref in the same checkout. Reaches no
# network.
#
# Usage: gh-cc-id-test.sh    (exit 0 when every case passes)

set -uo pipefail

TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BIN="$(cd "$TEST_DIR/../bin" && pwd)"
MINT="$BIN/gh-cc-id-app-token-mint"
HELPER="$BIN/gh-cc-id-app-git-credential-helper"
GITHUB_TOOLS_BIN="$(cd "$TEST_DIR/../../github-tools/bin" && pwd)"
SANDBOX="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/gh-cc-id-test.XXXXXX")" && pwd -P)"
trap 'rm -rf "$SANDBOX"' EXIT
FAILURES=0

# check <actual> <expected> <label> -- passes when the two are equal, and
# otherwise prints both and counts a failure in FAILURES.
check() {
  if [ "$1" = "$2" ]; then
    echo "PASS  $3"
  else
    echo "FAIL  $3"
    echo "      expected: $2"
    echo "      actual:   $1"
    FAILURES=$((FAILURES + 1))
  fi
}

export XDG_CONFIG_HOME="$SANDBOX/config"
export XDG_STATE_HOME="$SANDBOX/state"
CONFIG_DIR="$XDG_CONFIG_HOME/gh-cc-id"
CONFIG="$CONFIG_DIR/config.yml"
STATE="$XDG_STATE_HOME/gh-cc-id"
mkdir -p "$CONFIG_DIR" "$SANDBOX/bin" "$SANDBOX/api"

for name in acme-contributor acme-approver widgets-contributor ghe-contributor; do
  openssl genrsa -out "$CONFIG_DIR/$name.pem" 2048 2>/dev/null
done

# The stub curl reads the -K config on stdin, takes the App ID from the
# JWT's iss claim, and logs `<iss> <method> <url>` to $SANDBOX/curl.calls
# and its argument list to $SANDBOX/curl.argv. It answers from
# $SANDBOX/api/<iss>/<method><url, each / and : as _>, whose first line is
# the HTTP status and the rest the body, and with 404 Not Found when there
# is no such file, printing the status last as -w '\n%{http_code}' asks.
cat >"$SANDBOX/bin/curl" <<EOF
#!/bin/bash
printf '%s\n' "\$*" >>"$SANDBOX/curl.argv"
m=GET url=
while [ \$# -gt 0 ]; do
  case "\$1" in
    -X) m=\$2; shift ;;
    -H | -w | -K) shift ;;
    -*) ;;
    *) url=\$1 ;;
  esac
  shift
done
cfg=\$(cat)
jwt=\${cfg#*Bearer }
jwt=\${jwt%%\"*}
p=\${jwt#*.}
p=\${p%%.*}
p=\$(printf '%s' "\$p" | tr '_-' '/+')
while [ \$((\${#p} % 4)) -ne 0 ]; do p="\$p="; done
iss=\$(printf '%s' "\$p" | openssl base64 -d -A | yq eval '.iss' -)
printf '%s %s %s\n' "\$iss" "\$m" "\$url" >>"$SANDBOX/curl.calls"
f="$SANDBOX/api/\$iss/\$m\$(printf '%s' "\$url" | tr '/:' '__')"
if [ -f "\$f" ]; then
  tail -n +2 "\$f"
  printf '\n'
  head -n 1 "\$f"
else
  printf '{"message":"Not Found"}\n404'
fi
EOF
chmod +x "$SANDBOX/bin/curl"

# api <app-id> <method> <url> <status> <body> -- what the stub answers.
api() {
  mkdir -p "$SANDBOX/api/$1"
  printf '%s\n%s' "$4" "$5" >"$SANDBOX/api/$1/$2$(printf '%s' "$3" | tr '/:' '__')"
}

# installed <app-id> <api-base> <owner> <repo> <installation-id> -- the App
# is installed on the repository, and mints ghs_<app-id>_<installation-id>
# expiring in 2099.
installed() {
  api "$1" GET "$2/repos/$3/$4/installation" 200 "{\"id\":$5}"
  api "$1" POST "$2/app/installations/$5/access_tokens" 201 \
    "{\"token\":\"ghs_$1_$5\",\"expires_at\":\"2099-01-01T00:00:00Z\"}"
}

GH=https://api.github.com
installed 1111111 "$GH" acme widgets 51
installed 1111111 "$GH" acme gadgets 51
installed 2222222 "$GH" acme widgets 52
installed 4444444 "$GH" acme special 54
installed 3333333 https://api.tenant.ghe.com mobilize app 53
api 1111111 GET "$GH/repos/acme/broken/installation" 200 '{"id":59}'
api 1111111 POST "$GH/app/installations/59/access_tokens" 500 '{"message":"Server Error"}'

GOOD_CONFIG='schema-version: 1
default-role: contributor
agent-roles:
  sdlc:pr-approver: approver
identities:
  github.com/acme:
    contributor:
      app-id: 1111111
      private-key: acme-contributor.pem
    approver:
      app-id: 2222222
      private-key: acme-approver.pem
  github.com/acme/private: user
  github.com/acme/special:
    contributor:
      app-id: 4444444
      private-key: widgets-contributor.pem
  github.com/acme/broken:
    contributor:
      app-id: 1111111
      private-key: acme-contributor.pem
  github.com/acme/nokey:
    contributor:
      app-id: 1111111
      private-key: absent.pem
  tenant.ghe.com/mobilize:
    contributor:
      app-id: 3333333
      private-key: ghe-contributor.pem'

# config <text> -- write the config.
config() {
  printf '%s\n' "$1" >"$CONFIG"
}

# mint [--path <PATH>] <arg>... -- run the mint command with the stub curl
# and github-ref first on PATH; leaves OUT, ERR, RC and CALLS (the stub's
# calls), and appends ERR to $SANDBOX/all.stderr.
mint() {
  local path="$SANDBOX/bin:$GITHUB_TOOLS_BIN:$PATH"
  if [ "${1-}" = --path ]; then
    path=$2
    shift 2
  fi
  rm -f "$SANDBOX/curl.calls"
  OUT=$(PATH="$path" /bin/bash "$MINT" "$@" 2>"$SANDBOX/stderr")
  RC=$?
  ERR=$(cat "$SANDBOX/stderr")
  printf '%s\n' "$ERR" >>"$SANDBOX/all.stderr"
  CALLS=$(cat "$SANDBOX/curl.calls" 2>/dev/null)
}

# fresh -- drop every cached token and marker.
fresh() {
  rm -rf "$STATE"
}

# marker <owner> <repo> <n> <role> <expires-at> -- write a marker for a
# github.com repository.
marker() {
  mkdir -p "$STATE/markers/github.com/$1/$2"
  printf 'role: %s\nexpires-at: %s\n' "$4" "$5" >"$STATE/markers/github.com/$1/$2/pr$3"
}

NOW=$(date +%s)

# --- usage and part rules ---------------------------------------------------
config "$GOOD_CONFIG"
for args in "" "github.com acme" "github.com acme widgets 7 x" "github.com acme widgets abc" \
  "github.com acme widgets 0" "github.com acme widgets -1"; do
  read -ra argv <<<"$args"
  mint ${argv[@]+"${argv[@]}"}
  check "$RC|$OUT|$CALLS" "2||" "usage: '$args' exits 2"
done
for args in "github.com -acme widgets" "bad_host acme widgets" "github.com acme .." \
  "github.com acme/x widgets" "github.com acme wid\$gets"; do
  read -ra argv <<<"$args"
  mint "${argv[@]}"
  check "$RC|$OUT|$CALLS" "2||" "part rules: '$args' exits 2 with no API call"
done
mint github.com acme widgets --role
check "$RC|$OUT" "2|" "a role flag is a usage error"

# --- yq ---------------------------------------------------------------------
rm -f "$CONFIG"
mkdir -p "$SANDBOX/noyq"
ln -s "$(command -v bash)" "$SANDBOX/noyq/bash"
ln -s "$GITHUB_TOOLS_BIN/github-ref" "$SANDBOX/noyq/github-ref"
mint --path "$SANDBOX/noyq" github.com acme widgets
check "$RC|$OUT|$ERR" "1||gh-cc-id-app-token-mint: yq is not on PATH; mikefarah yq v4 or higher is needed" \
  "no yq: exit 1 naming yq, before the absent config"
mkdir -p "$SANDBOX/oldyq"
printf '#!/bin/sh\necho "yq 3.4.3"\n' >"$SANDBOX/oldyq/yq"
chmod +x "$SANDBOX/oldyq/yq"
mint --path "$SANDBOX/oldyq:$SANDBOX/noyq" github.com acme widgets
check "$RC|$OUT|$ERR" "1||gh-cc-id-app-token-mint: the yq on PATH is not mikefarah yq v4 or higher: yq 3.4.3" \
  "another yq: exit 1 naming yq"

# --- config validation ------------------------------------------------------
mint github.com acme widgets
check "$RC|$OUT|$ERR" "4||gh-cc-id-app-token-mint: $CONFIG: no config file" "absent config: exit 4 naming the path"

# invalid <expected message> <label> <config> -- the config exits 4 with
# that message after the path, nothing on stdout, and no API call.
invalid() {
  config "$3"
  mint github.com acme widgets
  check "$RC|$OUT|$ERR|$CALLS" "4||gh-cc-id-app-token-mint: $CONFIG: $1|" "$2"
}

invalid "malformed YAML, or not one document" "malformed YAML exits 4" 'schema-version: [1'
invalid "malformed: the top level is not a map" "a scalar config exits 4" 'just words'
invalid "schema-version is absent or not an integer" "no schema-version exits 4" \
  "$(printf '%s\n' "$GOOD_CONFIG" | tail -n +2)"
invalid "schema-version 0 is lower than 1, the lowest this reader understands" "schema-version 0 exits 4" \
  "schema-version: 0
$(printf '%s\n' "$GOOD_CONFIG" | tail -n +2)"
for schema in 0x10 0o7 1_000; do
  invalid "schema-version $schema is not a decimal integer" "schema-version $schema exits 4 as not decimal" \
    "schema-version: $schema
$(printf '%s\n' "$GOOD_CONFIG" | tail -n +2)"
done
for schema in 9223372036854775808 9999999999999999999 18446744073709551615; do
  invalid "schema-version $schema is too large for this reader to compare" \
    "schema-version $schema exits 4 as too large to compare" \
    "schema-version: $schema
$(printf '%s\n' "$GOOD_CONFIG" | tail -n +2)"
done
invalid "default-role is absent or not a string" "no default-role exits 4" \
  'schema-version: 1
identities:
  github.com/acme:
    contributor:
      app-id: 1
      private-key: k.pem'
invalid "default-role approver is defined by no identity" "an undefined default-role exits 4" \
  'schema-version: 1
default-role: approver
identities:
  github.com/acme:
    contributor:
      app-id: 1
      private-key: k.pem'
invalid "agent-roles.sdlc:pr-approver names approver, which no identity defines" \
  "an agent-roles role no identity defines exits 4" \
  'schema-version: 1
default-role: contributor
agent-roles:
  sdlc:pr-approver: approver
identities:
  github.com/acme:
    contributor:
      app-id: 1
      private-key: k.pem'
invalid "default-role contributor approver is defined by no identity" \
  "a default-role of two defined roles exits 4" \
  'schema-version: 1
default-role: contributor approver
identities:
  github.com/acme:
    contributor:
      app-id: 1
      private-key: k.pem
    approver:
      app-id: 2
      private-key: k.pem'
invalid "agent-roles.sdlc:pr-approver names contributor approver, which no identity defines" \
  "an agent-roles role of two defined roles exits 4" \
  'schema-version: 1
default-role: contributor
agent-roles:
  sdlc:pr-approver: contributor approver
identities:
  github.com/acme:
    contributor:
      app-id: 1
      private-key: k.pem
    approver:
      app-id: 2
      private-key: k.pem'
invalid "identities key github.com/acme
 is not <host>/<owner> or <host>/<owner>/<repo>" \
  "an identities key ending in a newline exits 4" \
  'schema-version: 1
default-role: contributor
identities:
  github.com/acme:
    contributor:
      app-id: 1
      private-key: k.pem
  "github.com/acme\n": user'
invalid "default-role contributor
 is defined by no identity" \
  "a default-role ending in a newline exits 4" \
  'schema-version: 1
default-role: "contributor\n"
identities:
  github.com/acme:
    contributor:
      app-id: 1
      private-key: k.pem'
invalid "agent-roles.sdlc:pr-approver names approver
, which no identity defines" \
  "an agent-roles role ending in a newline exits 4" \
  'schema-version: 1
default-role: contributor
agent-roles:
  sdlc:pr-approver: "approver\n"
identities:
  github.com/acme:
    contributor:
      app-id: 1
      private-key: k.pem
    approver:
      app-id: 2
      private-key: k.pem'
invalid "identities.github.com/acme/x is neither a role map nor user" "an entry of user ending in a newline exits 4" \
  'schema-version: 1
default-role: contributor
identities:
  github.com/acme:
    contributor:
      app-id: 1
      private-key: k.pem
  github.com/acme/x: "user\n"'
for key in github.com github.com/-acme bad_host/acme github.com/acme/widgets/x github.com/acme/..; do
  invalid "identities key $key is not <host>/<owner> or <host>/<owner>/<repo>" \
    "the identities key $key exits 4 naming it" \
    "schema-version: 1
default-role: contributor
identities:
  github.com/acme:
    contributor:
      app-id: 1
      private-key: k.pem
  $key: user"
done
invalid "identities.github.com/acme/x is neither a role map nor user" "an entry of another word exits 4" \
  'schema-version: 1
default-role: contributor
identities:
  github.com/acme:
    contributor:
      app-id: 1
      private-key: k.pem
  github.com/acme/x: admin'
invalid "identities.github.com/acme/x is neither a role map nor user" "a list entry exits 4" \
  'schema-version: 1
default-role: contributor
identities:
  github.com/acme:
    contributor:
      app-id: 1
      private-key: k.pem
  github.com/acme/x: [contributor]'
invalid "identities.github.com/acme is neither a role map nor user: a role is contributor or approver" \
  "an unknown role exits 4" \
  'schema-version: 1
default-role: contributor
identities:
  github.com/acme:
    contributor:
      app-id: 1
      private-key: k.pem
    owner:
      app-id: 2
      private-key: k.pem'

# --- no App here ------------------------------------------------------------
config "$GOOD_CONFIG"
fresh
mint github.com other widgets
check "$RC|$OUT|$ERR|$CALLS" "3|||" "no entry for the owner: exit 3, nothing printed, no API call"
mint github.com acme private
check "$RC|$OUT|$ERR|$CALLS" "3|||" "a user repository entry: exit 3"
mint github.com acme private 7
check "$RC|$OUT|$ERR|$CALLS" "3|||" "a user repository entry with a PR number: exit 3"

# --- minting and precedence -------------------------------------------------
fresh
mint github.com acme widgets
check "$RC|$OUT|$ERR" "0|ghs_1111111_51|" "the owner entry mints with its contributor App"
check "$CALLS" "1111111 GET $GH/repos/acme/widgets/installation
1111111 POST $GH/app/installations/51/access_tokens" "the installation is looked up per repository"
check "$(grep -c 'Bearer' "$SANDBOX/curl.argv")" 0 "the JWT is in no curl argument"
mint github.com acme gadgets
check "$RC|$OUT" "0|ghs_1111111_51" "another repository of the owner mints with the owner's App"
mint github.com acme special
check "$RC|$OUT" "0|ghs_4444444_54" "a repository entry mints with its own App"
mint github.com acme special 7
check "$RC|$OUT" "0|ghs_4444444_54" "a repository entry with a PR number and no marker mints its default role"

mint github.com tenant-less widgets
check "$RC" 3 "an unconfigured owner exits 3"
fresh
mint tenant.ghe.com mobilize app
check "$RC|$OUT" "0|ghs_3333333_53" "a ghe.com entry mints"
check "$CALLS" "3333333 GET https://api.tenant.ghe.com/repos/mobilize/app/installation
3333333 POST https://api.tenant.ghe.com/app/installations/53/access_tokens" "a ghe.com host uses api.<slug>.ghe.com"

# --- mint failures ----------------------------------------------------------
fresh
mint github.com acme nokey
check "$RC|$OUT|$CALLS" "1||" "a missing key file exits 1 with no API call"
check "$ERR" "gh-cc-id-app-token-mint: the private key $CONFIG_DIR/absent.pem is missing" "the missing key is named"
chmod 000 "$CONFIG_DIR/widgets-contributor.pem"
if [ -r "$CONFIG_DIR/widgets-contributor.pem" ]; then
  echo "SKIP  an unreadable key file (running as a user who reads any file)"
else
  mint github.com acme special
  check "$RC|$OUT|$ERR" "1||gh-cc-id-app-token-mint: the private key $CONFIG_DIR/widgets-contributor.pem is unreadable" \
    "an unreadable key file exits 1 naming it"
fi
chmod 600 "$CONFIG_DIR/widgets-contributor.pem"
config "$(printf '%s\n' "$GOOD_CONFIG" | sed 's/^      private-key: widgets-contributor.pem$/      private-key: "widgets-contributor.pem\\n"/')"
mint github.com acme special
check "$RC|$OUT|$ERR|$CALLS" "1||gh-cc-id-app-token-mint: the private key $CONFIG_DIR/widgets-contributor.pem
 is missing|" "a private-key ending in a newline names no key file and exits 1"
for app_id in 0x10 0o7 1_000; do
  config "$(printf '%s\n' "$GOOD_CONFIG" | sed "s/^      app-id: 4444444\$/      app-id: $app_id/")"
  mint github.com acme special
  check "$RC|$OUT|$ERR|$CALLS" \
    "1||gh-cc-id-app-token-mint: identities.github.com/acme/special.contributor has no decimal integer app-id|" \
    "an app-id of $app_id exits 1 naming app-id, with no API call"
done
for app_id in 9223372036854775808 9999999999999999999; do
  config "$(printf '%s\n' "$GOOD_CONFIG" | sed "s/^      app-id: 4444444\$/      app-id: $app_id/")"
  mint github.com acme special
  check "$RC|$OUT|$ERR|$CALLS" \
    "1||gh-cc-id-app-token-mint: identities.github.com/acme/special.contributor app-id $app_id is too large for this reader|" \
    "an app-id of $app_id exits 1 naming app-id, with no API call"
done
config "$GOOD_CONFIG"
mint github.com acme notinstalled
check "$RC|$OUT|$ERR" "1||gh-cc-id-app-token-mint: the App 1111111 is not installed on github.com/acme/notinstalled" \
  "an App not installed on the repository exits 1"
mint github.com acme broken
check "$RC|$OUT|$ERR" \
  "1||gh-cc-id-app-token-mint: POST /app/installations/59/access_tokens answered 500: Server Error" \
  "an API error exits 1 naming it"
config "$(printf '%s\n' "$GOOD_CONFIG" | sed 's/^default-role: contributor/default-role: approver/')"
mint github.com acme special
check "$RC|$OUT|$ERR" "1||gh-cc-id-app-token-mint: identities.github.com/acme/special defines no App for the role approver" \
  "an entry with no App for the chosen role exits 1"
config "$GOOD_CONFIG"

# --- markers ----------------------------------------------------------------
fresh
marker acme widgets 7 approver $((NOW + 3600))
mint github.com acme widgets 7
check "$RC|$OUT" "0|ghs_2222222_52" "a live approver marker mints with the approver App"
mint github.com acme widgets 8
check "$RC|$OUT" "0|ghs_1111111_51" "another PR number mints the default role"
mint github.com acme widgets
check "$RC|$OUT" "0|ghs_1111111_51" "no PR number mints the default role"
GH_CC_ID_ROLE=approver ROLE=approver mint github.com acme widgets
check "$RC|$OUT" "0|ghs_1111111_51" "no environment variable selects a role"
fresh
marker acme widgets 7 approver $((NOW - 10))
mint github.com acme widgets 7
check "$RC|$OUT" "0|ghs_1111111_51" "an expired marker is ignored"
fresh
marker acme special 7 approver $((NOW + 3600))
mint github.com acme special 7
check "$RC|$OUT" "0|ghs_4444444_54" "a marker naming a role the entry does not define is ignored"
fresh
marker acme widgets 7 approver soon
mint github.com acme widgets 7
check "$RC|$OUT" "0|ghs_1111111_51" "a malformed marker is ignored"
fresh
marker acme widgets 7 '"approver\n"' $((NOW + 3600))
mint github.com acme widgets 7
check "$RC|$OUT" "0|ghs_1111111_51" "a live marker whose role ends in a newline is ignored"
fresh
marker acme widgets 7 approver "\"$((NOW + 3600))\\n\""
mint github.com acme widgets 7
check "$RC|$OUT" "0|ghs_1111111_51" "a marker whose expires-at ends in a newline is ignored"
fresh
marker acme widgets 7 approver 99999999999999999999
mint github.com acme widgets 7
check "$RC|$OUT|$ERR" "0|ghs_1111111_51|" "a marker whose expires-at is too large to compare is ignored, with nothing on stderr"

# --- cache ------------------------------------------------------------------
fresh
mint github.com acme widgets
CACHE="$STATE/cache/github.com/acme/@contributor"
check "$(find "$CACHE" -perm 600 | wc -l | tr -d ' ')" 1 "the cache file is mode 600"
check "$(yq eval '.token' "$CACHE")" "ghs_1111111_51" "the cache holds the token"
check "$(yq eval '.["installation-id"]' "$CACHE")" "51" "the cache holds the installation ID"
mint github.com acme widgets
check "$RC|$OUT|$CALLS" "0|ghs_1111111_51|" "a cached token is reused with no API call"
mint github.com acme gadgets
check "$RC|$OUT|$CALLS" "0|ghs_1111111_51|" "the owner entry's cache serves its other repositories"
printf 'token: ghs_stale\nexpires-at: %s\ninstallation-id: 51\n' $((NOW + 200)) >"$CACHE"
mint github.com acme widgets
check "$RC|$OUT" "0|ghs_1111111_51" "a token with five minutes or less left is minted afresh"
check "$(printf '%s\n' "$CALLS" | grep -c access_tokens)" 1 "the stale token cost one mint"
check "$(yq eval '.token' "$CACHE")" "ghs_1111111_51" "the fresh token replaces the stale one"
mint github.com acme special
check "$(ls "$STATE/cache/github.com/acme/special")" "@contributor" "a repository entry is cached apart from its owner's"

# --- credential helper ------------------------------------------------------
# helper <operation> <stdin> -- run the helper with the stub curl and
# github-ref first on PATH; leaves OUT, ERR and RC, and appends ERR to
# $SANDBOX/all.stderr.
helper() {
  rm -f "$SANDBOX/curl.calls"
  OUT=$(printf '%s' "$2" | PATH="$SANDBOX/bin:$GITHUB_TOOLS_BIN:$PATH" /bin/bash "$HELPER" "$1" 2>"$SANDBOX/stderr")
  RC=$?
  ERR=$(cat "$SANDBOX/stderr")
  printf '%s\n' "$ERR" >>"$SANDBOX/all.stderr"
}

fresh
helper get 'protocol=https
host=github.com
path=acme/widgets.git

'
check "$RC|$OUT|$ERR" "0|username=x-access-token
password=ghs_1111111_51|" "get answers username and password with the token"
helper get 'protocol=https
host=github.com
path=acme/private.git
'
check "$RC|$OUT|$ERR" "0||" "get for a user entry answers nothing and exits 0"
helper get 'protocol=https
host=github.com
path=other/widgets
'
check "$RC|$OUT|$ERR" "0||" "get with no entry answers nothing and exits 0"
fresh
helper get 'protocol=https
host=github.com
path=acme/notinstalled.git
'
check "$RC|$OUT" "1|" "get on a failed mint answers nothing and exits 1"
check "$ERR" "gh-cc-id-app-token-mint: the App 1111111 is not installed on github.com/acme/notinstalled" \
  "get passes the mint's stderr through"
helper get 'protocol=https
host=github.com
'
check "$RC|$OUT" "0|" "get with no path answers nothing"
helper get 'protocol=ssh
host=github.com
path=acme/widgets.git
'
check "$RC|$OUT" "0|" "get for another protocol answers nothing"
for op in store erase; do
  helper "$op" 'protocol=https
host=github.com
path=acme/widgets.git
username=x-access-token
password=ghs_1111111_51
'
  check "$RC|$OUT|$ERR" "0||" "$op is ignored"
done

# --- no token or JWT on stderr ----------------------------------------------
check "$(grep -cE 'ghs_|eyJ' "$SANDBOX/all.stderr")" 0 "no run printed a token or a JWT on stderr"

echo
if [ "$FAILURES" -eq 0 ]; then
  echo "All cases passed."
  exit 0
fi
echo "$FAILURES case(s) failed."
exit 1
