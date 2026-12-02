#!/usr/bin/env bash
#
# gh-cc-id-test.sh -- drive every executable under plugins/gh-cc-id/bin/
# under the bash 3.2 macOS ships, against stubs of curl, gh and op that play
# the GitHub API, the GitHub CLI and the 1Password CLI. The mint is covered
# for every exit status, entry precedence across repo:, org: and
# enterprise: entries, `user` entries, markers live and expired, the
# ghe.com API base and the cache; the credential helper for its answers;
# the registration flow for its listener, its state check and what it
# saves; and the 1Password push and pull for what they write.
#
# Needs mikefarah yq v4 or higher, openssl, python3, curl and lsof on PATH,
# and plugins/github-tools/bin/github-ref in the same checkout. Reaches no
# network beyond 127.0.0.1.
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
export STUB_DIR="$SANDBOX"
STUB_PATH="$SANDBOX/bin:$GITHUB_TOOLS_BIN:$PATH"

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
mkdir -p "$CONFIG_DIR" "$SANDBOX/bin" "$SANDBOX/api" "$SANDBOX/gh" "$SANDBOX/op"

for name in acme-contributor acme-approver widgets-contributor ghe-contributor ent-contributor ent-approver; do
  openssl genrsa -out "$CONFIG_DIR/$name.pem" 2048 2>/dev/null
done

# The stub curl reads the -K config on stdin, takes the URL from it and the
# App ID from the JWT's iss claim, `anon` when no JWT is sent, and logs
# `<iss> <method> <url>` to $STUB_DIR/curl.calls and its argument list to
# $STUB_DIR/curl.argv. It answers from
# $STUB_DIR/api/<iss>/<method><url, each of / : ? = & as _>, whose first line
# is the HTTP status and the rest the body, and with 404 Not Found when
# there is no such file, printing the status last as -w '\n%{http_code}'
# asks.
cat >"$SANDBOX/bin/curl" <<'EOF'
#!/bin/bash
printf '%s\n' "$*" >>"$STUB_DIR/curl.argv"
m=GET
while [ $# -gt 0 ]; do
  case "$1" in
    -X) m=$2; shift ;;
    -H | -w | -K) shift ;;
  esac
  shift
done
cfg=$(cat)
url=${cfg#*url = \"}
url=${url%%\"*}
iss=anon
case "$cfg" in
  *Bearer*)
    jwt=${cfg#*Bearer }
    jwt=${jwt%%\"*}
    p=${jwt#*.}
    p=${p%%.*}
    p=$(printf '%s' "$p" | tr '_-' '/+')
    while [ $((${#p} % 4)) -ne 0 ]; do p="$p="; done
    iss=$(printf '%s' "$p" | openssl base64 -d -A | yq eval -p=json '.iss' -)
    ;;
esac
printf '%s %s %s\n' "$iss" "$m" "$url" >>"$STUB_DIR/curl.calls"
f="$STUB_DIR/api/$iss/$m$(printf '%s' "$url" | tr '/:?=&' '_____')"
if [ -f "$f" ]; then
  tail -n +2 "$f"
  printf '\n'
  head -n 1 "$f"
else
  printf '{"message":"Not Found"}\n404'
fi
EOF

# The stub gh answers `gh api graphql` from $STUB_DIR/gh/graphql.json with
# the exit status in $STUB_DIR/gh/graphql.rc, and `gh api ... users/<owner>`
# from $STUB_DIR/gh/users_<owner>.json, or with Not Found and exit 1.
cat >"$SANDBOX/bin/gh" <<'EOF'
#!/bin/bash
case "$*" in
  *graphql*)
    cat "$STUB_DIR/gh/graphql.json"
    exit "$(cat "$STUB_DIR/gh/graphql.rc")"
    ;;
esac
for a in "$@"; do last=$a; done
f="$STUB_DIR/gh/$(printf '%s' "$last" | tr '/' '_').json"
if [ -f "$f" ]; then
  cat "$f"
else
  echo '{"message":"Not Found"}'
  exit 1
fi
EOF

# The stub op logs its argument list to $STUB_DIR/op.argv and keeps items
# as JSON files under $STUB_DIR/op/items/<vault ID>/<item ID>.json. It
# answers `account list` and `vault list` from accounts.json and vaults.json
# beside them, and lists vaults only for the account ID USERONE.
cat >"$SANDBOX/bin/op" <<'EOF'
#!/bin/bash
printf '%s\n' "$*" >>"$STUB_DIR/op.argv"
store=$STUB_DIR/op
sub="$1 $2"
shift 2
account='' vault='' id=''
while [ $# -gt 0 ]; do
  case "$1" in
    --account) account=$2; shift ;;
    --vault) vault=$2; shift ;;
    --tags) shift ;;
    -*) ;;
    *) id=$1 ;;
  esac
  shift
done
dir=$store/items/$vault
case "$sub" in
  "account list") cat "$store/accounts.json" ;;
  "vault list")
    [ "$account" = USERONE ] || exit 1
    cat "$store/vaults.json"
    ;;
  "item list")
    mkdir -p "$dir"
    set -- "$dir"/*.json
    if [ -e "$1" ]; then
      yq ea -o=json -I=0 '[.] | map({"id": .id, "title": .title})' "$@"
    else
      echo '[]'
    fi
    ;;
  "item create")
    mkdir -p "$dir"
    id=$vault-$(($(find "$dir" -name '*.json' | wc -l) + 1))
    I=$id yq eval -p=json -o=json '.id = strenv(I)' - >"$dir/$id.json"
    ;;
  "item edit") I=$id yq eval -p=json -o=json '.id = strenv(I)' - >"$dir/$id.json" ;;
  "item get") cat "$dir/$id.json" ;;
  *) exit 2 ;;
esac
EOF
chmod +x "$SANDBOX/bin/curl" "$SANDBOX/bin/gh" "$SANDBOX/bin/op"

# api <app-id> <method> <url> <status> <body> -- what the stub curl answers.
api() {
  mkdir -p "$SANDBOX/api/$1"
  printf '%s\n%s' "$4" "$5" >"$SANDBOX/api/$1/$2$(printf '%s' "$3" | tr '/:?=&' '_____')"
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
# The enterprise Apps: bigcorp's contributor 6666666 and approver 6666667,
# and othercorp's contributor 7777777.
installed 6666666 "$GH" beta app 61
installed 6666666 "$GH" acme widgets 69
installed 6666667 "$GH" beta app 62
installed 7777777 "$GH" alpha app 71
installed 7777777 "$GH" epsilon app 72
installed 7777777 "$GH" beta app 73
api 6666666 GET "$GH/repos/delta/app/installation" 500 '{"message":"Server Error"}'

GOOD_CONFIG='schema-version: 2
default-role: contributor
agent-roles:
  sdlc:pr-approver: approver
identities:
  org:github.com/Acme:
    contributor:
      app-id: 1111111
      private-key: acme-contributor.pem
    approver:
      app-id: 2222222
      private-key: acme-approver.pem
  repo:github.com/acme/private: user
  repo:GitHub.com/acme/special:
    contributor:
      app-id: 4444444
      private-key: widgets-contributor.pem
  repo:github.com/acme/broken:
    contributor:
      app-id: 1111111
      private-key: acme-contributor.pem
  repo:github.com/acme/nokey:
    contributor:
      app-id: 1111111
      private-key: absent.pem
  org:tenant.ghe.com/mobilize:
    contributor:
      app-id: 3333333
      private-key: ghe-contributor.pem
  enterprise:github.com/bigcorp:
    contributor:
      app-id: 6666666
      private-key: ent-contributor.pem
    approver:
      app-id: 6666667
      private-key: ent-approver.pem
  enterprise:github.com/othercorp:
    contributor:
      app-id: 7777777
      private-key: ent-contributor.pem'

# config <text> -- write the config.
config() {
  printf '%s\n' "$1" >"$CONFIG"
}

# mint [--path <PATH>] <arg>... -- run the mint command with the stub curl
# and github-ref first on PATH; leaves OUT, ERR, RC and CALLS (the stub's
# calls), and appends ERR to $SANDBOX/all.stderr.
mint() {
  local path="$STUB_PATH"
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

# run <executable> <arg>... -- run bin/<executable> with the stubs and
# github-ref first on PATH; leaves OUT, ERR, RC and CALLS, and appends OUT
# and ERR to $SANDBOX/all.stderr.
run() {
  local exe=$1
  shift
  rm -f "$SANDBOX/curl.calls"
  OUT=$(PATH="$STUB_PATH" /bin/bash "$BIN/$exe" "$@" 2>"$SANDBOX/stderr")
  RC=$?
  ERR=$(cat "$SANDBOX/stderr")
  printf '%s\n%s\n' "$OUT" "$ERR" >>"$SANDBOX/all.stderr"
  CALLS=$(cat "$SANDBOX/curl.calls" 2>/dev/null)
}

# fresh -- drop every cached token and marker.
fresh() {
  rm -rf "$STATE/cache" "$STATE/markers"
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

SHAPE="is not repo:<host>/<owner>/<repo>, org:<host>/<owner> or enterprise:<host>/<enterprise>"
ACME='  org:github.com/acme:
    contributor:
      app-id: 1
      private-key: k.pem'

invalid "malformed YAML, or not one document" "malformed YAML exits 4" 'schema-version: [1'
invalid "malformed: the top level is not a map" "a scalar config exits 4" 'just words'
invalid "schema-version is absent or not an integer" "no schema-version exits 4" \
  "$(printf '%s\n' "$GOOD_CONFIG" | tail -n +2)"
for schema in 0 1; do
  invalid "schema-version $schema is lower than 2, the lowest this reader understands" \
    "schema-version $schema exits 4 as lower than 2" \
    "schema-version: $schema
$(printf '%s\n' "$GOOD_CONFIG" | tail -n +2)"
done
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
  "schema-version: 2
identities:
$ACME"
invalid "default-role approver is defined by no identity" "an undefined default-role exits 4" \
  "schema-version: 2
default-role: approver
identities:
$ACME"
invalid "agent-roles.sdlc:pr-approver names approver, which no identity defines" \
  "an agent-roles role no identity defines exits 4" \
  "schema-version: 2
default-role: contributor
agent-roles:
  sdlc:pr-approver: approver
identities:
$ACME"
invalid "default-role contributor approver is defined by no identity" \
  "a default-role of two defined roles exits 4" \
  "schema-version: 2
default-role: contributor approver
identities:
$ACME
    approver:
      app-id: 2
      private-key: k.pem"
invalid "agent-roles.sdlc:pr-approver names contributor approver, which no identity defines" \
  "an agent-roles role of two defined roles exits 4" \
  "schema-version: 2
default-role: contributor
agent-roles:
  sdlc:pr-approver: contributor approver
identities:
$ACME
    approver:
      app-id: 2
      private-key: k.pem"
invalid "identities key org:github.com/acme
 $SHAPE" \
  "an identities key ending in a newline exits 4" \
  "schema-version: 2
default-role: contributor
identities:
$ACME
  \"org:github.com/acme\\n\": user"
invalid "default-role contributor
 is defined by no identity" \
  "a default-role ending in a newline exits 4" \
  "schema-version: 2
default-role: \"contributor\\n\"
identities:
$ACME"
invalid "agent-roles.sdlc:pr-approver names approver
, which no identity defines" \
  "an agent-roles role ending in a newline exits 4" \
  "schema-version: 2
default-role: contributor
agent-roles:
  sdlc:pr-approver: \"approver\\n\"
identities:
$ACME
    approver:
      app-id: 2
      private-key: k.pem"
invalid "identities.repo:github.com/acme/x is neither a role map nor user" \
  "an entry of user ending in a newline exits 4" \
  "schema-version: 2
default-role: contributor
identities:
$ACME
  repo:github.com/acme/x: \"user\\n\""
for key in github.com/acme github.com/acme/widgets org:github.com repo:github.com/acme org:github.com/acme/widgets \
  enterprise:github.com/big/corp org:github.com/-acme org:bad_host/acme repo:github.com/acme/widgets/x \
  repo:github.com/acme/.. team:github.com/acme org:; do
  invalid "identities key $key $SHAPE" "the identities key $key exits 4 naming it" \
    "schema-version: 2
default-role: contributor
identities:
$ACME
  $key: user"
done
invalid "identities keys org:github.com/acme and org:GitHub.com/ACME name the same org ignoring case" \
  "two org: keys the same ignoring case exit 4 naming both" \
  "schema-version: 2
default-role: contributor
identities:
$ACME
  org:GitHub.com/ACME: user"
invalid "identities keys repo:github.com/acme/x and repo:github.com/ACME/x name the same repo ignoring case" \
  "two repo: keys whose owners differ only in case exit 4 naming both" \
  "schema-version: 2
default-role: contributor
identities:
$ACME
  repo:github.com/acme/x: user
  repo:github.com/ACME/x: user"
invalid "identities.repo:github.com/acme/x is neither a role map nor user" "an entry of another word exits 4" \
  "schema-version: 2
default-role: contributor
identities:
$ACME
  repo:github.com/acme/x: admin"
invalid "identities.repo:github.com/acme/x is neither a role map nor user" "a list entry exits 4" \
  "schema-version: 2
default-role: contributor
identities:
$ACME
  repo:github.com/acme/x: [contributor]"
invalid "identities.org:github.com/acme is neither a role map nor user: a role is contributor or approver" \
  "an unknown role exits 4" \
  "schema-version: 2
default-role: contributor
identities:
$ACME
    owner:
      app-id: 2
      private-key: k.pem"

# --- no App here ------------------------------------------------------------
config "$GOOD_CONFIG"
fresh
mint tenant.ghe.com other app
check "$RC|$OUT|$ERR|$CALLS" "3|||" "no entry for the owner and no enterprise: entry on the host: exit 3, no API call"
mint github.com acme private
check "$RC|$OUT|$ERR|$CALLS" "3|||" "a user repository entry: exit 3"
mint github.com acme private 7
check "$RC|$OUT|$ERR|$CALLS" "3|||" "a user repository entry with a PR number: exit 3"
mint github.com gamma app
check "$RC|$OUT|$ERR" "3||" "no enterprise: App installed on the repository: exit 3"
check "$CALLS" "6666666 GET $GH/repos/gamma/app/installation
7777777 GET $GH/repos/gamma/app/installation" "each enterprise: entry is tried, in file order"

# --- minting and precedence -------------------------------------------------
fresh
mint github.com acme widgets
check "$RC|$OUT|$ERR" "0|ghs_1111111_51|" "the org entry mints with its contributor App"
check "$CALLS" "1111111 GET $GH/repos/acme/widgets/installation
1111111 POST $GH/app/installations/51/access_tokens" \
  "the installation is looked up per repository, and the org entry beats an installed enterprise App"
check "$(grep -c 'Bearer' "$SANDBOX/curl.argv")" 0 "the JWT is in no curl argument"
mint github.com acme gadgets
check "$RC|$OUT" "0|ghs_1111111_51" "another repository of the owner mints with the owner's App"
mint github.com acme special
check "$RC|$OUT" "0|ghs_4444444_54" "a repo entry beats the org entry, its host matched ignoring case"
mint github.com acme special 7
check "$RC|$OUT" "0|ghs_4444444_54" "a repository entry with a PR number and no marker mints its default role"
fresh
mint GitHub.com ACME widgets
check "$RC|$OUT" "0|ghs_1111111_51" "a host and owner of another case find the org entry"
check "$(printf '%s\n' "$CALLS" | head -n 1)" "1111111 GET $GH/repos/ACME/widgets/installation" \
  "GitHub is asked about the owner as given"

fresh
mint tenant.ghe.com mobilize app
check "$RC|$OUT" "0|ghs_3333333_53" "a ghe.com entry mints"
check "$CALLS" "3333333 GET https://api.tenant.ghe.com/repos/mobilize/app/installation
3333333 POST https://api.tenant.ghe.com/app/installations/53/access_tokens" "a ghe.com host uses api.<slug>.ghe.com"

fresh
mint github.com alpha app
check "$RC|$OUT" "0|ghs_7777777_71" "the first enterprise: entry installed on the repository mints"
check "$CALLS" "6666666 GET $GH/repos/alpha/app/installation
7777777 GET $GH/repos/alpha/app/installation
7777777 POST $GH/app/installations/71/access_tokens" "an enterprise: entry not installed is passed over"
mint github.com beta app
check "$RC|$OUT" "0|ghs_6666666_61" "of two installed enterprise: entries the first in file order mints"
mint github.com delta app
check "$RC|$OUT|$ERR" \
  "1||gh-cc-id-app-token-mint: GET /repos/delta/app/installation as identities.enterprise:github.com/bigcorp.contributor answered 500: Server Error" \
  "an API error while trying an enterprise: entry exits 1"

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
    "1||gh-cc-id-app-token-mint: identities.repo:GitHub.com/acme/special.contributor has no decimal integer app-id|" \
    "an app-id of $app_id exits 1 naming app-id, with no API call"
done
for app_id in 9223372036854775808 9999999999999999999; do
  config "$(printf '%s\n' "$GOOD_CONFIG" | sed "s/^      app-id: 4444444\$/      app-id: $app_id/")"
  mint github.com acme special
  check "$RC|$OUT|$ERR|$CALLS" \
    "1||gh-cc-id-app-token-mint: identities.repo:GitHub.com/acme/special.contributor app-id $app_id is too large for this reader|" \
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
check "$RC|$OUT|$ERR" \
  "1||gh-cc-id-app-token-mint: identities.repo:GitHub.com/acme/special defines no App for the role approver" \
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
fresh
marker beta app 9 approver $((NOW + 3600))
mint github.com beta app 9
check "$RC|$OUT" "0|ghs_6666667_62" "a live approver marker mints with an enterprise: entry's approver App"
fresh
marker alpha app 9 approver $((NOW + 3600))
mint github.com alpha app 9
check "$RC|$OUT" "0|ghs_7777777_71" "with no enterprise: approver installed, a marker falls back to the default role"

# --- cache ------------------------------------------------------------------
fresh
mint github.com acme widgets
CACHE="$STATE/cache/org/github.com/acme/widgets/@contributor"
check "$(find "$CACHE" -perm 600 | wc -l | tr -d ' ')" 1 "the cache file is mode 600"
check "$(yq eval '.token' "$CACHE")" "ghs_1111111_51" "the cache holds the token"
check "$(yq eval '.["installation-id"]' "$CACHE")" "51" "the cache holds the installation ID"
mint github.com acme widgets
check "$RC|$OUT|$CALLS" "0|ghs_1111111_51|" "a cached token is reused with no API call"
# The org App 1111111 is installed on the selected repositories widgets and
# gadgets, and not on notinstalled.
mint github.com acme notinstalled
check "$RC|$OUT|$ERR" "1||gh-cc-id-app-token-mint: the App 1111111 is not installed on github.com/acme/notinstalled" \
  "an org entry's cached token is not served for a repository its installation does not cover"
mint github.com acme gadgets
check "$RC|$OUT|$CALLS" "0|ghs_1111111_51|1111111 GET $GH/repos/acme/gadgets/installation
1111111 POST $GH/app/installations/51/access_tokens" \
  "an org entry's token for one repository is not served for another; that one is minted"
printf 'token: ghs_stale\nexpires-at: %s\ninstallation-id: 51\n' $((NOW + 200)) >"$CACHE"
mint github.com acme widgets
check "$RC|$OUT" "0|ghs_1111111_51" "a token with five minutes or less left is minted afresh"
check "$(printf '%s\n' "$CALLS" | grep -c access_tokens)" 1 "the stale token cost one mint"
check "$(yq eval '.token' "$CACHE")" "ghs_1111111_51" "the fresh token replaces the stale one"
mint github.com acme special
check "$(ls "$STATE/cache/repo/github.com/acme/special")" "@contributor" "a repository entry is cached apart from its owner's"
fresh
mint github.com alpha app
mint github.com epsilon app
check "$RC|$OUT" "0|ghs_7777777_72" "an enterprise App's token for one org is not served for another"
mint github.com alpha app
check "$RC|$OUT" "0|ghs_7777777_71" "an enterprise App's cached token is served for its own repository"
check "$(printf '%s\n' "$CALLS" | grep -c '^7777777')" 0 "that token is served with no call as its App"
mint github.com alpha other
check "$RC|$OUT" "3|" "an enterprise App's cached token is not served for a repository of the org it is not installed on"

# --- credential helper ------------------------------------------------------
# helper <operation> <stdin> -- run the helper with the stub curl and
# github-ref first on PATH; leaves OUT, ERR and RC, and appends ERR to
# $SANDBOX/all.stderr.
helper() {
  rm -f "$SANDBOX/curl.calls"
  OUT=$(printf '%s' "$2" | PATH="$STUB_PATH" /bin/bash "$HELPER" "$1" 2>"$SANDBOX/stderr")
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
host=tenant.ghe.com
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

# --- gh-cc-id-app-name ------------------------------------------------------
run gh-cc-id-app-name --role=contributor --prefix=acme --label=rui
check "$RC|$OUT|$ERR" "0|acme CC Contrib:rui|" "a contributor's name carries its label"
run gh-cc-id-app-name --role=approver --prefix=bigcorp
check "$RC|$OUT|$ERR" "0|bigcorp CC Approve|" "an approver's name with no label leaves :<label> out"
run gh-cc-id-app-name --role=contributor --prefix=averyveryverylongorganization --label=x
check "$RC|$OUT|$ERR" \
  "1||gh-cc-id-app-name: the App name \"averyveryverylongorganization CC Contrib:x\" is 42 characters long, more than GitHub's 34" \
  "a name over 34 characters exits 1 naming it and its length"
run gh-cc-id-app-name --role=contributor --prefix=acme --label
check "$RC|$OUT|$ERR" "2||gh-cc-id-app-name: --label needs a value" "a bare --label exits 2"
run gh-cc-id-app-name --role=contributor --prefix=acme --label=
check "$RC|$OUT|$ERR" "2||gh-cc-id-app-name: --label needs a value" "an empty --label exits 2"
run gh-cc-id-app-name --role=contributor --prefix=acme --label=-x
check "$RC|$OUT" "2|" "a label with a leading hyphen exits 2"
run gh-cc-id-app-name --role=owner --prefix=acme
check "$RC|$OUT|$ERR" "2||gh-cc-id-app-name: --role is owner, not contributor or approver" "an unknown role exits 2"

# --- gh-cc-id-owner-resolve -------------------------------------------------
printf '{"login":"acme","type":"Organization"}' >"$SANDBOX/gh/users_acme.json"
printf '{"login":"rui","type":"User"}' >"$SANDBOX/gh/users_rui.json"
run gh-cc-id-owner-resolve github.com acme
check "$RC|$OUT|$ERR" "0||" "an organization passes"
run gh-cc-id-owner-resolve github.com rui
check "$RC|$OUT|$ERR" \
  "1||gh-cc-id-owner-resolve: rui on github.com is not an organization, and personal accounts are not supported" \
  "a personal account exits 1"
run gh-cc-id-owner-resolve github.com ghost
check "$RC|$OUT|$ERR" "1||gh-cc-id-owner-resolve: gh api users/ghost on github.com failed: Not Found" \
  "an unknown owner exits 1"
printf '{"data":{"viewer":{"enterprises":{"nodes":[{"slug":"othercorp","organizations":{"nodes":[]}},{"slug":"bigcorp","organizations":{"nodes":[{"login":"ACME"}]}}]}}}}' \
  >"$SANDBOX/gh/graphql.json"
echo 0 >"$SANDBOX/gh/graphql.rc"
run gh-cc-id-owner-resolve github.com acme --enterprise
check "$RC|$OUT|$ERR" "0|bigcorp|" "--enterprise prints the slug of the enterprise owning the org"
printf '{"data":{"viewer":{"enterprises":{"nodes":[{"slug":"othercorp","organizations":{"nodes":[]}}]}}}}' \
  >"$SANDBOX/gh/graphql.json"
run gh-cc-id-owner-resolve github.com acme --enterprise
check "$RC|$OUT|$ERR" "1||gh-cc-id-owner-resolve: no enterprise the gh account on github.com belongs to owns acme" \
  "--enterprise with no owning enterprise exits 1"
printf '{"errors":[{"type":"INSUFFICIENT_SCOPES","message":"needs read:enterprise"}]}' >"$SANDBOX/gh/graphql.json"
echo 1 >"$SANDBOX/gh/graphql.rc"
run gh-cc-id-owner-resolve github.com acme --enterprise
check "$RC|$OUT|$ERR" \
  "1||gh-cc-id-owner-resolve: the gh token for github.com lacks the read:enterprise scope; add it with: gh auth refresh --hostname github.com --scopes read:enterprise" \
  "--enterprise without read:enterprise exits 1 naming the scope"
run gh-cc-id-owner-resolve github.com
check "$RC|$OUT" "2|" "a missing owner exits 2"

# --- gh-cc-id-app-register --------------------------------------------------
FORM="$SANDBOX/form/register.html"
APPS="$STATE/apps"

# conversion <code> <app-id> <slug> <name> <key-file> -- the stub answers
# the code exchange for <code> with that App, its private key ending in a
# newline as GitHub's does, a client secret and a webhook secret.
conversion() {
  api anon POST "$GH/app-manifests/$1/conversions" 201 "$(PEM=$(cat "$5") I=$2 S=$3 N=$4 yq eval -n -o=json -I=0 \
    '{"id": env(I), "slug": strenv(S), "name": strenv(N), "client_id": "Iv1.client" + strenv(I),
      "client_secret": "CLIENTSECRET", "webhook_secret": "WEBHOOKSECRET", "pem": strenv(PEM) + "\n"}')"
}

# register <code> <arg>... -- run gh-cc-id-app-register in the background,
# then play the browser: a redirect carrying another state, one carrying
# none, and one carrying the form's state and <code>. Leaves OUT, ERR, RC,
# PAGE (the form), PORT, LISTEN (the addresses lsof reports listening on
# PORT), the HTTP status of each redirect in WRONG, MISSING and RIGHT, and
# AFTER, the status of a request once the script ended (000 when nothing
# listens).
register() {
  local code=$1 pid state i=0
  shift
  rm -rf "$SANDBOX/form" "$SANDBOX/curl.calls"
  PATH="$STUB_PATH" /bin/bash "$BIN/gh-cc-id-app-register" "$@" --form="$FORM" \
    >"$SANDBOX/reg.out" 2>"$SANDBOX/reg.err" &
  pid=$!
  while [ ! -s "$FORM" ] && [ "$i" -lt 100 ]; do
    sleep 0.1
    i=$((i + 1))
  done
  PAGE=$(cat "$FORM" 2>/dev/null)
  PORT=$(printf '%s' "$PAGE" | grep -o '127\.0\.0\.1:[0-9]*' | head -n 1)
  PORT=${PORT#*:}
  state=$(printf '%s' "$PAGE" | grep -o 'state=[0-9a-f]*' | head -n 1)
  state=${state#state=}
  LISTEN=$(lsof -nP -iTCP:"$PORT" -sTCP:LISTEN 2>/dev/null | tail -n +2 | awk '{print $9}')
  WRONG=$(curl -s -o /dev/null -w '%{http_code}' "http://127.0.0.1:$PORT/?code=wrongcode&state=0123")
  MISSING=$(curl -s -o /dev/null -w '%{http_code}' "http://127.0.0.1:$PORT/?code=wrongcode")
  RIGHT=$(curl -s -o /dev/null -w '%{http_code}' "http://127.0.0.1:$PORT/?code=$code&state=$state")
  wait "$pid"
  RC=$?
  AFTER=$(curl -s -o /dev/null -w '%{http_code}' "http://127.0.0.1:$PORT/?code=$code&state=$state")
  OUT=$(cat "$SANDBOX/reg.out")
  ERR=$(cat "$SANDBOX/reg.err")
  printf '%s\n%s\n' "$OUT" "$ERR" >>"$SANDBOX/all.stderr"
}

conversion code1 8888888 acme-cc-contrib-rui "acme CC Contrib:rui" "$CONFIG_DIR/acme-contributor.pem"
conversion wrongcode 1234567 wrong "wrong" "$CONFIG_DIR/acme-contributor.pem"
register code1 --host=github.com --org=acme --role=contributor --name="acme CC Contrib:rui" --label=rui
APP1="$APPS/github.com/acme/rui-contributor"
check "$RC|$ERR" "0|" "a registration that receives its redirect exits 0"
check "$OUT" "app-dir: $APP1
private-key: $APP1/private-key.pem
name: acme CC Contrib:rui
slug: acme-cc-contrib-rui
app-id: 8888888
client-id: Iv1.client8888888" "it prints the App directory, the key's path and the App's identifiers"
check "$LISTEN" "127.0.0.1:$PORT" "the listener listens on 127.0.0.1 alone"
check "$WRONG|$MISSING|$RIGHT" "400|400|200" "a redirect with another state or none gets an error page; the right one is taken"
check "$AFTER" "000" "the listener stops after the redirect it takes"
check "$(cat "$SANDBOX/curl.calls")" "anon POST $GH/app-manifests/code1/conversions" \
  "only the code of the redirect carrying the state is exchanged"
check "$(test -e "$FORM" && echo kept || echo removed)" removed "the form is removed when the listener stops"
MANIFEST=$(printf '%s' "$PAGE" | python3 -c '
import html, re, sys
print(html.unescape(re.search(r"name=\"manifest\" value=\"([^\"]*)\"", sys.stdin.read()).group(1)))')
check "$(printf '%s' "$MANIFEST" | yq eval -p=json -o=json -I=0 \
  '[.name, .url, (.redirect_url | test("^http://127\\.0\\.0\\.1:[0-9]+/$")), .public, .hook_attributes.active, .default_permissions]')" \
  '["acme CC Contrib:rui","https://github.com/acme",true,false,false,{"contents":"write","pull_requests":"write","issues":"write","metadata":"read","organization_projects":"write"}]' \
  "the form carries the contributor preset with the name, url and redirect_url filled in"
check "$(printf '%s' "$PAGE" | grep -o 'action="[^"]*"' | sed 's/state=[0-9a-f]*/state=S/')" \
  'action="https://github.com/organizations/acme/settings/apps/new?state=S"' "the form posts to the org's new-App page"
check "$(find "$APP1/private-key.pem" -perm 600 | wc -l | tr -d ' ')" 1 "private-key.pem is mode 600"
check "$(cmp -s "$APP1/private-key.pem" "$CONFIG_DIR/acme-contributor.pem" && echo same)" same "private-key.pem is the key GitHub returned"
check "$(yq eval -o=json -I=0 '.' "$APP1/app.yml")" \
  '{"schema-version":1,"kind":"org","host":"github.com","org":"acme","label":"rui","role":"contributor","name":"acme CC Contrib:rui","slug":"acme-cc-contrib-rui","app-id":8888888,"client-id":"Iv1.client8888888","private-key":"private-key.pem"}' \
  "app.yml carries every field for an org App"
check "$(grep -rlE 'CLIENTSECRET|WEBHOOKSECRET' "$APP1" | wc -l | tr -d ' ')" 0 "neither secret is saved"
run gh-cc-id-app-register --host=github.com --org=acme --role=contributor --name=x --label=rui --form="$FORM"
check "$RC|$OUT|$ERR" "1||gh-cc-id-app-register: $APP1 already holds an App; move it aside to register another" \
  "an App directory already holding an App is refused"
run gh-cc-id-app-register --host=github.com --org=acme --role=contributor --name=x --label --form="$FORM"
check "$RC|$OUT|$ERR" "2||gh-cc-id-app-register: --label needs a value" "a bare --label exits 2"

conversion code2 9999999 bigcorp-cc-approve "bigcorp CC Approve" "$CONFIG_DIR/acme-approver.pem"
register code2 --host=github.com --org=acme --role=approver --name="bigcorp CC Approve" --enterprise=bigcorp
APP2="$APPS/github.com/bigcorp/approver"
check "$RC|$ERR" "0|" "an enterprise registration exits 0"
check "$(printf '%s' "$PAGE" | grep -c 'organizations/acme/settings/apps/new')" 1 \
  "an enterprise App is registered by its org"
check "$(yq eval -o=json -I=0 '.' "$APP2/app.yml")" \
  '{"schema-version":1,"kind":"enterprise","host":"github.com","org":"acme","enterprise":"bigcorp","role":"approver","name":"bigcorp CC Approve","slug":"bigcorp-cc-approve","app-id":9999999,"client-id":"Iv1.client9999999","private-key":"private-key.pem"}' \
  "app.yml carries every field for an enterprise App, under <enterprise>/<role>"

# --- gh-cc-id-app-installed and gh-cc-id-app-owner ---------------------------
api 8888888 GET "$GH/app/installations?per_page=100" 200 '[{"id":5,"account":{"login":"other"}}]'
run gh-cc-id-app-installed --app-dir="$APP1" --timeout=0
check "$RC|$OUT|$ERR" "3||gh-cc-id-app-installed: the App acme CC Contrib:rui is not installed on acme after 0 seconds" \
  "an App whose installation list lacks the org is not reported installed"
api 8888888 GET "$GH/app/installations?per_page=100" 200 '[{"id":5,"account":{"login":"other"}},{"id":7,"account":{"login":"ACME"}}]'
run gh-cc-id-app-installed --app-dir="$APP1" --timeout=0
check "$RC|$OUT|$ERR" "0|7|" "an App whose installation list shows the org exits 0 with the installation ID"
api 8888888 GET "$GH/app/installations?per_page=100" 401 '{"message":"Bad credentials"}'
run gh-cc-id-app-installed --app-dir="$APP1"
check "$RC|$OUT|$ERR" "1||gh-cc-id-app-installed: GET /app/installations answered 401: Bad credentials" \
  "an API error exits 1"
run gh-cc-id-app-installed --app-dir="$APP1" --timeout
check "$RC" 2 "a bare --timeout exits 2"

api 9999999 GET "$GH/app" 200 '{"slug":"bigcorp-cc-approve","owner":{"login":"acme"}}'
run gh-cc-id-app-owner --app-dir="$APP2" --timeout=0
check "$RC|$OUT|$ERR" "3||gh-cc-id-app-owner: the App bigcorp CC Approve is not owned by the enterprise bigcorp after 0 seconds" \
  "an App still owned by the org is not reported transferred"
api 9999999 GET "$GH/app" 200 '{"slug":"bigcorp-cc-approve","owner":{"slug":"BigCorp","name":"Big Corp"}}'
run gh-cc-id-app-owner --app-dir="$APP2" --timeout=0
check "$RC|$OUT|$ERR" "0||" "an App GET /app shows owned by the enterprise exits 0"
run gh-cc-id-app-owner --app-dir="$APP1" --timeout=0
check "$RC|$OUT|$ERR" "1||gh-cc-id-app-owner: $APP1/app.yml names no enterprise" "an org App has no enterprise to check"

# --- gh-cc-id-1password-push ------------------------------------------------
printf '%s' '[{"url":"my.1password.com","email":"rui@example.com","user_uuid":"USERONE","account_uuid":"A1"},
{"url":"team.1password.com","email":"rui@example.com","user_uuid":"USERTWO","account_uuid":"A2"}]' \
  >"$SANDBOX/op/accounts.json"
printf '%s' '[{"id":"VAULTA","name":"Shared"},{"id":"VAULTB","name":"Other"}]' >"$SANDBOX/op/vaults.json"
ITEMS="$SANDBOX/op/items/VAULTA"

run gh-cc-id-1password-push --app-dir="$APP1" --account=My.1Password.com --vault=Shared
check "$RC|$OUT|$ERR" "0|org:github.com/acme-rui-contributor created in the vault Shared|" \
  "push creates the item, the account matched by URL ignoring case"
ITEM="$ITEMS/VAULTA-1.json"
check "$(yq eval -p=json -o=json -I=0 '[.title, .category, .tags]' "$ITEM")" \
  '["org:github.com/acme-rui-contributor","API_CREDENTIAL",["gh-cc-id"]]' "the item is an API Credential item tagged gh-cc-id, titled as specified"
check "$(yq eval -p=json -o=yaml '.fields[] | select(.label == "app-id") | .value' "$ITEM")" 8888888 \
  "the item carries an app-id field"
check "$(yq eval -p=json -o=json -I=0 '[.fields[] | select(.id == "private-key") | .type]' "$ITEM")" '["CONCEALED"]' \
  "the item holds one concealed field with ID private-key"
check "$(yq eval -p=json '.fields[] | select(.id == "private-key") | .value' "$ITEM")" \
  "$(cat "$APP1/private-key.pem")" "that field holds the App's private key as private-key.pem holds it"
check "$(grep -c 'BEGIN' "$SANDBOX/op.argv")" 0 "the private key is in no op argument"
check "$(grep -vc -e '^account list' -e '--account USERONE' "$SANDBOX/op.argv")" 0 \
  "every op call after account list names the account by its user ID"
run gh-cc-id-1password-push --app-dir="$APP1" --account=USERONE --vault=VAULTA
check "$RC|$OUT|$(find "$ITEMS" -name '*.json' | wc -l | tr -d ' ')" \
  "0|org:github.com/acme-rui-contributor updated in the vault VAULTA|1" "pushing again updates the item rather than adding one"
run gh-cc-id-1password-push --app-dir="$APP1" --account=rui@example.com --vault=Shared
check "$RC|$OUT|$ERR" \
  "1||gh-cc-id-1password-push: --account rui@example.com matches more than one account: USERONE my.1password.com rui@example.com;USERTWO team.1password.com rui@example.com" \
  "an account value matching two accounts exits 1 naming both"
run gh-cc-id-1password-push --app-dir="$APP1" --account=nobody --vault=Shared
check "$RC|$OUT|$ERR" \
  "1||gh-cc-id-1password-push: --account nobody matches no account op reports: USERONE my.1password.com rui@example.com, USERTWO team.1password.com rui@example.com" \
  "an account value matching none exits 1"
run gh-cc-id-1password-push --app-dir="$APP1" --account=USERONE --vault=Nope
check "$RC|$OUT|$ERR" "1||gh-cc-id-1password-push: --vault Nope is not a vault of the account: VAULTA Shared, VAULTB Other" \
  "a vault op vault list does not report exits 1"
run gh-cc-id-1password-push --app-dir="$APP2" --account=USERONE --vault=Shared
check "$RC|$OUT" "0|enterprise:github.com/bigcorp-approver created in the vault Shared" \
  "an enterprise App's item is titled by its enterprise"

# Two more Apps for acme, from App directories made by hand: a second
# contributor labelled ana, and an approver labelled rui.
APP3="$APPS/github.com/acme/ana-contributor"
mkdir -p "$APP3"
cp "$CONFIG_DIR/widgets-contributor.pem" "$APP3/private-key.pem"
yq eval '.label = "ana" | .["app-id"] = 5555555 | .slug = "acme-cc-contrib-ana" | .name = "acme CC Contrib:ana"' \
  "$APP1/app.yml" >"$APP3/app.yml"
run gh-cc-id-1password-push --app-dir="$APP3" --account=USERONE --vault=Shared
check "$RC" 0 "a second App for the same org and role is pushed"
APP4="$APPS/github.com/acme/rui-approver"
mkdir -p "$APP4"
cp "$CONFIG_DIR/acme-approver.pem" "$APP4/private-key.pem"
yq eval '.role = "approver" | .["app-id"] = 8888889 | .slug = "acme-cc-approve-rui" | .name = "acme CC Approve:rui"' \
  "$APP1/app.yml" >"$APP4/app.yml"
run gh-cc-id-1password-push --app-dir="$APP4" --account=USERONE --vault=Shared
check "$RC|$OUT" "0|org:github.com/acme-rui-approver created in the vault Shared" "an approver App is pushed"

# --- gh-cc-id-1password-pull ------------------------------------------------
rm -f "$CONFIG" "$CONFIG_DIR"/*.pem
run gh-cc-id-1password-pull --account=USERONE --vault=Shared --list
check "$RC|$(printf '%s\n' "$OUT" | sort | tr '\n' ';')" \
  "0|VAULTA-1 org:github.com/acme-rui-contributor;VAULTA-2 enterprise:github.com/bigcorp-approver;VAULTA-3 org:github.com/acme-ana-contributor;VAULTA-4 org:github.com/acme-rui-approver;" \
  "--list prints every gh-cc-id item's ID and title"
check "$(test -e "$CONFIG" && echo written || echo none)" none "--list writes nothing"

run gh-cc-id-1password-pull --account=USERONE --vault=Shared --item=enterprise:github.com/bigcorp-approver
check "$RC|$ERR" "1|gh-cc-id-1password-pull: the resulting config defines no contributor role in any entry; nothing was written" \
  "a pull leaving no contributor role exits 1"
check "$(test -e "$CONFIG" && echo written || echo none)|$(find "$CONFIG_DIR" -name '*.pem' | wc -l | tr -d ' ')" "none|0" \
  "that pull writes neither the config nor a key"

run gh-cc-id-1password-pull --account=USERONE --vault=Shared --item=org:github.com/acme-rui-contributor \
  --item=org:github.com/acme-ana-contributor
check "$RC|$ERR" \
  "1|gh-cc-id-1password-pull: the items org:github.com/acme-rui-contributor and org:github.com/acme-ana-contributor both give org:github.com/acme the role contributor; nothing was written" \
  "two items for the same entry and role exit 1 naming both"
check "$(test -e "$CONFIG" && echo written || echo none)|$(find "$CONFIG_DIR" -name '*.pem' | wc -l | tr -d ' ')" "none|0" \
  "that pull writes neither the config nor a key"

run gh-cc-id-1password-pull --account=USERONE --vault=Shared --label=RUI
check "$RC|$ERR" "0|" "--label selects the items carrying that label"
KEY="$CONFIG_DIR/github.com-acme-acme-cc-contrib-rui-contributor.pem"
check "$OUT" "org:github.com/acme contributor: $KEY
org:github.com/acme approver: $CONFIG_DIR/github.com-acme-acme-cc-approve-rui-approver.pem
config: $CONFIG" "the pull names each entry, its key file and the config"
check "$(head -n 1 "$CONFIG")" "schema-version: 2" "a config the pull creates starts with schema-version: 2"
check "$(yq eval -o=json -I=0 '.' "$CONFIG")" \
  '{"schema-version":2,"default-role":"contributor","agent-roles":{"sdlc:pr-approver":"approver"},"identities":{"org:github.com/acme":{"contributor":{"app-id":8888888,"private-key":"github.com-acme-acme-cc-contrib-rui-contributor.pem"},"approver":{"app-id":8888889,"private-key":"github.com-acme-acme-cc-approve-rui-approver.pem"}}}}' \
  "each item becomes a role of the org: entry, with its app-id and key file"
check "$(find "$KEY" -perm 600 | wc -l | tr -d ' ')" 1 "the key file is mode 600"
check "$(cmp -s "$KEY" "$APP1/private-key.pem" && echo same)" same \
  "the pulled key file is, byte for byte, the key register saved from GitHub's newline-ended pem and the push stored"
installed 8888888 "$GH" acme widgets 81
fresh
mint github.com acme widgets
check "$RC|$OUT" "0|ghs_8888888_81" "the mint signs with the pulled App"

rm -f "$CONFIG" "$CONFIG_DIR"/*.pem
run gh-cc-id-1password-pull --account=USERONE --vault=Shared --item=org:github.com/acme-rui-contributor
check "$RC|$ERR|$(yq eval -o=json -I=0 '.' "$CONFIG")" \
  '0||{"schema-version":2,"default-role":"contributor","identities":{"org:github.com/acme":{"contributor":{"app-id":8888888,"private-key":"github.com-acme-acme-cc-contrib-rui-contributor.pem"}}}}' \
  "a contributor-only pull writes no agent-roles"
fresh
mint github.com acme widgets
check "$RC|$OUT|$ERR" "0|ghs_8888888_81|" "the mint accepts the config a contributor-only pull wrote"
run gh-cc-id-1password-pull --account=USERONE --vault=Shared --item=org:github.com/acme-rui-approver
check "$RC|$ERR|$(yq eval -o=json -I=0 '.["agent-roles"]' "$CONFIG")" '0||{"sdlc:pr-approver":"approver"}' \
  "a later pull that adds an approver role writes agent-roles"

config 'schema-version: 2
default-role: approver
agent-roles: {}
note: kept
identities:
  repo:github.com/acme/private: user
  org:github.com/acme: user
  org:github.com/acme2:
    approver:
      app-id: 3
      private-key: other.pem'
run gh-cc-id-1password-pull --account=USERONE --vault=Shared --item=org:github.com/acme-ana-contributor \
  --item=enterprise:github.com/bigcorp-approver
check "$RC|$ERR" "0|" "a pull into an existing config exits 0"
check "$(yq eval -o=json -I=0 '.' "$CONFIG")" \
  '{"schema-version":2,"default-role":"approver","agent-roles":{},"note":"kept","identities":{"repo:github.com/acme/private":"user","org:github.com/acme":{"contributor":{"app-id":5555555,"private-key":"github.com-acme-acme-cc-contrib-ana-contributor.pem"}},"org:github.com/acme2":{"approver":{"app-id":3,"private-key":"other.pem"}},"enterprise:github.com/bigcorp":{"approver":{"app-id":9999999,"private-key":"github.com-bigcorp-bigcorp-cc-approve-approver.pem"}}}}' \
  "the pull keeps every key and entry it does not write, and leaves default-role and agent-roles alone"

config 'schema-version: 2
default-role: contributor
identities:
  org:GitHub.com/Acme:
    approver:
      app-id: 3
      private-key: acme-approver.pem'
run gh-cc-id-1password-pull --account=USERONE --vault=Shared --item=org:github.com/acme-rui-contributor
check "$RC|$ERR|$OUT" "0||org:GitHub.com/Acme contributor: $CONFIG_DIR/github.com-acme-acme-cc-contrib-rui-contributor.pem
config: $CONFIG" "a pull names the entry it wrote by the config's own key"
check "$(yq eval -o=json -I=0 '.identities' "$CONFIG")" \
  '{"org:GitHub.com/Acme":{"approver":{"app-id":3,"private-key":"acme-approver.pem"},"contributor":{"app-id":8888888,"private-key":"github.com-acme-acme-cc-contrib-rui-contributor.pem"}}}' \
  "a pull writes the role into the existing key whose host and owner match ignoring case"
fresh
mint github.com acme widgets
check "$RC|$OUT|$ERR" "0|ghs_8888888_81|" "the mint accepts the config that pull wrote"

config 'schema-version: 1
default-role: contributor
identities: {}'
run gh-cc-id-1password-pull --account=USERONE --vault=Shared --label=rui
check "$RC|$ERR|$(yq eval '.["schema-version"]' "$CONFIG")" \
  "1|gh-cc-id-1password-pull: $CONFIG has schema-version 1, lower than 2; nothing was written|1" \
  "an existing config of schema-version 1 is refused and left alone"
run gh-cc-id-1password-pull --account=USERONE --vault=Shared --label=rui --list
check "$RC" 2 "--label and --list together exit 2"

# --- listing accounts and vaults --------------------------------------------
for exe in gh-cc-id-1password-push gh-cc-id-1password-pull; do
  run "$exe" --list-accounts
  check "$RC|$OUT|$ERR" "0|USERONE my.1password.com rui@example.com
USERTWO team.1password.com rui@example.com|" "$exe --list-accounts prints each account's user ID, URL and email"
  run "$exe" --account=My.1Password.com --list-vaults
  check "$RC|$OUT|$ERR" "0|VAULTA Shared
VAULTB Other|" "$exe --list-vaults prints the ID and name of each of the account's vaults"
  run "$exe" --account=nobody --list-vaults
  check "$RC|$OUT" "1|" "$exe --list-vaults with an account matching none exits 1"
  for args in "--list-accounts --account=USERONE" "--list-vaults" "--account=USERONE --vault=Shared --list-vaults" \
    "--list-accounts --list-vaults --account=USERONE"; do
    read -ra argv <<<"$args"
    run "$exe" "${argv[@]}"
    check "$RC|$OUT" "2|" "$exe $args exits 2"
  done
done

# --- each listed ID selects its own row -------------------------------------
# Accounts whose URLs and emails overlap, two vaults of one name, and two
# items of one title: the ID each listing prints resolves to that row alone.
printf '%s' '[{"url":"x.1password.com","email":"a@example.com","user_uuid":"USERONE"},
{"url":"x.1password.com","email":"b@example.com","user_uuid":"USERXB"},
{"url":"y.1password.com","email":"a@example.com","user_uuid":"USERYA"}]' >"$SANDBOX/op/accounts.json"
printf '%s' '[{"id":"VAULTA","name":"Shared"},{"id":"VAULTC","name":"Shared"}]' >"$SANDBOX/op/vaults.json"
rm -f "$CONFIG" "$CONFIG_DIR"/*.pem
for exe in gh-cc-id-1password-push gh-cc-id-1password-pull; do
  run "$exe" --list-accounts
  check "$RC|$OUT" "0|USERONE x.1password.com a@example.com
USERXB x.1password.com b@example.com
USERYA y.1password.com a@example.com" "$exe --list-accounts prints accounts whose URL and email overlap"
  for id in $(printf '%s\n' "$OUT" | cut -d' ' -f1); do
    rm -f "$SANDBOX/op.argv"
    run "$exe" --account="$id" --list-vaults
    check "$(grep '^vault list' "$SANDBOX/op.argv")" "vault list --account $id --format=json" \
      "$exe --account=$id selects the account that line lists"
  done
  run "$exe" --account=USERONE --list-vaults
  check "$RC|$OUT" "0|VAULTA Shared
VAULTC Shared" "$exe --list-vaults prints two vaults of one name, each with its ID"
  for id in $(printf '%s\n' "$OUT" | cut -d' ' -f1); do
    rm -f "$SANDBOX/op.argv"
    if [ "$exe" = gh-cc-id-1password-push ]; then
      run "$exe" --app-dir="$APP1" --account=USERONE --vault="$id"
    else
      run "$exe" --account=USERONE --vault="$id" --list
    fi
    check "$RC|$(grep '^item list' "$SANDBOX/op.argv" | sed 's/ --tags.*//')" "0|item list --account USERONE --vault $id" \
      "$exe --vault=$id selects the vault that line lists"
  done
  if [ "$exe" = gh-cc-id-1password-push ]; then
    run "$exe" --app-dir="$APP1" --account=USERONE --vault=Shared
  else
    run "$exe" --account=USERONE --vault=Shared --list
  fi
  check "$RC|$OUT|$ERR" "1||$exe: --vault Shared names more than one vault: VAULTA VAULTC" \
    "$exe refuses a vault name two vaults carry"
done
yq eval -p=json -o=json '.id = "VAULTA-5"' "$ITEMS/VAULTA-1.json" >"$ITEMS/VAULTA-5.json"
run gh-cc-id-1password-pull --account=USERONE --vault=VAULTA --list
check "$RC|$(printf '%s\n' "$OUT" | grep -- '-rui-contributor$' | sort | tr '\n' ';')" \
  "0|VAULTA-1 org:github.com/acme-rui-contributor;VAULTA-5 org:github.com/acme-rui-contributor;" \
  "--list prints two items of one title, each with its ID"
for id in VAULTA-1 VAULTA-5; do
  rm -f "$SANDBOX/op.argv" "$CONFIG" "$CONFIG_DIR"/*.pem
  run gh-cc-id-1password-pull --account=USERONE --vault=VAULTA --item="$id"
  check "$RC|$(grep '^item get' "$SANDBOX/op.argv" | cut -d' ' -f3 | sort -u)" "0|$id" \
    "--item=$id selects the item that line lists"
done
run gh-cc-id-1password-pull --account=USERONE --vault=VAULTA --item=org:github.com/acme-rui-contributor
check "$RC|$OUT|$ERR" \
  "1||gh-cc-id-1password-pull: --item org:github.com/acme-rui-contributor matches more than one gh-cc-id item in the vault VAULTA: VAULTA-1 VAULTA-5" \
  "--item refuses a title two items carry"
run gh-cc-id-1password-pull --account=USERONE --vault=VAULTA --item=org:github.com/nobody-contributor
check "$RC|$OUT|$ERR" \
  "1||gh-cc-id-1password-pull: --item org:github.com/nobody-contributor matches no gh-cc-id item in the vault VAULTA" \
  "--item refuses a value naming no item"

# --- no secret on any output ------------------------------------------------
check "$(grep -cE 'ghs_[0-9]+_[0-9]+|eyJ' "$SANDBOX/all.stderr")" 0 "no run printed a token or a JWT on stderr"
check "$(grep -cE 'PRIVATE KEY|CLIENTSECRET|WEBHOOKSECRET' "$SANDBOX/all.stderr")" 0 \
  "no run printed key material, a client secret or a webhook secret"

echo
if [ "$FAILURES" -eq 0 ]; then
  echo "All cases passed."
  exit 0
fi
echo "$FAILURES case(s) failed."
exit 1
