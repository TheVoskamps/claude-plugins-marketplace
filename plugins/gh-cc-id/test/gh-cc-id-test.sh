#!/usr/bin/env bash
#
# gh-cc-id-test.sh -- drive every executable under plugins/gh-cc-id/bin/,
# the gh and git shims and the grant hooks under the bash 3.2 macOS ships,
# against stubs of curl, gh and op that play the GitHub API, the GitHub CLI
# and the 1Password CLI. The mint is covered for every exit status,
# --dry-run, --role, entry precedence across repo:, org: and enterprise:
# entries, `user` entries, the ghe.com API base and the cache; the
# credential helper for its answers; the registration flow for its
# listener, its state check and what it saves; the 1Password push and pull
# for what they write; the gh shim for the target and the token of each
# call, its protected-key check, grants, origin lookups, retries and what it
# refuses; the session environment and the git shim for what git does under
# them, the git shim's retries included; the grant hooks for the grants they
# write and revoke, and the file guard for what it denies; and where
# github-ref is found, from an installed plugin and from a plugin override.
#
# Needs mikefarah yq v4 or higher, git, openssl, python3, curl, lsof and pgrep
# on PATH, and plugins/github-tools/bin/github-ref in the same checkout. Reaches
# no network beyond 127.0.0.1. One push case needs git 2.46 or later, and is
# skipped under an older git.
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
unset GH_CC_ID_GITHUB_REF_DIR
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
# App ID from the JWT's iss claim, `token` when the bearer is an installation
# token, which it logs to $STUB_DIR/curl.tokens, `anon` when no bearer is
# sent, and logs `<iss> <method> <url>` to $STUB_DIR/curl.calls and its
# argument list to $STUB_DIR/curl.argv. While $STUB_DIR/curl.hold exists it
# waits 3 seconds before it answers. It answers from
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
  *'Bearer ghs_'*)
    iss=token
    bearer=${cfg#*Bearer }
    printf '%s\n' "${bearer%%\"*}" >>"$STUB_DIR/curl.tokens"
    ;;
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
[ ! -e "$STUB_DIR/curl.hold" ] || /bin/sleep 3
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
# The installations on an org itself, for a target that is the owner alone.
api 1111111 GET "$GH/orgs/acme/installation" 200 '{"id":51}'
api 3333333 GET "https://api.tenant.ghe.com/orgs/mobilize/installation" 200 '{"id":53}'
api 6666666 GET "$GH/orgs/beta/installation" 200 '{"id":61}'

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

# fresh -- drop every cached token.
fresh() {
  rm -rf "$STATE/cache"
}

NOW=$(date +%s)

# --- usage and part rules ---------------------------------------------------
config "$GOOD_CONFIG"
for args in "" "github.com acme" "github.com acme widgets 7" "github.com acme widgets 7 x" \
  "--role github.com acme widgets" "--role owner github.com acme widgets" "--role= github.com acme widgets" \
  "--role=Approver github.com acme widgets" "--role contributor" "--bogus github.com acme widgets"; do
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
mint github.com acme widgets --role approver
check "$RC|$OUT" "2|" "a role flag after the repository is a usage error"

# --- yq ---------------------------------------------------------------------
rm -f "$CONFIG"
mkdir -p "$SANDBOX/noyq"
ln -s "$(command -v bash)" "$SANDBOX/noyq/bash"
ln -s "$GITHUB_TOOLS_BIN/github-ref" "$SANDBOX/noyq/github-ref"
# github-ref's prerequisites; this mint makes no gh call, so its gh fails.
ln -s "$(command -v git)" "$SANDBOX/noyq/git"
ln -s "$(command -v ssh)" "$SANDBOX/noyq/ssh"
printf '#!/bin/sh\necho "stub gh: not expected" >&2\nexit 1\n' >"$SANDBOX/noyq/gh"
chmod +x "$SANDBOX/noyq/gh"
mint --path "$SANDBOX/noyq" github.com acme widgets
check "$RC|$OUT|$ERR" "1||gh-cc-id-app-token-mint: yq is not on PATH; mikefarah yq v4 or higher is needed" \
  "no yq: exit 1 naming yq, before the absent config"
mkdir -p "$SANDBOX/oldyq"
printf '#!/bin/sh\necho "yq 3.4.3"\n' >"$SANDBOX/oldyq/yq"
chmod +x "$SANDBOX/oldyq/yq"
mint --path "$SANDBOX/oldyq:$SANDBOX/noyq" github.com acme widgets
check "$RC|$OUT|$ERR" "1||gh-cc-id-app-token-mint: the yq on PATH is not mikefarah yq v4 or higher: yq 3.4.3" \
  "another yq: exit 1 naming yq"
mv "$SANDBOX/noyq/ssh" "$SANDBOX/noyq-ssh"
mint --path "$SANDBOX/noyq" github.com acme widgets
check "$RC|$OUT|$ERR" "1||github-ref: ssh is not on PATH
gh-cc-id-app-token-mint: github-ref repo failed (exit 1)" \
  "github-ref repo failing other than by refusing: exit 1 below its stderr"
mv "$SANDBOX/noyq-ssh" "$SANDBOX/noyq/ssh"

# The stub github-ref in $SANDBOX/failref fails when its last argument is
# the contents of $SANDBOX/failref.on, and runs the real one otherwise.
mkdir -p "$SANDBOX/failref"
cat >"$SANDBOX/failref/github-ref" <<EOF
#!/bin/bash
if [ "\${!#}" = "\$(cat "$SANDBOX/failref.on")" ]; then
  echo 'stub github-ref: broken' >&2
  exit 1
fi
exec "$GITHUB_TOOLS_BIN/github-ref" "\$@"
EOF
chmod +x "$SANDBOX/failref/github-ref"
printf '%s\n' github.com/acme/x >"$SANDBOX/failref.on"
OUT=$(PATH="$SANDBOX/failref:$STUB_PATH" /bin/bash "$BIN/gh-cc-id-app-name" --role=contributor --prefix=acme 2>"$SANDBOX/stderr")
RC=$?
check "$RC|$OUT|$(cat "$SANDBOX/stderr")" "1||stub github-ref: broken
gh-cc-id-app-name: github-ref repo failed (exit 1)" \
  "an owner check github-ref fails other than by refusing: exit 1 below its stderr, not a refused flag"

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
mint --role approver github.com acme private
check "$RC|$OUT|$ERR|$CALLS" "3|||" "a user repository entry with --role approver: exit 3"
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

# --- roles ------------------------------------------------------------------
fresh
# A file under the state directory that names a live role for a pull request
# chooses no role.
mkdir -p "$STATE/markers/github.com/acme/widgets"
printf 'role: approver\nexpires-at: %s\n' $((NOW + 3600)) >"$STATE/markers/github.com/acme/widgets/pr7"
mint github.com acme widgets
check "$RC|$OUT" "0|ghs_1111111_51" "with no --role the default role mints, whatever files the state directory holds"
rm -rf "$STATE/markers"
GH_CC_ID_ROLE=approver ROLE=approver mint github.com acme widgets
check "$RC|$OUT" "0|ghs_1111111_51" "no environment variable selects a role"
fresh
rm -f "$SANDBOX/curl.argv"
mint --role approver github.com acme widgets
check "$RC|$OUT|$ERR" "0|ghs_2222222_52|" "--role approver mints with the approver App"
check "$(grep -- '--data' "$SANDBOX/curl.argv" | sed 's/.*--data //; s/ -w.*//')" \
  '{"repositories":["widgets"],"permissions":{"pull_requests":"write"}}' \
  "  asking for a token for the repository alone, with pull-request permissions alone"
check "$(grep -rl ghs_2222222_52 "$STATE" 2>/dev/null)" "" "no file under the state directory holds the approver token"
api 2222222 GET "$GH/orgs/acme/installation" 200 '{"id":52}'
rm -f "$SANDBOX/curl.argv"
mint --role approver github.com acme ''
check "$RC|$OUT|$ERR|$(grep -- '--data' "$SANDBOX/curl.argv" | sed 's/.*--data //; s/ -w.*//')" \
  '0|ghs_2222222_52||{"permissions":{"pull_requests":"write"}}' \
  "--role approver for the owner alone asks for pull-request permissions alone"
rm -f "$SANDBOX/api/2222222/GET$(printf '%s' "$GH/orgs/acme/installation" | tr '/:?=&' '_____')"
# A yq that fails, or prints nothing or what is not JSON, on any expression
# naming pull_requests leaves the scope the mint asks for as it is.
mkdir -p "$SANDBOX/badyq"
for bad in 'exit 1' 'exit 0' 'echo "{"; exit 0'; do
  printf '#!/bin/bash\ncase "$*" in\n  *pull_requests*) %s ;;\nesac\nexec %q "$@"\n' "$bad" "$(command -v yq)" >"$SANDBOX/badyq/yq"
  chmod +x "$SANDBOX/badyq/yq"
  rm -f "$SANDBOX/curl.argv"
  mint --path "$SANDBOX/badyq:$STUB_PATH" --role approver github.com acme widgets
  check "$RC|$OUT|$(grep -- '--data' "$SANDBOX/curl.argv" | sed 's/.*--data //; s/ -w.*//')" \
    '0|ghs_2222222_52|{"repositories":["widgets"],"permissions":{"pull_requests":"write"}}' \
    "with a yq that does \`$bad\` on pull_requests, --role approver still asks for the scoped token"
done
mint --role=approver github.com acme widgets
check "$RC|$OUT|$(printf '%s\n' "$CALLS" | grep -c '^2222222 POST')" "0|ghs_2222222_52|1" \
  "a second approver mint asks GitHub for its own token"
rm -f "$SANDBOX/curl.argv"
mint --role contributor github.com acme widgets
check "$RC|$OUT|$(printf '%s\n' "$CALLS" | grep -c POST)|$(grep -c -- '--data' "$SANDBOX/curl.argv")" "0|ghs_1111111_51|1|0" \
  "--role default-role mints, asking for the installation's own repositories and permissions"
mint --role contributor github.com acme widgets
check "$RC|$OUT|$CALLS" "0|ghs_1111111_51|" "--role default-role is served from the cache"
mint --role approver github.com acme special
check "$RC|$OUT|$ERR" \
  "1||gh-cc-id-app-token-mint: identities.repo:GitHub.com/acme/special defines no App for the role approver" \
  "--role naming a role the entry does not define exits 1"
fresh
mint --role approver github.com beta app
check "$RC|$OUT" "0|ghs_6666667_62" "--role approver mints with an enterprise: entry's approver App"
check "$(find "$STATE/cache" -type f 2>/dev/null)" "" "an enterprise: entry's approver token is not cached"
mint --role approver github.com alpha app
check "$RC|$OUT" "3|" "with no enterprise: approver installed on the repository, --role approver exits 3"
chmod 000 "$CONFIG_DIR/acme-approver.pem"
if [ -r "$CONFIG_DIR/acme-approver.pem" ]; then
  echo "SKIP  an unreadable approver key (running as a user who reads any file)"
else
  mint --role approver github.com acme widgets
  check "$RC|$OUT|$ERR" "1||gh-cc-id-app-token-mint: the private key $CONFIG_DIR/acme-approver.pem is unreadable" \
    "--role approver with an unreadable approver key exits 1 and prints no token"
fi
chmod 600 "$CONFIG_DIR/acme-approver.pem"
config "${GOOD_CONFIG/default-role: contributor/default-role: approver}"
fresh
mint --role approver github.com acme widgets
check "$RC|$OUT|$(yq eval '.token' "$STATE/cache/org/github.com/acme/widgets/@approver")" \
  "0|ghs_2222222_52|ghs_2222222_52" "--role approver as the default role caches its token"
chmod 000 "$CONFIG_DIR/acme-approver.pem"
if [ -r "$CONFIG_DIR/acme-approver.pem" ]; then
  echo "SKIP  an unreadable default-role key beside its cached token (running as a user who reads any file)"
else
  mint --role approver github.com acme widgets
  check "$RC|$OUT|$ERR|$CALLS" "1||gh-cc-id-app-token-mint: the private key $CONFIG_DIR/acme-approver.pem is unreadable|" \
    "--role approver as the default role, its token cached, with an unreadable key exits 1 and prints no token"
fi
chmod 600 "$CONFIG_DIR/acme-approver.pem"
config "$GOOD_CONFIG"
fresh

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
check "$RC|$OUT" "1|quit=1" "get on a failed mint answers quit=1 and no credential, and exits 1"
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

# --- --dry-run --------------------------------------------------------------
fresh
mint --dry-run github.com acme widgets
check "$RC|$OUT|$ERR|$CALLS" "0|||" "--dry-run with an org entry exits 0, prints nothing and makes no API call"
mint --dry-run github.com acme private
check "$RC|$OUT|$ERR|$CALLS" "3|||" "--dry-run with a user entry exits 3"
mint --dry-run tenant.ghe.com other app
check "$RC|$OUT|$ERR|$CALLS" "3|||" "--dry-run with no entry exits 3"
mint --dry-run github.com alpha app
check "$RC|$OUT|$ERR|$CALLS" "0|||6666666 GET $GH/repos/alpha/app/installation
7777777 GET $GH/repos/alpha/app/installation" "--dry-run checks each enterprise: App's installation and mints nothing"
mint --dry-run github.com gamma app
check "$RC|$OUT|$ERR" "3||" "--dry-run with no enterprise: App installed exits 3"
mint --dry-run github.com delta app
check "$RC|$OUT" "1|" "--dry-run with an API error exits 1"
mint --dry-run github.com acme
check "$RC|$OUT" "2|" "--dry-run with a missing repository exits 2"
mint github.com alpha app
mint --dry-run github.com alpha app
check "$RC|$OUT" "0|" "--dry-run prints no cached token"
config 'schema-version: 1'
mint --dry-run github.com acme widgets
check "$RC|$OUT" "4|" "--dry-run on an invalid config exits 4"
rm -f "$CONFIG"
mint --dry-run github.com acme widgets
check "$RC|$OUT" "4|" "--dry-run on an absent config exits 4"
config "$GOOD_CONFIG"

# --- the owner alone ----------------------------------------------------------
fresh
mint github.com acme ''
check "$RC|$OUT|$CALLS" "0|ghs_1111111_51|1111111 GET $GH/orgs/acme/installation
1111111 POST $GH/app/installations/51/access_tokens" \
  "an empty repository mints for the owner alone, from the org's installation"
check "$(ls "$STATE/cache/org/github.com/acme")" "@contributor" "the owner's token is cached apart from every repository's"
mint github.com acme ''
check "$RC|$OUT|$CALLS" "0|ghs_1111111_51|" "the owner's cached token is reused with no API call"
mint github.com acme widgets
check "$(printf '%s\n' "$CALLS" | grep -c 'repos/acme/widgets/installation')" 1 \
  "the owner's token is not served for one of its repositories"
mint --dry-run tenant.ghe.com mobilize ''
check "$RC|$OUT|$CALLS" "0||" "--dry-run for the owner alone exits 0 with an org: entry"
mint tenant.ghe.com mobilize ''
check "$RC|$OUT" "0|ghs_3333333_53" "the owner alone on a ghe.com host mints from its org: entry"
mint github.com beta ''
check "$RC|$OUT|$(printf '%s\n' "$CALLS" | head -n 1)" "0|ghs_6666666_61|6666666 GET $GH/orgs/beta/installation" \
  "the owner alone is minted from an enterprise: App installed on the org"
mint --dry-run github.com nobody ''
check "$RC|$OUT" "3|" "the owner alone with no entry exits 3"
mint github.com acme '' 7
check "$RC|$OUT|$CALLS" "2||" "a fourth argument after an empty repository is a usage error"
mint github.com -acme ''
check "$RC|$OUT|$ERR" "2||gh-cc-id-app-token-mint: github-ref refuses the owner github.com/-acme" \
  "an owner github-ref refuses exits 2 naming the owner"
# rui and ana are user accounts an org: entry covers; the App is installed
# on rui's.
config "$GOOD_CONFIG
  org:github.com/rui:
    contributor:
      app-id: 1111111
      private-key: acme-contributor.pem
  org:github.com/ana:
    contributor:
      app-id: 1111111
      private-key: acme-contributor.pem"
api 1111111 GET "$GH/users/rui/installation" 200 '{"id":57}'
api 1111111 POST "$GH/app/installations/57/access_tokens" 201 \
  '{"token":"ghs_1111111_57","expires_at":"2099-01-01T00:00:00Z"}'
mint github.com rui ''
check "$RC|$OUT|$CALLS" "0|ghs_1111111_57|1111111 GET $GH/orgs/rui/installation
1111111 GET $GH/users/rui/installation
1111111 POST $GH/app/installations/57/access_tokens" \
  "the owner alone that is a user account mints from the user's installation once the org's answers 404"
mint github.com ana ''
check "$RC|$OUT|$ERR|$CALLS" "1||gh-cc-id-app-token-mint: the App 1111111 is not installed on github.com/ana|1111111 GET $GH/orgs/ana/installation
1111111 GET $GH/users/ana/installation" \
  "the owner alone installed on neither an org nor a user exits 1"
config "$GOOD_CONFIG"

# --- git runs under a config of its own ---------------------------------------
# Every git below reads only $SANDBOX/gitconfig, its repository's config and
# the environment, and every gh and ssh it can reach is a stub. The real gh
# of these cases logs `<GH_TOKEN>|<GH_HOST>|<arguments>` to $STUB_DIR/gh.calls
# and answers `repo view` with the URL it is given, `auth token` with
# GH_TOKEN, a `view` asking for a number with 7, a read of a create's items,
# which a --jq ending in @base64 marks, from $STUB_DIR/gh/items, and `auth
# git-credential get` with a user's login, followed by GH_TOKEN and
# GH_ENTERPRISE_TOKEN. It writes the GH_REPO it was run with to
# $STUB_DIR/gh.repo, in place of the last run's.
# When the first line of $STUB_DIR/gh/fail is `<glob>|<stderr>|<status>` and
# the glob matches its arguments, it takes that line off, prints <stderr> and
# exits <status>. While $STUB_DIR/gh/hold exists, it prints `held stderr` on
# stderr and waits 2 seconds first. The stub sleep logs its argument to
# $STUB_DIR/sleeps and returns at once.
export GIT_CONFIG_GLOBAL="$SANDBOX/gitconfig" GIT_CONFIG_NOSYSTEM=1 GIT_TERMINAL_PROMPT=0
# No git finds a repository above the sandbox, wherever TMPDIR puts it.
export GIT_CEILING_DIRECTORIES="${SANDBOX%/*}"
unset GIT_CONFIG_COUNT GIT_CONFIG_PARAMETERS GIT_CONFIG_SYSTEM GIT_ASKPASS SSH_ASKPASS GH_TOKEN GH_ENTERPRISE_TOKEN GH_HOST GH_REPO GH_CONFIG_DIR
unset GH_CC_ID_REAL_GH GH_CC_ID_SESSION
git config --file "$GIT_CONFIG_GLOBAL" credential.helper "!touch '$SANDBOX/other-helper';:"
mkdir -p "$SANDBOX/real"
cat >"$SANDBOX/real/gh" <<'EOF'
#!/bin/bash
printf '%s|%s|%s\n' "${GH_TOKEN-}" "${GH_HOST-}" "$*" >>"$STUB_DIR/gh.calls"
printf '%s\n' "${GH_REPO-}" >"$STUB_DIR/gh.repo"
if [ -s "$STUB_DIR/gh/fail" ]; then
  IFS= read -r first <"$STUB_DIR/gh/fail"
  pattern=${first%%|*}
  rest=${first#*|}
  case "$*" in
    $pattern)
      tail -n +2 "$STUB_DIR/gh/fail" >"$STUB_DIR/gh/fail.next"
      mv "$STUB_DIR/gh/fail.next" "$STUB_DIR/gh/fail"
      printf '%s\n' "${rest%|*}" >&2
      exit "${rest##*|}"
      ;;
  esac
fi
if [ -e "$STUB_DIR/gh/hold" ]; then
  printf 'held stderr\n' >&2
  /bin/sleep 2
fi
case "$*" in
  "repo view "*)
    [ ! -e "$STUB_DIR/gh/noview" ] || exit 1
    printf '%s\n' "${3%.git}"
    ;;
  "auth token"*) printf '%s\n' "$GH_TOKEN" ;;
  "auth git-credential get") printf 'username=rui\npassword=login%s%s\n' "${GH_TOKEN-}" "${GH_ENTERPRISE_TOKEN-}" ;;
  *"view "*"--json number --jq .number") echo 7 ;;
  *@base64) cat "$STUB_DIR/gh/items" ;;
  *) cat ;;
esac
EOF
# An ssh with no configuration, whose `-G -- <host>` names <host> itself, as
# a real one does; github-ref fails where ssh -G does.
cat >"$SANDBOX/real/ssh" <<'EOF'
#!/bin/sh
printf 'user git\nhostname %s\nport 22\n' "$3"
EOF
cp "$SANDBOX/real/ssh" "$SANDBOX/plain-ssh"
cat >"$SANDBOX/real/sleep" <<'EOF'
#!/bin/sh
printf '%s\n' "$1" >>"$STUB_DIR/sleeps"
EOF
chmod +x "$SANDBOX/real/gh" "$SANDBOX/real/ssh" "$SANDBOX/real/sleep"
: >"$SANDBOX/gh/items"
SHIM="$(cd "$TEST_DIR/../shim" && pwd)"
REAL_PATH="$SANDBOX/real:$STUB_PATH"

# hide_keys and show_keys -- move the protected keys, the approver ones, out of
# the config directory and back. The gh shim refuses every call while it can
# read one, as a session whose settings mask them cannot.
hide_keys() {
  mkdir -p "$SANDBOX/hidden"
  mv "$CONFIG_DIR/acme-approver.pem" "$CONFIG_DIR/ent-approver.pem" "$SANDBOX/hidden/"
}
show_keys() {
  mv "$SANDBOX/hidden/acme-approver.pem" "$SANDBOX/hidden/ent-approver.pem" "$CONFIG_DIR/"
}
hide_keys

# checkout <url> -- make $SANDBOX/repo a repository whose origin is <url>.
checkout() {
  rm -rf "$SANDBOX/repo"
  git init -q "$SANDBOX/repo"
  git config --file "$SANDBOX/repo/.git/config" remote.origin.url "$1"
}

# shim <arg>... -- run the gh shim first on PATH, in $SANDBOX/repo, with `in`
# on stdin; leaves OUT, ERR, RC, CALLS, GHCALLS (the real gh's calls),
# GHREPO (the GH_REPO of its last run) and SLEEPS (the waits, on one line).
GH_CC_ID_REAL_GIT=$(type -P git)
export GH_CC_ID_REAL_GH="$SANDBOX/real/gh" GH_CC_ID_SESSION=s1 GH_CC_ID_REAL_GIT
shim() {
  rm -f "$SANDBOX/curl.calls" "$SANDBOX/gh.calls" "$SANDBOX/gh.repo" "$SANDBOX/sleeps"
  OUT=$(cd "${SHIM_CWD:-$SANDBOX/repo}" && printf in | PATH="$SHIM:$REAL_PATH" /bin/bash "$SHIM/gh" "$@" 2>"$SANDBOX/stderr")
  RC=$?
  ERR=$(cat "$SANDBOX/stderr")
  printf '%s\n' "$ERR" >>"$SANDBOX/all.stderr"
  CALLS=$(cat "$SANDBOX/curl.calls" 2>/dev/null)
  GHCALLS=$(cat "$SANDBOX/gh.calls" 2>/dev/null)
  GHREPO=$(cat "$SANDBOX/gh.repo" 2>/dev/null)
  SLEEPS=$(tr '\n' ' ' 2>/dev/null <"$SANDBOX/sleeps")
}

# --- the shim -----------------------------------------------------------------
checkout https://github.com/acme/widgets.git
fresh
shim issue list
check "$RC|$OUT|$ERR|$GHCALLS" "0|in||||repo view https://github.com/acme/widgets.git --json url --jq .url
ghs_1111111_51|github.com|issue list" "the checkout's repository is looked up and its App's token used, stdin reaching gh"
GH_TOKEN=inherited shim issue list
check "$GHCALLS" "ghs_1111111_51|github.com|issue list" "the lookup is cached for the session"
check "$(find "$STATE/origin/s1" -type f -perm 600 | wc -l | tr -d ' ')|$(ls "$STATE/origin/s1")" \
  "1|$(printf 'https://github.com/acme/widgets.git' | openssl dgst -sha256 -r | cut -d' ' -f1)" \
  "the origin cache is one file of mode 600 named by the URL's SHA-256"
GH_CC_ID_SESSION=s2 shim issue list
check "$(printf '%s\n' "$GHCALLS" | grep -c 'repo view')" 1 "another session looks the origin up again"
# Shims of one session that find the origin uncached at once may each run a
# lookup, each real gh run taking 2 seconds; every call still runs, and the
# session's origin directory is left holding the one whole cache file.
ORIGIN_KEY=$(printf 'https://github.com/acme/widgets.git' | openssl dgst -sha256 -r | cut -d' ' -f1)
touch "$SANDBOX/gh/hold"
rm -f "$SANDBOX/gh.calls"
PIDS=()
for n in 1 2 3 4; do
  (cd "$SANDBOX/repo" && GH_CC_ID_SESSION=c1 PATH="$SHIM:$REAL_PATH" /bin/bash "$SHIM/gh" issue list \
    </dev/null >/dev/null 2>>"$SANDBOX/all.stderr") &
  PIDS+=("$!")
done
wait "${PIDS[@]}"
rm -f "$SANDBOX/gh/hold"
check "$(grep -c '^ghs_1111111_51|github.com|issue list$' "$SANDBOX/gh.calls")|$(ls -A "$STATE/origin/c1")|$(cat "$STATE/origin/c1/$ORIGIN_KEY")" \
  "4|$ORIGIN_KEY|github.com|acme|widgets" \
  "four shims of one session started at once each run, and leave one whole cache file"
GH_CC_ID_SESSION=c1 shim issue list
check "$RC|$(printf '%s\n' "$GHCALLS" | grep -c 'repo view')" "0|0" "a call after them reads the origin from that cache"
mkdir -p "$STATE/origin/d4"
chmod 500 "$STATE/origin/d4"
GH_CC_ID_SESSION=d4 shim issue list
chmod 700 "$STATE/origin/d4"
check "$RC|$ERR|$(printf '%s\n' "$GHCALLS" | grep -c 'issue list')|$(ls -A "$STATE/origin/d4")" \
  "1|gh-cc-id gh shim: could not write the origin cache $STATE/origin/d4/$ORIGIN_KEY; gh was not run|0|" \
  "an origin cache that cannot be written refuses the call, and leaves no file"
# The cache path is a directory the rename cannot write into, so the
# temporary file is made and the rename then fails.
mkdir -p "$STATE/origin/d5/$ORIGIN_KEY"
chmod 500 "$STATE/origin/d5/$ORIGIN_KEY"
GH_CC_ID_SESSION=d5 shim issue list
chmod 700 "$STATE/origin/d5/$ORIGIN_KEY"
check "$RC|$ERR|$(printf '%s\n' "$GHCALLS" | grep -c 'issue list')|$(ls -A "$STATE/origin/d5")|$(ls -A "$STATE/origin/d5/$ORIGIN_KEY")" \
  "1|gh-cc-id gh shim: could not write the origin cache $STATE/origin/d5/$ORIGIN_KEY; gh was not run|0|$ORIGIN_KEY|" \
  "an origin cache whose rename fails refuses the call, and leaves no temporary file"
shim auth token --hostname github.com
check "$RC|$OUT" "0|ghs_1111111_51" "gh auth token prints the App's token for the checkout's org"
GH_REPO=github.com/acme/special shim auth token --hostname github.com
check "$RC|$OUT" "0|ghs_4444444_54" "gh auth token with GH_REPO prints the token for that repository"
for verb in status login logout refresh switch; do
  GH_TOKEN=inherited GH_ENTERPRISE_TOKEN=inherited shim auth "$verb" --hostname github.com
  check "$RC|$GHCALLS" "0|||auth $verb --hostname github.com" \
    "gh auth $verb in a checkout an App covers runs as the user, with no token"
  shim auth "$verb" --hostname GHÉ.com
  check "$RC|$ERR|$GHCALLS" "0||||auth $verb --hostname GHÉ.com" \
    "gh auth $verb --hostname for a host that is not ASCII runs as the user"
  GH_HOST=GHÉ.com shim auth "$verb"
  check "$RC|$ERR|$GHCALLS" "0|||GHÉ.com|auth $verb" \
    "gh auth $verb with a GH_HOST that is not ASCII runs as the user"
done
shim auth token --hostname GHÉ.com
check "$RC|$ERR|$GHCALLS" "1|gh-cc-id gh shim: the target's host ghÉ.com is not ASCII, and the shim cannot put it in lower case as gh does; gh was not run|" \
  "gh auth token for a host that is not ASCII is refused, since it is the App's token"

# github_ref <session> -- run `github-ref origin` with the shim first on
# PATH, in $SANDBOX/repo; leaves OUT and RC, and appends the real gh's calls
# to $SANDBOX/gh.calls.
github_ref() {
  OUT=$(cd "$SANDBOX/repo" && GH_CC_ID_SESSION=$1 PATH="$SHIM:$REAL_PATH" github-ref origin 2>>"$SANDBOX/all.stderr")
  RC=$?
}
n=0
for origin in https://github.com/acme/widgets.git git@github.com:acme/widgets.git ssh://git@github.com/acme/widgets; do
  n=$((n + 1))
  checkout "$origin"
  rm -f "$SANDBOX/gh.calls"
  github_ref "g$n"
  FIRST="$RC|$OUT"
  github_ref "g$n"
  VIEWS=$(grep -c 'repo view' "$SANDBOX/gh.calls")
  GH_CC_ID_SESSION=g$n shim issue list
  check "$FIRST|$RC|$OUT|$VIEWS|$(printf '%s\n' "$GHCALLS" | grep -c 'repo view')" \
    "0|github.com|acme|widgets|0|in|1|0" \
    "github-ref run twice through the shim, then a call needing the origin, run one real gh repo view for $origin"
done
checkout https://github.com/acme/widgets.git
rm -f "$SANDBOX/gh.calls"
github_ref g9
OUT=$(cd "$SANDBOX/repo" && GH_CC_ID_SESSION=g9 PATH="$SHIM:$REAL_PATH" gh repo view https://github.com/acme/special --json url --jq .url)
check "$OUT|$(grep -c 'repo view' "$SANDBOX/gh.calls")|$(grep -c '^ghs_4444444_54|github.com|repo view https://github.com/acme/special ' "$SANDBOX/gh.calls")" \
  "https://github.com/acme/special|2|1" \
  "gh repo view of a URL other than the origin's goes to the real gh, as that repository's App"
checkout https://github.com/acme/widgets.git

# target <token|host> <label> <arg>... -- the shim runs gh with that GH_TOKEN
# and GH_HOST, looking nothing up, and with the arguments given, or with SENT
# when it is set, for a call whose placeholders the shim fills; and with the
# caller's GH_REPO, or SENT_REPO when it is set, for a call whose
# placeholders gh fills from the GH_REPO the shim sets.
target() {
  local want=$1 label=$2
  shift 2
  shim "$@"
  check "$RC|$ERR|$GHCALLS|$GHREPO" "0||$want|${SENT-$*}|${SENT_REPO-${GH_REPO-}}" "$label"
}
target "ghs_4444444_54|github.com" "--repo <host/owner/repo>" pr view 7 --repo github.com/acme/special
target "ghs_4444444_54|github.com" "-R against its value" pr view -Rgithub.com/acme/special 7
target "ghs_4444444_54|github.com" "--repo=<url>" issue view --repo=https://github.com/acme/special.git 7
target "ghs_4444444_54|github.com" "an issue URL names its repository" issue comment https://github.com/acme/special/issues/3 -b x
target "ghs_3333333_53|tenant.ghe.com" "gh api --hostname <host> repos/<owner>/<repo>, with the host in GH_HOST" \
  api --hostname tenant.ghe.com repos/mobilize/app/issues
target "ghs_4444444_54|github.com" "gh api with method and field flags ahead of the endpoint" \
  api -X POST -f "body=--hostname x" --hostname github.com /repos/acme/special/issues?x=1
target "ghs_4444444_54|github.com" "gh api graphql with owner= and repo=" \
  api --hostname github.com graphql -f query=q -F n=1 -f owner=acme -f repo=special
target "ghs_4444444_54|github.com" "gh api graphql with owner= and name=, as sdlc-pr-blockers sends them" \
  api graphql -f owner=acme -f name=special -F pr=7 -f query=q
target "ghs_4444444_54|github.com" "  repo= naming the repository where both are given" \
  api graphql -f owner=acme -f name=label -f repo=special -f query=q
target "ghs_1111111_51|github.com" "gh api graphql with only owner= takes the checkout's repository" api graphql -f owner=ACME
target "ghs_1111111_51|github.com" "gh api orgs/<org> takes the checkout's repository" api orgs/acme/teams
target "ghs_3333333_53|tenant.ghe.com" "gh api graphql with only the owner= of another org mints for that owner alone" \
  api --hostname tenant.ghe.com graphql -f query=q -f owner=mobilize
target "ghs_3333333_53|tenant.ghe.com" "gh api orgs/<org> of another org mints for that owner alone" \
  api --hostname tenant.ghe.com orgs/mobilize/teams
target "|github.com" "gh api orgs/<org> of an org with no entry runs as the user, with the host in GH_HOST" \
  api orgs/nobody/teams
SHIM_CWD=$SANDBOX target "ghs_3333333_53|tenant.ghe.com" "an owner and a host need no checkout" \
  api --hostname tenant.ghe.com orgs/mobilize/teams
SENT_REPO=acme/widgets target "ghs_1111111_51|github.com" "{owner} and {repo} are the checkout's, and gh fills them from GH_REPO" \
  api "repos/{owner}/{repo}/issues"
target "ghs_3333333_53|tenant.ghe.com" "--hostname is read as gh reads a request's host for its token" \
  api --hostname API.Tenant.GHE.com orgs/mobilize/teams
target "ghs_4444444_54|github.com" "a full-URL endpoint names its host, owner and repository" \
  api https://api.github.com/repos/acme/special/issues
target "ghs_3333333_53|tenant.ghe.com" "a full-URL endpoint on a ghe.com tenant names that tenant" \
  api --hostname github.com "https://api.tenant.ghe.com/repos/mobilize/app/issues?x=1"
SENT_REPO=acme/widgets target "ghs_1111111_51|github.com" \
  "a full-URL endpoint's placeholders are filled before it is read" \
  api "https://api.github.com/repos/acme/{repo}/pulls/3" -X PATCH -f title=x
target "ghs_3333333_53|tenant.ghe.com" "a GHES-shaped full-URL endpoint loses its api/v3/" \
  api https://Mobilize.Tenant.ghe.com/api/v3/repos/mobilize/app/issues
shim api 'repos/acme/widgets/contents?ref=https://x'
check "$RC|$ERR|$GHCALLS" "1|gh-cc-id gh shim: the endpoint repos/acme/widgets/contents?ref=https://x is a URL gh sends no request to; gh was not run|" \
  "an endpoint holding :// that is no http or https URL with a host is refused"
shim api https:///repos/acme/widgets
check "$RC|$ERR|$GHCALLS" "1|gh-cc-id gh shim: the endpoint https:///repos/acme/widgets is a URL gh sends no request to; gh was not run|" \
  "a URL endpoint with an empty host part is refused as one gh sends no request to"
for url in https://:8080/repos/acme/widgets https://@:8080/repos/acme/widgets; do
  shim api "$url"
  check "$RC|$ERR|$GHCALLS" "1|gh-cc-id gh shim: the endpoint $url has no hostname, so the shim cannot tell whose token gh takes for it; gh was not run|" \
    "a URL endpoint whose host part is a port alone is refused as one with no hostname: $url"
done
target "ghs_1111111_51|github.com" "a --body holding a flag names no target" pr comment 7 --body --repo=x/y
target "ghs_1111111_51|github.com" "a -b holding a flag names no target" pr comment 7 -b -Rx/y
GH_HOST=tenant.ghe.com target "ghs_3333333_53|tenant.ghe.com" "--repo takes a missing host from GH_HOST" \
  pr view 7 --repo mobilize/app
GH_REPO=github.com/acme/special target "ghs_4444444_54|github.com" "GH_REPO" pr list
GH_REPO=github.com/acme/special target "ghs_1111111_51|github.com" "--repo beats GH_REPO" pr list -R github.com/acme/widgets
GH_HOST=tenant.ghe.com target "ghs_3333333_53|tenant.ghe.com" "GH_HOST gives the host" api repos/mobilize/app
SENT_REPO=acme/widgets target "ghs_1111111_51|github.com" ":owner and :repo are the checkout's" \
  api repos/:owner/:repo/issues
GH_REPO=github.com/nobody/widgets target "ghs_1111111_51|github.com" \
  "an endpoint's owner beats GH_REPO's, and {repo} is GH_REPO's name" api "repos/acme/{repo}/issues"
GH_REPO=github.com/nobody/x target "ghs_1111111_51|github.com" "an endpoint's owner and repository beat GH_REPO's" \
  api repos/acme/widgets/issues
GH_REPO=github.com/nobody/x target "ghs_4444444_54|github.com" "GraphQL's owner= and repo= beat GH_REPO's" \
  api graphql -f owner=acme -f repo=special
GH_REPO=github.com/mobilize/app GH_HOST=tenant.ghe.com \
  target "ghs_3333333_53|tenant.ghe.com" "gh api takes GH_HOST over GH_REPO's host" api "repos/{owner}/{repo}/issues"
SHIM_CWD=$SANDBOX GH_REPO=github.com/acme/special target "ghs_4444444_54|github.com" \
  "gh api fills {owner} and {repo} from GH_REPO with no checkout" api "repos/{owner}/{repo}/issues"
target "ghs_4444444_54|github.com" "a pull-request URL names its repository for a gh issue verb" \
  issue comment https://github.com/acme/special/pull/3 -b x
target "ghs_4444444_54|github.com" "an issue URL with a fragment names its repository" \
  issue view "https://github.com/acme/special/issues/3#issuecomment-5"
target "ghs_4444444_54|github.com" "an upper-case scheme and a www. host are read as gh reads them" \
  pr view HTTPS://www.GitHub.com/acme/special/pull/3
target "|" "gh drops a www. before it lowers the host's case, so a WWW. stays" \
  pr view https://WWW.github.com/acme/special/pull/3
shim pr view https://GHÉ.com/acme/special/pull/3
check "$RC|$ERR|$GHCALLS" "1|gh-cc-id gh shim: the target's host ghÉ.com is not ASCII, and the shim cannot put it in lower case as gh does; gh was not run|" \
  "a URL's host that is not ASCII is refused, since gh lowers it by Unicode's rules"
LC_ALL=en_US.UTF-8 shim pr view 'https://a%ffb.com/acme/special/pull/3'
check "$RC|$ERR|$GHCALLS" "1|gh-cc-id gh shim: the target's host a"$'\377'"b.com is not ASCII, and the shim cannot put it in lower case as gh does; gh was not run|" \
  "a URL's host holding a byte that is not UTF-8 is refused whole under a UTF-8 locale"
target "ghs_1111111_51|github.com" "a URL that is no pull request's is a branch, of the checkout's repository" \
  pr view https://github.com/acme/special/issues/3
GH_TOKEN=inherited shim pr view 7 --repo tenant.ghe.com/other/app
check "$RC|$ERR|$GHCALLS|$CALLS" "0||||pr view 7 --repo tenant.ghe.com/other/app|" "with no entry gh runs with GH_TOKEN cleared"
GH_TOKEN=inherited shim pr view 7 --repo github.com/acme/private
check "$RC|$ERR|$GHCALLS" "0||||pr view 7 --repo github.com/acme/private" "with a user entry gh runs with GH_TOKEN cleared"
SHIM_CWD=$SANDBOX target "ghs_4444444_54|github.com" "gh repo view <host>/<owner>/<repo>, as github-repo-view runs it, needs no checkout" \
  repo view github.com/acme/special --json name --jq .name
target "ghs_4444444_54|github.com" "gh repo view's <owner>/<repo> beats the checkout's" repo view acme/special
target "ghs_3333333_53|tenant.ghe.com" "  and so does its URL" repo view https://tenant.ghe.com/mobilize/app
target "ghs_4444444_54|github.com" "gh repo clone's repository is its target" repo clone acme/special dir -- --depth 1
target "ghs_4444444_54|github.com" "a gh repo edit flag's value is not taken for the repository" \
  repo edit --description a/b acme/special
target "ghs_4444444_54|github.com" "gh repo edit --template takes no value" repo edit --template acme/special
target "ghs_4444444_54|github.com" "gh repo edit --squash-merge-commit-message takes a value" \
  repo edit --squash-merge-commit-message pr-title acme/special
target "ghs_1111111_51|github.com" "gh repo view of a name with no owner falls to the checkout" repo view special
target "ghs_1111111_51|github.com" "gh repo create's argument names no target" repo create acme/special

# gh api, for an endpoint that is no URL, and gh auth take the host
# --hostname names, else gh's default host: GH_HOST, else the one host gh's
# config lists, else github.com.
GH_REPO=tenant.ghe.com/acme/special target "ghs_4444444_54|github.com" \
  "gh api sends to gh's default host, never GH_REPO's" api "repos/{owner}/{repo}/issues"
GH_REPO=tenant.ghe.com/mobilize/app target "|" "gh auth takes gh's default host, never GH_REPO's" auth token
mkdir -p "$XDG_CONFIG_HOME/gh"
printf 'tenant.ghe.com:\n  user: rui\n' >"$XDG_CONFIG_HOME/gh/hosts.yml"
target "ghs_3333333_53|tenant.ghe.com" "the one host gh's config lists is gh api's default host" api orgs/mobilize/teams
target "ghs_3333333_53|tenant.ghe.com" "and --repo's, where it leaves the host out" pr view 7 --repo mobilize/app
target "ghs_1111111_51|github.com" "a checkout on no remote of that host is still the base repository" pr view 7
printf 'git_protocol: https\n' >"$XDG_CONFIG_HOME/gh/config.yml"
target "ghs_3333333_53|tenant.ghe.com" "a config.yml with no hosts key leaves the hosts to hosts.yml" api orgs/mobilize/teams
printf 'hosts:\n' >"$XDG_CONFIG_HOME/gh/config.yml"
target "|github.com" "a config.yml whose hosts is null lists no host, hiding hosts.yml" api orgs/mobilize/teams
rm -f "$XDG_CONFIG_HOME/gh/config.yml"
# gh api fills placeholders from the checkout's repository as gh takes it
# under the caller's GH_HOST, whatever host the request goes to, and the
# real gh, run with GH_HOST set to that host, gets that repository in
# GH_REPO, or, beside a branch placeholder, the placeholders filled.
checkout https://github.com/mobilize/app.git
shim api "repos/{owner}/{repo}/issues"
check "$RC|$ERR|$GHCALLS|$GHREPO" "0||||repo view https://github.com/mobilize/app.git --json url --jq .url
ghs_3333333_53|tenant.ghe.com|api repos/{owner}/{repo}/issues|mobilize/app" \
  "gh api fills {owner} and {repo} from a remote off the host its request goes to"
shim api user
check "$RC|$ERR|$GHCALLS" "0||ghs_3333333_53|tenant.ghe.com|api user" \
  "  while a part neither a placeholder nor the endpoint names is still the checkout's, as gh's config makes it"
rm -f "$XDG_CONFIG_HOME/gh/hosts.yml"
checkout https://tenant.ghe.com/mobilize/app.git
git config --file "$SANDBOX/repo/.git/config" remote.upstream.url https://github.com/acme/special.git
BRANCH=$(git -C "$SANDBOX/repo" symbolic-ref --short HEAD)
shim api --hostname tenant.ghe.com "repos/{owner}/{repo}/issues" -F title=:repo -F 'n={owner}' -f 'raw={repo}' -F 'b={branch}'
check "$RC|$ERR|$GHCALLS|$GHREPO" \
  "0|||tenant.ghe.com|api --hostname tenant.ghe.com repos/acme/special/issues -F title=special -F n=acme -f raw={repo} -F b=$BRANCH|" \
  "gh api --hostname fills {owner} and {repo} from the checkout's repository, not a remote on that host, in the endpoint and each --field"
shim api "https://api.tenant.ghe.com/repos/{owner}/{repo}/issues" '--field=x={repo}'
check "$RC|$ERR|$GHCALLS|$GHREPO" "0|||tenant.ghe.com|api https://api.tenant.ghe.com/repos/{owner}/{repo}/issues --field=x={repo}|acme/special" \
  "  and so does a URL endpoint on that host"
checkout https://github.com/acme/widgets.git

# The checkout's repository is the remote gh takes as its base: the first
# gh-resolved one, else the first of upstream, github and origin, on a host
# gh knows.

# remote <git config argument>... -- run git config on $SANDBOX/repo's own
# config file.
remote() {
  git config --file "$SANDBOX/repo/.git/config" "$@"
}
remote remote.upstream.url https://github.com/acme/special.git
SENT_REPO=acme/special target "ghs_4444444_54|github.com" \
  "{repo} is the upstream remote's, the first in gh's order" api "repos/acme/{repo}/issues"
target "ghs_4444444_54|github.com" "a gh pr verb with no --repo acts on the upstream remote's repository" pr view 7
check "$(printf '%s\n' "$GHCALLS" | grep -c 'repo view')" 0 "  and looks no repository up through gh"
remote remote.origin.gh-resolved base
SENT_REPO=acme/widgets target "ghs_1111111_51|github.com" \
  "a remote whose gh-resolved is base comes before the order" api "repos/{owner}/{repo}/issues"
remote remote.origin.gh-resolved acme/special
target "ghs_4444444_54|github.com" "a gh-resolved <owner>/<repo> names the repository" pr view 7
remote --unset remote.origin.gh-resolved
remote remote.upstream.url https://tenant.ghe.com/acme/special.git
SENT_REPO=acme/widgets target "ghs_1111111_51|github.com" \
  "a remote on a host gh does not know is passed over" api "repos/{owner}/{repo}/issues"
GH_HOST=github.com target "ghs_1111111_51|github.com" "with GH_HOST set, only a remote on that host counts" pr view 7
remote remote.upstream.url https://tenant.ghé.com/acme/special.git
target "ghs_1111111_51|github.com" "a remote on a host that is not ASCII and no host gh knows is passed over" pr view 7
remote remote.upstream.url https://gİthub.com/acme/special.git
shim pr view 7
check "$RC|$ERR|$GHCALLS" "1|gh-cc-id gh shim: the remote upstream's host gİthub.com is not ASCII, so the shim cannot match it to the hosts gh knows as gh does; gh was not run|" \
  "a remote whose host gh lowers to a host it knows is refused"
remote remote.upstream.url git@ssh.github.com:acme/special.git
target "ghs_4444444_54|github.com" "an ssh remote on ssh.github.com is github.com's" pr view 7
remote --remove-section remote.upstream
remote remote.github.url https://github.com/acme/gadgets.git
remote remote.Upstream.url https://github.com/acme/special.git
target "ghs_4444444_54|github.com" "gh orders remote names ignoring case" pr view 7
checkout https://github.com/acme/widgets.git
remote remote.gİthub.url https://github.com/acme/special.git
target "ghs_4444444_54|github.com" "gh lowers a dotted capital I in a remote's name to i, so gİthub ranks as github" pr view 7
remote --remove-section remote.gİthub
remote remote.Orİgin.url https://github.com/acme/special.git
target "ghs_4444444_54|github.com" "  and Orİgin, listed before origin, ties with it and is taken" pr view 7
checkout https://github.com/acme/widgets.git
remote remote.r1.url "$(printf 'https://github.com/acme/special.git\f')"
remote remote.r1.gh-resolved base
target "ghs_4444444_54|github.com" "a remote URL loses a form feed at its end, as gh trims it" pr view 7
# Past 12 remotes gh's sort can put either of two equal scores first.
checkout https://github.com/acme/widgets.git
remote remote.Origin.url https://github.com/acme/special.git
for n in 1 2 3 4 5 6 7 8 9 10; do
  remote "remote.r$n.url" "https://github.com/acme/r$n.git"
done
target "ghs_4444444_54|github.com" "with 12 remotes, Origin, which git remote -v lists before origin, is taken" pr view 7
for url in "$(printf 'a\fb')" "$(printf 'x\rhttps://github.com/acme/r11.git')"; do
  remote remote.r11.url "$url"
  shim pr view 7
  check "$RC|$GHCALLS|$(printf '%s\n' "$ERR" | grep -c 'name different repositories, and gh, with more than 12 remotes, may take either; gh was not run$')" \
    "1||1" "a 13th remote whose URL gh splits at white space counts toward the 12: $(printf '%q' "$url")"
done
remote remote.r11.url https://github.com/acme/r11.git
shim pr view 7
check "$RC|$GHCALLS|$(printf '%s\n' "$ERR" | grep -c 'name different repositories, and gh, with more than 12 remotes, may take either; gh was not run$')" \
  "1||1" "with 13 remotes, origin and Origin naming different repositories are refused"
remote remote.Origin.url https://github.com/acme/widgets.git
target "ghs_1111111_51|github.com" "with 13 remotes, origin and Origin naming one repository are not" pr view 7
checkout /srv/mirror/widgets.git
remote remote.origin.pushurl https://github.com/acme/special.git
target "ghs_4444444_54|github.com" "an origin only its push URL names is that URL's repository" pr view 7
check "$(printf '%s\n' "$GHCALLS" | grep -c 'repo view')" 0 "  and looks no repository up through gh"
checkout https://github.com/acme/widgets.git

# What gh reads as no pull-request URL is a branch of the checkout's
# repository, and what it reads as one names its repository.
for url in 'http://github.com:abc/acme/special/pull/1' 'http://exa mple/acme/special/pull/1' \
  'http://[1.2.3.4]/acme/special/pull/1' 'http://[::1/acme/special/pull/1' 'http://x[::1]/acme/special/pull/1' \
  'https://github.com/acme/special/pull/1#%zz' 'https://github.com/acme/special/pull/1%0Afiles' \
  'https://git{hub.com/acme/special/pull/1' 'https://github.com:1:2/acme/special/pull/1' \
  'https://u%zz@github.com/acme/special/pull/1' 'https://u^@github.com/acme/special/pull/1' \
  'https://gith%41ub.com/acme/special/pull/1' 'https:/acme/special/pull/1'; do
  target "ghs_1111111_51|github.com" "'$url' is no URL to gh" pr view "$url"
done
for url in 'https://u:p@github.com/acme/special/pull/1' 'https://github.com:/acme/special/pull/1' \
  'https://github.com/acme/special/pull/1?a=b#c' 'https://github.com/acme/special/issues/1%0Afiles'; do
  target "ghs_4444444_54|github.com" "'$url' names its repository" issue view "$url"
done
shim pr view 'http://[::1]:8080/acme/special/pull/1'
check "$RC|$ERR|$GHCALLS" "2|gh-cc-id-app-token-mint: github-ref refuses the repository ::1/acme/special|" \
  "an IPv6 host is read without its brackets and port, and handed to the mint command"

# gh fills placeholders in a --field, never in a --raw-field.
GH_REPO=github.com/acme/special \
  target "ghs_4444444_54|github.com" "a --field's :owner and {repo} are GH_REPO's" \
  api graphql -f query=q -F owner=:owner -F 'repo={repo}'
printf 'acme' >"$SANDBOX/owner"
target "ghs_4444444_54|github.com" "a --field's @<file> owner is the file's content" \
  api graphql -f query=q -F "owner=@$SANDBOX/owner" -f repo=special
target "ghs_1111111_51|github.com" "a --field gh sends as a number names no owner" api graphql -f query=q -F owner=12
# gh decides a --field's type before it fills it, so a value filled to a
# number or a literal is a string, and reads every --raw-field before any
# --field, so the real gh fills them itself, with the fields as given.
GH_REPO=github.com/nobody/2048 \
  target "|github.com" "a --field filled to a number is left for gh, under the caller's GH_REPO" \
  api "repos/{owner}/{repo}/issues" -F 'n={repo}' -iFm=:repo --field 'o={owner}' --field='t={repo}' -F k=7
# looked_up <url> -- make $SANDBOX/repo a checkout whose origin is <url>,
# and look its repository up, so that no call below makes the lookup.
looked_up() {
  checkout "$1"
  shim api user
}
looked_up https://github.com/nobody/2048.git
SENT_REPO=nobody/2048 target "|github.com" \
  "an array --field filled to a number is left for gh, in its place among the others of its key, with GH_REPO the checkout's" \
  api repos/nobody/2048/issues -F 'k[]=a' -F 'k[]={repo}' -F 'k[]=:repo' -f 'k[]=b'
looked_up https://github.com/null/true.git
SENT_REPO=null/true target "|github.com" "a --field filled to null or true is left for gh" \
  api "repos/{owner}/{repo}/issues" -F 'o={owner}' -F=r=:repo
# A call holding a branch placeholder, which gh fails under GH_REPO, has
# every placeholder filled in one pass, and is refused where gh would send
# something else.
looked_up https://github.com/nobody/2048.git
BRANCH=$(git -C "$SANDBOX/repo" symbolic-ref --short HEAD)
SENT="api repos/nobody/2048/issues -F b=${BRANCH}nobody -F c=$BRANCH" target "|github.com" \
  "a branch placeholder is filled by the shim, and :branch followed by a placeholder as gh fills it in one pass" \
  api repos/nobody/2048/issues -F 'b=:branch{owner}' -F 'c={branch}'
shim api repos/nobody/2048/issues -F 'k[]=a' -F 'k[]={repo}' -F 'b={branch}'
check "$RC|$ERR|$GHCALLS" "1|gh-cc-id gh shim: the --field value {repo} fills to 2048, which gh sends as a string only when it fills the value itself, and it cannot while the call holds a branch placeholder; gh was not run|" \
  "a --field filled to a number beside a branch placeholder is refused"
looked_up https://github.com/nobody/owner.git
shim api repos/nobody/owner/issues -F 'x=:{repo}' -F 'b={branch}'
check "$RC|$ERR|$GHCALLS" "1|gh-cc-id gh shim: :{repo} fills to :owner, whose placeholders gh would fill a second time; gh was not run|" \
  "a --field whose filled text holds a placeholder, beside a branch placeholder, is refused"
SENT_REPO=nobody/owner target "|github.com" "  while without a branch placeholder gh fills it once, from GH_REPO" \
  api repos/nobody/owner/issues -F 'x=:{repo}'
# Each kind of value gh reads as other than text before it fills one: a
# branch filled into a --field as @<file>, a number, true, false or null.
looked_up https://github.com/nobody/x.git
for b in @x 12 true false null; do
  git -C "$SANDBOX/repo" symbolic-ref HEAD "refs/heads/$b"
  shim api repos/nobody/x/issues -F 'b={branch}'
  check "$RC|$ERR|$GHCALLS" "1|gh-cc-id gh shim: the --field value {branch} fills to $b, which gh sends as a string only when it fills the value itself, and it cannot while the call holds a branch placeholder; gh was not run|" \
    "a --field whose branch placeholder fills to $b is refused"
done
git -C "$SANDBOX/repo" symbolic-ref HEAD refs/heads/x@
SENT="api repos/nobody/x/issues -F b=x@" target "|github.com" "  while one that fills to x@ is filled" \
  api repos/nobody/x/issues -F 'b={branch}'
checkout https://github.com/acme/widgets.git
# A 64 KiB --field value holding a : every other character is filled in
# time linear in its length.
BIG=:o
while [ "${#BIG}" -lt 65536 ]; do BIG=$BIG$BIG; done
START=$SECONDS
shim api repos/nobody/x/issues -F "body=$BIG:repo" -F 'b={branch}'
WANT="|github.com|api repos/nobody/x/issues -F body=${BIG}widgets -F b=$BRANCH"
check "$RC|$((SECONDS - START < 10))|$([ "$GHCALLS" = "$WANT" ] && echo filled)" "0|1|filled" \
  "a 64 KiB --field value full of : has its placeholder filled within 10 seconds"

# --- the protected-key check ----------------------------------------------------
show_keys
shim pr view 7
check "$RC|$GHCALLS|$CALLS" "1||" "while the shim can read a protected key it runs no gh and mints nothing"
check "$ERR" "gh-cc-id gh shim: this session can read the protected key $CONFIG_DIR/acme-approver.pem: add {\"path\": \"$CONFIG_DIR/acme-approver.pem\", \"mode\": \"mask\"} to sandbox.credentials.files in your Claude Code settings; gh was not run" \
  "  and its stderr names the key and the mask entry it needs"
hide_keys
target "ghs_1111111_51|github.com" "the default role's keys, readable, are no protected keys" pr view 7

# --- grants -----------------------------------------------------------------------
# grant <name> <host> <owner> <repo> <n> <token> -- write a grant as
# grant-write.sh writes one.
grant() {
  mkdir -p "$STATE/grants"
  printf 'host: %s\nowner: %s\nrepo: %s\nnumber: %s\nrole: approver\nclaude-pid: %s\nagent-id: a1\ntool-use-id: t1\nended: false\ntoken: %s\n' \
    "$2" "$3" "$4" "$5" "$$" "$6" >"$STATE/grants/$1"
  chmod 600 "$STATE/grants/$1"
}
grant g1 github.com acme widgets 7 ghs_granted
# With the config absent, a mint command run would exit 4, so a call that
# succeeds ran none.
mv "$CONFIG" "$SANDBOX/config.aside"
for args in "pr review 7 --approve" "pr review --approve #7" "pr review -ab 9 7" "pr review --body 9 --approve 7" \
  "pr view https://github.com/acme/widgets/pull/7" "pr merge -d -m 7" "pr close -c 9 7" \
  "api repos/acme/widgets/pulls/7/reviews" "pr comment --attach ./x.png 7" \
  "pr view https://github.com/acme/widgets/pull/7/files" "pr view https://github.com/acme/widgets/pull/7?w=1" \
  "pr view https://github.com/acme/widgets/pull/7#issuecomment-1" "pr view https://github.com:443/acme/widgets/pull/007" \
  "pr view 007" "pr review +7 --approve" "pr view #07" "api https://api.github.com/repos/acme/widgets/pulls/7" \
  "pr view 7 --repo GitHub.com/ACME/Widgets" "pr view https://www.github.com/acme/widgets/pull/7" \
  "api graphql -f owner=acme -f repo=widgets -F pr=7 -f query=q" "api graphql -f owner=acme -f name=widgets -F pr=07 -f query=q" \
  "api graphql -f owner=acme -f repo=widgets -f number=7 -f query=q"; do
  read -ra argv <<<"$args"
  GH_CC_ID_GRANT=g1 target "ghs_granted|github.com" "'$args' under its pull request's grant runs with the grant's token and no mint" "${argv[@]}"
done
GH_CC_ID_GRANT=g1 SENT_REPO=acme/widgets target "ghs_granted|github.com" \
  "'api repos/{owner}/{repo}/pulls/7' under its pull request's grant runs with the grant's token and no mint" \
  api "repos/{owner}/{repo}/pulls/7"
mv "$SANDBOX/config.aside" "$CONFIG"
for args in "pr review 8 --approve" "pr list --limit 7" "issue view 7" "api repos/acme/widgets/issues/7" "pr create --title 7" \
  "pr view --json 7" "api repos/acme/widgets/contents/pulls/7" "pr view 7 --repo github.com/acme/gadgets" \
  "api graphql -f owner=acme -f repo=widgets -F pr=8 -f query=q" "api graphql -f owner=acme -f repo=widgets -f pr=07 -f query=q" \
  "api graphql -f owner=acme -f repo=widgets -F pr=-7 -f query=q" "api graphql -f owner=acme -f repo=widgets -f query=q" \
  "api graphql -f owner=acme -F number=7 -f query=q" "api graphql -F pr=7 -f query=q"; do
  read -ra argv <<<"$args"
  GH_CC_ID_GRANT=g1 target "ghs_1111111_51|github.com" "'$args' under a grant for another pull request is made in the default role" "${argv[@]}"
done
GH_CC_ID_GRANT=g1 GH_REPO=github.com/acme/widgets target "ghs_1111111_51|github.com" \
  "a pull request of another repository than GH_REPO's is not GH_REPO's" api repos/acme/gadgets/pulls/7
GH_CC_ID_GRANT=absent shim pr view 7
check "$RC|$GHCALLS" "1|" "a grant name that names no file runs no gh"
check "$ERR" "gh-cc-id gh shim: GH_CC_ID_GRANT names no grant in $STATE/grants: absent; gh was not run" "  and says so"
printf 'just words\n' >"$STATE/grants/bad"
GH_CC_ID_GRANT=bad shim pr view 7
check "$RC|$GHCALLS" "1|" "a file that is no grant runs no gh"
for name in absent bad; do
  GH_CC_ID_GRANT=$name shim repo view https://github.com/acme/widgets --json url --jq .url
  check "$RC|$OUT|$GHCALLS" "1||" "the gh repo view github-ref origin makes, with GH_CC_ID_GRANT=$name, is refused too"
done
grant g2 github.com acme widgets 7 'ghs_x y'
GH_CC_ID_GRANT=g2 shim pr view 7
check "$RC|$GHCALLS" "1|" "a grant whose token holds a space is no grant, and runs no gh"
GH_CC_ID_GRANT=../grants/g1 shim pr view 7
check "$RC|$GHCALLS" "1|" "a grant name that is no plain name runs no gh"
rm -rf "$STATE/grants"
fresh

# --- the gh shim's retries ----------------------------------------------------
# fails <line>... -- the real gh's failures to come, in order.
fails() {
  printf '%s\n' "$@" >"$SANDBOX/gh/fail"
}
# runs <glob> -- how many of the real gh's calls match <glob>.
runs() {
  printf '%s\n' "$GHCALLS" | cut -d'|' -f3- | grep -c -- "$1"
}
PROBE='api --hostname github.com repos/acme/widgets$'

fails '*issue list*|HTTP 502: Bad Gateway (https://api.github.com/graphql)|1' \
  '*issue list*|error connecting to api.github.com|1'
shim issue list
check "$RC|$OUT|$SLEEPS|$(runs '^issue list')|$(runs "$PROBE")" "0|in|2 4 |3|2" \
  "a read that fails transiently twice is retried after 2 and 4 seconds, each after a read of the repository"
check "$(printf '%s\n' "$ERR" | grep -c .)" 2 "the stderr of each failed run reaches the caller"
fails '*issue list*|HTTP 503|1' '*issue list*|HTTP 503|1' '*issue list*|HTTP 503|1' '*issue list*|HTTP 503|4'
shim issue list
check "$RC|$SLEEPS|$(runs '^issue list')" "4|2 4 8 |4" "a read is retried at most 3 times, and the last run's status is the shim's"
fails '*issue list*|HTTP 404: Not Found|1'
shim issue list
check "$RC|$SLEEPS|$(runs '^issue list')" "1||1" "a call that fails otherwise is not retried"
for stderr in "error: 500 files changed" "error: pathspec 'timeout.c' did not match any file(s) known to git" \
  "could not resolve 'HEAD~9'" "rate limited.md: no such file"; do
  fails "*issue list*|$stderr|1"
  shim issue list
  check "$RC|$SLEEPS|$(runs '^issue list')" "1||1" "a failure whose stderr reads '$stderr' is not retried"
done
fails '*orgs/mobilize*|HTTP 502: Bad Gateway|1'
shim api --hostname tenant.ghe.com orgs/mobilize/teams
check "$RC|$SLEEPS|$(runs 'orgs/mobilize')|$(runs 'api --hostname tenant.ghe.com users/mobilize$')" "0|2 |2|1" \
  "a call about the owner alone is retried after a read of the owner"
fails '*auth status*|HTTP 502|1'
shim auth status
check "$RC|$SLEEPS|$(runs '^auth status')|$ERR" "1||1|HTTP 502" \
  "a gh auth verb is not retried, its stderr reaching the caller"
fails '*issue list*|API rate limit exceeded|1' 'api --hostname github.com repos/acme/widgets|HTTP 500|1' \
  'api --hostname github.com repos/acme/widgets|HTTP 500|1'
shim issue list
check "$RC|$SLEEPS|$(runs '^issue list')|$(runs "$PROBE")" "0|2 4 8 |2|3" \
  "the call runs again only after a read of the repository succeeds"
fails '*pr comment*|HTTP 502|1'
printf '%s\n' "$(printf 'other' | openssl base64 -A)" "$(printf 'stored' | openssl base64 -A)" >"$SANDBOX/gh/items"
shim pr comment 7 --body stored
check "$RC|$SLEEPS|$(runs '^pr comment')|$(runs 'api --hostname github.com --paginate repos/acme/widgets/issues/7/comments')" \
  "1|2 |1|1" "a comment GitHub stored before the call failed is not sent again"
check "$(runs 'issues/7/comments --jq .\[\] | select(((.created_at // "") != "") and ((.created_at | fromdateiso8601) >= ')" 1 \
  "  and only a comment created since a minute before the call is read back"
fails '*pr review*|HTTP 502|1'
shim pr review 7 --approve --body-file -
check "$RC|$OUT|$(runs '^pr review')|$(runs 'repos/acme/widgets/pulls/7/reviews')" "0|in|2|1" \
  "a review GitHub did not store is sent again, with the same stdin"
check "$(runs 'pulls/7/reviews --jq .\[\] | select(((.submitted_at // "") != "") and ((.submitted_at | fromdateiso8601) >= ')" 1 \
  "  and only a review submitted since a minute before the call is read back"
fails '*pr comment*|HTTP 502|1'
shim pr comment --body fresh
check "$RC|$(runs '^pr comment')|$(runs '^pr view --json number --jq .number$')|$(runs 'repos/acme/widgets/issues/7/comments')" \
  "0|2|1|1" "a comment on the current branch's pull request GitHub did not store is sent again"
fails '*pr comment*|HTTP 502|1'
shim pr comment feature -R github.com/acme/widgets --body stored
check "$RC|$(runs '^pr comment')|$(runs '^pr view feature --repo github.com/acme/widgets --json number')" \
  "1|1|1" "a comment on a branch's pull request GitHub stored is not sent again"
fails '*pr comment*|HTTP 502|1'
shim pr comment https://github.com/acme/widgets/pull/7 --body fresh
check "$RC|$(runs '^pr comment')|$(runs 'pr view')|$(runs 'repos/acme/widgets/issues/7/comments')" "0|2|0|1" \
  "a comment on a pull request named by URL GitHub did not store is sent again"
fails '*pr review*|HTTP 502|1'
shim pr review 7 --approve
check "$RC|$(runs '^pr review')|$(runs 'repos/acme/widgets/pulls/7/reviews')|$(runs 'select((.state == "APPROVED")')" "0|2|1|1" \
  "an approval given no body GitHub did not store is sent again, read back by its state"
printf '\n' >"$SANDBOX/gh/items"
fails '*pr review*|HTTP 502|1'
shim pr review -a
check "$RC|$(runs '^pr review')|$(runs '^pr view --json number')" "1|1|1" \
  "an approval given no body GitHub stored is not sent again"
: >"$SANDBOX/gh/items"
fails '*/reviews*|HTTP 502|1'
shim api repos/acme/widgets/pulls/7/reviews -f event=REQUEST_CHANGES
check "$RC|$(runs '/reviews -f')|$(runs 'select((.state == "CHANGES_REQUESTED")')" "0|2|1" \
  "a gh api review given no body GitHub did not store is sent again, read back by its state"
# A --field body is read back as gh sends it, placeholders filled; a
# --raw-field body as written.
git -C "$SANDBOX/repo" symbolic-ref HEAD refs/heads/feature
printf '%s\n' "$(printf 'acme/widgets on feature' | openssl base64 -A)" >"$SANDBOX/gh/items"
fails '*/comments -F*|HTTP 502|1'
shim api repos/acme/widgets/issues/7/comments -F 'body={owner}/:repo on {branch}'
check "$RC|$(runs '/comments -F')" "1|1" "a gh api comment GitHub stored with its --field body's placeholders filled is not sent again"
printf '%s\n' "$(printf '{owner}/:repo on {branch}' | openssl base64 -A)" >"$SANDBOX/gh/items"
fails '*/comments -F*|HTTP 502|1'
shim api repos/acme/widgets/issues/7/comments -F 'body={owner}/:repo on {branch}'
check "$RC|$(runs '/comments -F')" "0|2" "  and one GitHub did not store is sent again"
fails '*/comments -f*|HTTP 502|1'
shim api repos/acme/widgets/issues/7/comments -f 'body={owner}/:repo on {branch}'
check "$RC|$(runs '/comments -f')" "1|1" "a gh api comment GitHub stored with its --raw-field body as written is not sent again"
checkout https://github.com/acme/widgets.git
: >"$SANDBOX/gh/items"
printf '%s\n' "$(printf 'stored' | openssl base64 -A)" >"$SANDBOX/gh/items"
fails '*issue create*|HTTP 502|1'
shim issue create --title t -b fresh
check "$RC|$(runs '^issue create')|$(runs 'repos/acme/widgets/issues?state=all')" "0|2|1" \
  "an issue GitHub did not store is created again"
check "$(runs 'per_page=30 --jq .\[\] | select(((.created_at // "") != "") and ((.created_at | fromdateiso8601) >= ')" 1 \
  "  and only an issue created since a minute before the call is read back"
: >"$SANDBOX/gh/items"
fails '*PATCH*|HTTP 502|1'
shim api -X PATCH repos/acme/widgets/issues/1 -f title=x
check "$RC|$SLEEPS|$(runs 'PATCH')|$(runs "$PROBE")" "0|2 |2|1" "a gh api PATCH is sent again after a read of the repository"
fails '*graphql*|HTTP 502|1'
shim api graphql -f 'query=mutation { addComment }' -f owner=acme -f repo=widgets
check "$RC|$SLEEPS|$(runs 'graphql')" "1||1" "a GraphQL mutation is not sent again"
fails '*graphql*|HTTP 502|1'
shim api graphql -f 'query=query { viewer { login } }' -f owner=acme -f repo=widgets
check "$RC|$(runs 'graphql')" "0|2" "a GraphQL query is sent again"
fails '*api*repos/acme/widgets/issues*|HTTP 502|1'
shim api repos/acme/widgets/issues -f title=x
check "$RC|$SLEEPS|$(runs 'issues -f')" "1||1" "a create given no body is not sent again"
fails '*pr merge*|HTTP 502|1'
shim pr merge 7 --squash
check "$RC|$SLEEPS|$(runs '^pr merge')" "1||1" "a call that neither reads nor creates is not sent again"
fails '*issue list*|HTTP 502|1'
GH_TOKEN=inherited shim issue list --repo tenant.ghe.com/other/app
check "$RC|$(runs '^issue list')|$(printf '%s\n' "$GHCALLS" | grep -c '^|')" "0|2|3" \
  "a call no App covers is retried as the user, the read of the repository too"
rm -f "$SANDBOX/gh/fail"

# terminate <pid> <calls> -- send SIGTERM to the background job <pid> alone
# once $SANDBOX/<calls> names a call, and leave its status in RC. The caller
# removes <calls> before it starts the job.
terminate() {
  local pid=$1 n=0
  until [ -s "$SANDBOX/$2" ] || [ "$n" -ge 50 ]; do
    /bin/sleep 0.1
    n=$((n + 1))
  done
  /bin/sleep 0.2
  kill -TERM "$pid"
  # The redirection keeps bash's report of the ended job out of the output.
  { wait "$pid"; } 2>/dev/null
  RC=$?
}
# shim_alone <arg>... -- the gh shim as the process itself, in $SANDBOX/repo.
shim_alone() {
  cd "$SANDBOX/repo" && exec env PATH="$SHIM:$REAL_PATH" /bin/bash "$SHIM/gh" "$@" </dev/null >/dev/null
}
touch "$SANDBOX/gh/hold"
rm -f "$SANDBOX/gh.calls"
shim_alone issue list 2>"$SANDBOX/signal.err" &
terminate "$!" gh.calls
rm -f "$SANDBOX/gh/hold"
check "$RC|$(cat "$SANDBOX/signal.err")" "143|held stderr" \
  "a gh shim ended by SIGTERM while gh runs relays gh's stderr and exits 143"

# refused <status> <stderr> <label> <arg>... -- the shim runs no gh, and
# exits with that status and that on stderr.
refused() {
  local rc=$1 err=$2 label=$3
  shift 3
  shim "$@"
  check "$RC|$OUT|$ERR|$(printf '%s' "$GHCALLS" | grep -vc 'repo view')" "$rc||$err|0" "$label"
}
refused 1 "gh-cc-id-app-token-mint: the App 1111111 is not installed on github.com/acme/notinstalled" \
  "a mint that fails after --dry-run stops the call" pr list -R github.com/acme/notinstalled
refused 1 "gh-cc-id-app-token-mint: GET /repos/delta/app/installation as identities.enterprise:github.com/bigcorp.contributor answered 500: Server Error" \
  "a --dry-run that exits 1 stops the call" pr list -R github.com/delta/app
refused 2 "gh-cc-id-app-token-mint: github-ref refuses the repository github.com/-acme/x" \
  "a --dry-run that exits 2 stops the call" pr list -R github.com/-acme/x
rm -f "$CONFIG"
refused 4 "gh-cc-id-app-token-mint: $CONFIG: no config file" "a --dry-run that exits 4 stops the call" pr list
config "$GOOD_CONFIG"
GH_CC_ID_REAL_GH='' refused 1 "gh-cc-id gh shim: GH_CC_ID_REAL_GH is unset; gh was not run" "no GH_CC_ID_REAL_GH" pr list
GH_CC_ID_SESSION='' refused 1 "gh-cc-id gh shim: GH_CC_ID_SESSION is unset; gh was not run" "no GH_CC_ID_SESSION" pr list
GH_CC_ID_SESSION=../x refused 1 "gh-cc-id gh shim: GH_CC_ID_SESSION is not letters, digits and hyphens; gh was not run" \
  "a GH_CC_ID_SESSION that is a path" pr list
GH_CC_ID_REAL_GH="$SHIM/gh" refused 1 "gh-cc-id gh shim: GH_CC_ID_REAL_GH names this shim; gh was not run" \
  "a GH_CC_ID_REAL_GH that is the shim" pr list
refused 1 "gh-cc-id gh shim: --repo names no repository: widgets; gh was not run" "a --repo with no owner" pr list -R widgets
GH_REPO=github.com/acme/special refused 2 "gh-cc-id-app-token-mint: github-ref refuses the repository github.com/:owner/:repo" \
  "a --raw-field's :owner and :repo are sent as they stand, which names no repository" \
  api graphql -f query=q -f owner=:owner -f repo=:repo
SHIM_CWD=$SANDBOX refused 1 \
  "gh-cc-id gh shim: the call leaves out part of its target, and there is no checkout here with a remote gh can take it from; gh was not run" \
  "a placeholder with no checkout to fill it" api "repos/{owner}/{repo}/issues"
# A call that names no owner, run where no checkout gives one, runs as the
# user, as gh runs it there.
for call in "|github.com|api user" "|github.com|api graphql -f query=q" "||auth token --hostname github.com" \
  "||repo view special" "||repo list acme" "||search repos x"; do
  read -ra argv <<<"${call##*|}"
  SHIM_CWD=$SANDBOX GH_TOKEN=inherited GH_ENTERPRISE_TOKEN=inherited shim "${argv[@]}"
  check "$RC|$ERR|$GHCALLS|$CALLS" "0||$call|" "'gh ${call##*|}' with no checkout runs as the user, minting nothing"
done
for call in "|ghé.com|api --hostname ghé.com user" "||auth token --hostname ghé.com"; do
  read -ra argv <<<"${call##*|}"
  SHIM_CWD=$SANDBOX shim "${argv[@]}"
  check "$RC|$ERR|$GHCALLS|$CALLS" "0||$call|" \
    "'gh ${call##*|}' with no checkout runs as the user, its host not ASCII"
done
touch "$SANDBOX/gh/noview"
GH_CC_ID_SESSION=s3 refused 1 \
  "gh-cc-id gh shim: github-ref could not resolve the checkout's origin https://github.com/acme/widgets.git; gh was not run" \
  "an origin gh cannot resolve" pr list
rm -f "$SANDBOX/gh/noview"
# A mint command that finds an App under --dry-run and none at the mint.
mkdir -p "$SANDBOX/turn/shim" "$SANDBOX/turn/bin"
cp "$SHIM/gh" "$SANDBOX/turn/shim/gh"
cp -R "$BIN/../lib" "$SANDBOX/turn/lib"
cat >"$SANDBOX/turn/bin/gh-cc-id-app-token-mint" <<'EOF'
#!/bin/sh
[ "$1" = --dry-run ] || exit 3
EOF
cp "$BIN/gh-cc-id-session-env" "$SANDBOX/turn/bin/gh-cc-id-session-env"
chmod +x "$SANDBOX/turn/bin/gh-cc-id-app-token-mint"
SHIM="$SANDBOX/turn/shim" refused 3 \
  "gh-cc-id gh shim: an App applied to github.com/acme/widgets, and none did at the mint; gh was not run" \
  "a mint that exits 3 after --dry-run exited 0" pr list
# A mint command that mints for any host, and finds no App while
# $STUB_DIR/ent-none exists, and a real gh that logs
# `<GH_ENTERPRISE_TOKEN>|<GH_TOKEN>|<GH_HOST>|<arguments>`.
mkdir -p "$SANDBOX/ent/shim" "$SANDBOX/ent/bin" "$SANDBOX/ent/real"
cp "$SHIM/gh" "$SANDBOX/ent/shim/gh"
cp -R "$BIN/../lib" "$SANDBOX/ent/lib"
cat >"$SANDBOX/ent/bin/gh-cc-id-app-token-mint" <<'EOF'
#!/bin/sh
[ ! -e "$STUB_DIR/ent-none" ] || exit 3
[ "$1" = --dry-run ] || echo ghs_ent
EOF
cat >"$SANDBOX/ent/real/gh" <<'EOF'
#!/bin/sh
printf '%s|%s|%s|%s\n' "${GH_ENTERPRISE_TOKEN-}" "${GH_TOKEN-}" "${GH_HOST-}" "$*" >>"$STUB_DIR/gh.calls"
EOF
chmod +x "$SANDBOX/ent/bin/gh-cc-id-app-token-mint" "$SANDBOX/ent/real/gh"
# ent <enterprise|token|host> <label> <arg>... -- the shim runs gh with those
# GH_ENTERPRISE_TOKEN, GH_TOKEN and GH_HOST.
ent() {
  local want=$1 label=$2
  shift 2
  SHIM="$SANDBOX/ent/shim" GH_CC_ID_REAL_GH="$SANDBOX/ent/real/gh" shim "$@"
  check "$RC|$ERR|$GHCALLS" "0||$want|$*" "$label"
}
ent "ghs_ent|ghs_ent|ghes.example.com" "a GitHub Enterprise Server target gets the token in GH_ENTERPRISE_TOKEN too" \
  pr view 7 --repo ghes.example.com/acme/widgets
ent "ghs_ent|ghs_ent|ghes.example.com" "a gh api call to a GitHub Enterprise Server host gets it in GH_ENTERPRISE_TOKEN too" \
  api --hostname GHES.Example.com repos/acme/widgets
GH_ENTERPRISE_TOKEN=inherited ent "|ghs_ent|github.com" "a github.com target clears an inherited GH_ENTERPRISE_TOKEN" \
  pr view 7 --repo github.com/acme/widgets
touch "$STUB_DIR/ent-none"
GH_ENTERPRISE_TOKEN=inherited GH_TOKEN=inherited ent "||" \
  "a GitHub Enterprise Server target no App covers clears an inherited GH_ENTERPRISE_TOKEN and GH_TOKEN" \
  pr view 7 --repo ghes.example.com/acme/widgets
rm -f "$STUB_DIR/ent-none"
ent "|ghs_ent|tenant.ghe.com" "a ghe.com tenant's target gets the token in GH_TOKEN alone" \
  pr view 7 --repo tenant.ghe.com/acme/widgets
ent "|ghs_ent|github.localhost" "a host under github.localhost gets the token in GH_TOKEN alone" \
  api --hostname api.github.localhost repos/acme/widgets

# --- gh-cc-id-session-env -----------------------------------------------------
unset GH_CC_ID_REAL_GH GH_CC_ID_SESSION GH_CC_ID_REAL_GIT
SESSION_CONFIG="$(printf '%s\n' "$GOOD_CONFIG" | yq eval 'del(.identities["repo:github.com/acme/nokey"])' -)
  repo:github.com/solo/tool:
    contributor:
      app-id: 1111111
      private-key: acme-contributor.pem
  org:github.com/usercorp: user
  enterprise:github.com/apponly:
    approver:
      app-id: 6666668
      private-key: ent-approver.pem
  org:ghes.example.com/corp:
    contributor:
      app-id: 1111111
      private-key: acme-contributor.pem"
installed 6666668 "$GH" omega app 68

# session -- run the script with a shim already on PATH; leaves OUT, ERR, RC
# and CALLS.
session() {
  rm -f "$SANDBOX/gh.calls" "$SANDBOX/curl.calls"
  OUT=$(GH_TOKEN=inherited PATH="$SHIM:$REAL_PATH" /bin/bash "$BIN/gh-cc-id-session-env" 2>"$SANDBOX/stderr")
  RC=$?
  ERR=$(cat "$SANDBOX/stderr")
  CALLS=$(cat "$SANDBOX/curl.calls" 2>/dev/null)
  printf '%s\n%s\n' "$OUT" "$ERR" >>"$SANDBOX/all.stderr"
}
config "$SESSION_CONFIG"
session
check "$RC|$ERR" "0|" "the session environment is printed"
ENV_LINES=$OUT
REAL_GIT=$(PATH="$REAL_PATH" type -P git)
check "$(printf '%s\n' "$OUT" | grep '^PATH=')" "PATH=$SHIM:$REAL_PATH" "PATH has the shim first, and once"
check "$(printf '%s\n' "$OUT" | grep '^GH_CC_ID_REAL_GH=')" "GH_CC_ID_REAL_GH=$SANDBOX/real/gh" "the real gh is the one behind the shim"
check "$(printf '%s\n' "$OUT" | grep '^GH_CC_ID_REAL_GIT=')" "GH_CC_ID_REAL_GIT=$REAL_GIT" "the real git is the one behind the shim"
check "$(printf '%s\n' "$OUT" | grep -cE '^GH_CC_ID_SESSION=[0-9a-f]{32}$')" 1 "the session identifier is 32 hex digits"
check "$(printf '%s\n' "$OUT" | grep -vcE '^(PATH|GH_CC_ID_(REAL_GH|REAL_GIT|SESSION)|GIT_CONFIG_(COUNT|KEY_[0-9]+|VALUE_[0-9]+))=')" 0 \
  "every line is one of the documented variables"
mkdir -p "$SANDBOX/gitonly"
ln -sf "$SHIM/git" "$SANDBOX/gitonly/git"
GITONLY=$(PATH="$SANDBOX/gitonly:$SHIM:$REAL_PATH" /bin/bash "$BIN/gh-cc-id-session-env" 2>>"$SANDBOX/all.stderr")
check "$(printf '%s\n' "$GITONLY" | grep -E '^(PATH|GH_CC_ID_REAL_GIT)=')" "PATH=$SHIM:$REAL_PATH
GH_CC_ID_REAL_GIT=$REAL_GIT" "a directory holding only a link to the git shim is dropped, and its git is not the real one"
check "$(printf '%s\n' "$OUT" | grep -ci 'insteadOf')|$(test -e "$SANDBOX/gh.calls" && echo called)|$CALLS" "0||" \
  "the session environment sets no insteadOf key, and calls neither gh nor the API"
check "$(printf '%s\n' "$OUT" | grep -A1 'credential.https://github.com.helper' | grep VALUE | cut -d= -f2-)" "
$BIN/gh-cc-id-app-git-credential-helper
!unset GH_TOKEN GH_ENTERPRISE_TOKEN; $SANDBOX/real/gh auth git-credential" "a host's helpers are cleared, then ours, then the real gh"
check "$(printf '%s\n' "$OUT" | grep -A1 'useHttpPath$' | grep -E '^GIT_CONFIG_(KEY|VALUE)_' | cut -d= -f2- | tr '\n' ' ')" \
  "credential.https://github.com.useHttpPath true credential.https://tenant.ghe.com.useHttpPath true credential.https://ghes.example.com.useHttpPath true " \
  "useHttpPath is set for each host with an App, and for no other host"

# in_session <command>... -- run a command in the printed environment, in
# $SANDBOX/repo.
in_session() {
  local line vars=()
  while IFS= read -r line; do
    vars+=("$line")
  done <<<"$ENV_LINES"
  (cd "$SANDBOX/repo" && env "${vars[@]}" "$@")
}

# pushes <origin> <url git pushes to> <label> -- through the git shim, in a
# checkout whose only remote is origin.
pushes() {
  local before
  checkout "$1"
  before=$(git -C "$SANDBOX/repo" config --local --list)
  check "$(in_session git remote get-url --push origin)" "$2" "$3"
  check "$(git -C "$SANDBOX/repo" config --local --list)" "$before" "  and the checkout's config, the remote's URL included, is as it was"
}
for o in acme Acme AcMe; do
  pushes "git@github.com:$o/widgets.git" "https://github.com/$o/widgets.git" "an org: entry's owner spelled $o goes over HTTPS"
done
pushes git@github.com:acme/widgets https://github.com/acme/widgets.git "an org: entry's repository without .git goes over HTTPS"
pushes ssh://git@github.com/acme/widgets https://github.com/acme/widgets.git "the ssh:// form goes over HTTPS"
pushes ssh://git@ssh.github.com:443/acme/widgets.git https://github.com/acme/widgets.git "ssh.github.com goes over HTTPS to github.com"
pushes tenant@tenant.ghe.com:mobilize/app.git https://tenant.ghe.com/mobilize/app.git "the tenant's slug as the SSH user goes over HTTPS"
pushes git@github.com:beta/app.git https://github.com/beta/app.git "an org an enterprise: App is installed on goes over HTTPS"
pushes git@github.com:zeta/app.git git@github.com:zeta/app.git "an org no enterprise: App is installed on stays on SSH"
pushes git@github.com:omega/app.git git@github.com:omega/app.git \
  "an org only an enterprise: entry's non-default role is installed on stays on SSH"
pushes git@github.com:usercorp/app.git git@github.com:usercorp/app.git "an org with a user entry stays on SSH"
pushes git@github.com:nobody/app.git git@github.com:nobody/app.git "an org with no entry stays on SSH"
pushes git@github.com:solo/tool.git https://github.com/solo/tool.git "a repository entry under an owner with no entry goes over HTTPS"
pushes git@github.com:solo/tool https://github.com/solo/tool.git "  and so does its remote written without .git"
pushes git@github.com:solo/other.git git@github.com:solo/other.git "another repository of that owner stays on SSH"
pushes git@github.com:AcMe/private.git git@github.com:AcMe/private.git "a user repository under an App's owner stays on SSH"
pushes git@github.com:acme/private git@github.com:acme/private "  and so does its remote written without .git"
pushes git@github.com:acme/private-2.git https://github.com/acme/private-2.git "a repository whose name begins with its name does not"
checkout git@github.com:solo/tool
git -C "$SANDBOX/repo" remote add tools git@github.com:solo/tool-tools
check "$(in_session git remote get-url --push origin)|$(in_session git remote get-url --push tools)" \
  "https://github.com/solo/tool.git|git@github.com:solo/tool-tools" \
  "of two remotes written without .git, one with an App and one whose name begins with its name, the second stays on SSH"
# An ssh that folds the alias github_work to github.com, and knows no other.
cat >"$SANDBOX/real/ssh" <<'EOF'
#!/bin/sh
[ "$*" = '-G -- github_work' ] || exit 1
printf 'user git\nhostname github.com\nport 22\n'
EOF
pushes git@github_work:acme/widgets.git https://github.com/acme/widgets.git \
  "an ssh alias holding _ that folds to github.com goes over HTTPS"
pushes git@other_work:acme/widgets.git git@other_work:acme/widgets.git \
  "an ssh alias holding _ that folds to nothing else stays on SSH"
cp "$SANDBOX/plain-ssh" "$SANDBOX/real/ssh"

# A real git stand-in: it hands `config --get-regexp` to the real git, logs
# every other call's arguments to $STUB_DIR/git.calls, and fails as the first
# line of $STUB_DIR/git.fail, `<stderr>|<status>`, says, taking it off. While
# $STUB_DIR/git.background exists, it leaves a process holding its stderr
# for 6 seconds, and while $STUB_DIR/git.hold exists, it prints `held
# stderr` on stderr and waits 2 seconds.
mkdir -p "$SANDBOX/fakegit"
cat >"$SANDBOX/fakegit/git" <<'EOF'
#!/bin/bash
case " $* " in
  *" config --get-regexp "*) exec "$STUB_REAL_GIT" "$@" ;;
esac
printf '%s\n' "$*" >>"$STUB_DIR/git.calls"
[ ! -e "$STUB_DIR/git.background" ] || /bin/sleep 6 &
if [ -e "$STUB_DIR/git.hold" ]; then
  printf 'held stderr\n' >&2
  /bin/sleep 2
fi
if [ -s "$STUB_DIR/git.fail" ]; then
  IFS= read -r first <"$STUB_DIR/git.fail"
  tail -n +2 "$STUB_DIR/git.fail" >"$STUB_DIR/git.fail.next"
  mv "$STUB_DIR/git.fail.next" "$STUB_DIR/git.fail"
  printf '%s\n' "${first%|*}" >&2
  exit "${first##*|}"
fi
EOF
chmod +x "$SANDBOX/fakegit/git"
export STUB_REAL_GIT=$REAL_GIT

# gitshim <arg>... -- run git in the session, the shim handing its call to
# the stand-in; leaves RC, ERR, GITCALLS and SLEEPS.
gitshim() {
  rm -f "$SANDBOX/git.calls" "$SANDBOX/sleeps"
  in_session GH_CC_ID_REAL_GIT="$SANDBOX/fakegit/git" ${GIT_SESSION:+GH_CC_ID_SESSION=$GIT_SESSION} git "$@" \
    >/dev/null 2>"$SANDBOX/stderr"
  RC=$?
  ERR=$(cat "$SANDBOX/stderr")
  GITCALLS=$(cat "$SANDBOX/git.calls" 2>/dev/null)
  SLEEPS=$(tr '\n' ' ' 2>/dev/null <"$SANDBOX/sleeps")
}
checkout https://github.com/acme/widgets.git
gitshim ls-remote git@github.com:acme/widgets.git
check "$RC|$GITCALLS" \
  "0|-c url.https://github.com/acme/widgets.git.insteadOf=git@github.com:acme/widgets.git ls-remote git@github.com:acme/widgets.git" \
  "git ls-remote given an App's SSH URL goes over HTTPS"
gitshim clone ssh://git@github.com/acme/widgets x
check "$RC|$GITCALLS" \
  "0|-c url.https://github.com/acme/widgets.git.insteadOf=ssh://git@github.com/acme/widgets clone ssh://git@github.com/acme/widgets x" \
  "git clone given an App's SSH URL goes over HTTPS"
gitshim -C "$SANDBOX/repo" status
check "$RC|$GITCALLS" "0|-C $SANDBOX/repo status" "a git call that reaches no SSH URL runs with its own arguments alone"
in_session GH_CC_ID_REAL_GIT= git status >/dev/null 2>"$SANDBOX/stderr"
check "$?|$(cat "$SANDBOX/stderr")" "1|gh-cc-id git shim: GH_CC_ID_REAL_GIT is unset; git was not run" "no GH_CC_ID_REAL_GIT"
in_session GH_CC_ID_SESSION= git status >/dev/null 2>"$SANDBOX/stderr"
check "$?|$(cat "$SANDBOX/stderr")" "1|gh-cc-id git shim: GH_CC_ID_SESSION is unset; git was not run" "no GH_CC_ID_SESSION"
rm -f "$CONFIG"
GIT_SESSION=gitnoconfig gitshim ls-remote git@github.com:acme/widgets.git
check "$RC|$ERR|$GITCALLS" "4|gh-cc-id-app-token-mint: $CONFIG: no config file|" \
  "a --dry-run that exits 4 for a URL the call reaches stops it, and no git runs"
config "$SESSION_CONFIG"
printf '%s\n' "fatal: unable to access 'x': The requested URL returned error: 503|128" \
  "ssh: connect to host github.com port 22: Connection timed out|128" >"$SANDBOX/git.fail"
gitshim fetch
check "$RC|$SLEEPS|$(printf '%s\n' "$GITCALLS" | grep -c fetch)" "0|2 4 |3" "a git call that fails transiently is run again after 2 and 4 seconds"
E429="fatal: unable to access 'x': The requested URL returned error: 429"
printf '%s\n' "$E429|1" "$E429|1" "$E429|1" "$E429|7" >"$SANDBOX/git.fail"
gitshim fetch
check "$RC|$SLEEPS|$(printf '%s\n' "$GITCALLS" | grep -c fetch)|$(printf '%s\n' "$ERR" | grep -c 429)" "7|2 4 8 |4|4" \
  "a git call is run again at most 3 times, every failed run's stderr reaching the caller"
printf '%s\n' "fatal: repository not found|128" >"$SANDBOX/git.fail"
gitshim fetch
check "$RC|$SLEEPS|$(printf '%s\n' "$GITCALLS" | grep -c fetch)" "128||1" "a git call that fails otherwise is not run again"
printf '%s\n' "error: pathspec 'timeout.c' did not match any file(s) known to git|1" >"$SANDBOX/git.fail"
gitshim add timeout.c
check "$RC|$SLEEPS|$(printf '%s\n' "$GITCALLS" | grep -c add)" "1||1" "a pathspec naming a timeout is no transient failure"
printf '%s\n' "hook: Connection refused|1" >"$SANDBOX/git.fail"
gitshim -c x.y=z commit -m x
check "$RC|$SLEEPS|$(printf '%s\n' "$GITCALLS" | grep -c commit)" "1||1" \
  "a call that reaches no remote is not run again, though its stderr names a transient cause"
printf '%s\n' "fatal: unable to access 'x': The requested URL returned error: 503|1" >"$SANDBOX/git.fail"
gitshim remote -v update
check "$RC|$SLEEPS|$(printf '%s\n' "$GITCALLS" | grep -c update)" "0|2 |2" "git remote update is run again"
rm -f "$SANDBOX/git.fail"
touch "$SANDBOX/git.background"
started=$(date +%s)
gitshim fetch
check "$RC|$(($(date +%s) - started < 4))" "0|1" "the git shim returns when git exits, though a process it left holds its stderr"
rm -f "$SANDBOX/git.background"
# gitshim_alone <arg>... -- the git shim as the process itself, in the session.
gitshim_alone() {
  local line vars=()
  while IFS= read -r line; do
    vars+=("$line")
  done <<<"$ENV_LINES"
  cd "$SANDBOX/repo" && exec env "${vars[@]}" GH_CC_ID_REAL_GIT="$SANDBOX/fakegit/git" /bin/bash "$SHIM/git" "$@" \
    </dev/null >/dev/null
}
touch "$SANDBOX/git.hold"
rm -f "$SANDBOX/git.calls"
gitshim_alone fetch 2>"$SANDBOX/signal.err" &
terminate "$!" git.calls
rm -f "$SANDBOX/git.hold"
check "$RC|$(cat "$SANDBOX/signal.err")" "143|held stderr" \
  "a git shim ended by SIGTERM while git runs relays git's stderr and exits 143"

# Revisions and refspecs shaped like an scp-like URL with no user are no
# URL, and need neither openssl nor github-ref.
mkdir -p "$SANDBOX/noopenssl"
for tool in bash sh env cat mktemp rm tr date; do
  ln -sf "$(PATH=$REAL_PATH type -P "$tool")" "$SANDBOX/noopenssl/$tool"
done
checkout https://github.com/acme/widgets.git
for args in "show HEAD:docs/file" "show v1.2:docs/file" "push origin HEAD:release/x" "ls-remote github.com:acme/widgets"; do
  read -ra argv <<<"$args"
  rm -f "$SANDBOX/git.calls"
  (cd "$SANDBOX/repo" && PATH="$SANDBOX/noopenssl" GH_CC_ID_REAL_GIT="$SANDBOX/fakegit/git" \
    GH_CC_ID_SESSION=revs /bin/bash "$SHIM/git" "${argv[@]}" >/dev/null 2>"$SANDBOX/stderr")
  check "$?|$(cat "$SANDBOX/stderr")|$(cat "$SANDBOX/git.calls" 2>/dev/null)" "0||$args" \
    "'git $args' runs as it is, with no openssl on PATH"
done

# The git shim runs github-ref with the shim's directories off PATH, so a
# github-ref only such a directory holds is none. A copy of the plugin with
# no github-tools beside it, on a PATH of the tools the shim needs.
mkdir -p "$SANDBOX/plug/gh-cc-id" "$SANDBOX/minpath" "$SANDBOX/shimref" "$SANDBOX/badref"
cp -R "$TEST_DIR/../shim" "$TEST_DIR/../lib" "$TEST_DIR/../bin" "$SANDBOX/plug/gh-cc-id/"
for tool in bash sh env cat mktemp rm mkdir mv grep tr date openssl; do
  ln -sf "$(PATH=$REAL_PATH type -P "$tool")" "$SANDBOX/minpath/$tool"
done
ln -sf "$SANDBOX/plug/gh-cc-id/shim/git" "$SANDBOX/shimref/git"
ln -sf "$GITHUB_TOOLS_BIN/github-ref" "$SANDBOX/shimref/github-ref"
printf '#!/bin/sh\necho "stub github-ref: broken" >&2\nexit 1\n' >"$SANDBOX/badref/github-ref"
chmod +x "$SANDBOX/badref/github-ref"
# noref <dir> <arg>... -- run the copy's git shim with <dir> ahead of the
# tools on PATH; leaves RC, ERR and GITCALLS.
noref() {
  local dir=$1
  shift
  rm -f "$SANDBOX/git.calls"
  (cd "$SANDBOX/repo" && PATH="$dir:$SANDBOX/minpath" GH_CC_ID_REAL_GIT="$SANDBOX/fakegit/git" \
    GH_CC_ID_SESSION=noref /bin/bash "$SANDBOX/plug/gh-cc-id/shim/git" "$@" >/dev/null 2>"$SANDBOX/stderr")
  RC=$?
  ERR=$(cat "$SANDBOX/stderr")
  GITCALLS=$(cat "$SANDBOX/git.calls" 2>/dev/null)
}
checkout https://github.com/acme/widgets.git
noref "$SANDBOX/shimref" ls-remote git@github.com:acme/widgets.git
check "$RC|$ERR|$GITCALLS" "1|gh-cc-id git shim: github-ref is not on PATH; enable the github-tools plugin; git was not run|" \
  "an SSH URL is refused, and no git runs, when the only github-ref on PATH is in a directory holding the shim"
noref "$SANDBOX/shimref" ls-remote git@github.com:acme/widgets.git
check "$RC|$GITCALLS" "1|" "  and is refused again, having cached nothing"
noref "$SANDBOX/shimref" status
check "$RC|$ERR|$GITCALLS" "0||status" "  while a call that reaches no SSH URL runs"
noref "$SANDBOX/badref" ls-remote git@github.com:acme/widgets.git
check "$RC|$ERR|$GITCALLS" "1|stub github-ref: broken
gh-cc-id git shim: github-ref repo exited 1 for git@github.com:acme/widgets.git; git was not run|" \
  "an SSH URL is refused below github-ref's error, and no git runs, when github-ref fails other than by refusing it"

# credential <path> [<host>] -- ask git for a credential for <host>, by
# default github.com, in the session, with GH_TOKEN and GH_ENTERPRISE_TOKEN
# inherited; leaves OUT as username|password, ERR and RC.
credential() {
  rm -f "$SANDBOX/other-helper" "$SANDBOX/gh.calls"
  OUT=$(printf 'protocol=https\nhost=%s\npath=%s\n\n' "${2:-github.com}" "$1" |
    GH_TOKEN=inherited GH_ENTERPRISE_TOKEN=inherited in_session git credential fill 2>"$SANDBOX/stderr")
  RC=$?
  ERR=$(cat "$SANDBOX/stderr")
  OUT=$(printf '%s\n' "$OUT" | grep -E '^(username|password)=' | cut -d= -f2- | tr '\n' '|')
  OTHER=$(test -e "$SANDBOX/other-helper" && echo asked || echo not asked)
}
checkout git@github.com:acme/widgets.git
fresh
installed 1111111 "$GH" AcMe widgets 51
credential AcMe/widgets.git
check "$RC|$OUT|$OTHER" "0|x-access-token|ghs_1111111_51||not asked" "git gets the App's token, and no helper of the user's is asked"
credential nobody/app.git
check "$RC|$OUT|$OTHER" "0|rui|login||not asked" "with no App git gets the user's gh login, GH_TOKEN and GH_ENTERPRISE_TOKEN cleared"
credential nobody/app.git ghes.example.com
check "$RC|$OUT|$OTHER" "0|rui|login||not asked" \
  "on a GitHub Enterprise Server host, a repository no App covers gets the user's gh login, both tokens cleared"
credential acme/notinstalled.git
check "$OUT|$OTHER|$(cat "$SANDBOX/gh.calls" 2>/dev/null)|$([ "$RC" -ne 0 ] && echo failed)" "|not asked||failed" \
  "after a failed mint git stops and asks no later helper"

# A copy of the plugin with the github-tools plugin installed beside it, in a
# session launched on a PATH that holds no github-ref: every program the git
# shim starts, directly or through git, finds github-ref beside the plugin,
# as the shim does.
mkdir -p "$SANDBOX/beside/gh-cc-id" "$SANDBOX/beside/github-tools/bin"
cp -R "$TEST_DIR/../shim" "$TEST_DIR/../lib" "$TEST_DIR/../bin" "$SANDBOX/beside/gh-cc-id/"
ln -sf "$GITHUB_TOOLS_BIN/github-ref" "$SANDBOX/beside/github-tools/bin/github-ref"
NOREF_PATH=
rest=$REAL_PATH:
while [ -n "$rest" ]; do
  dir=${rest%%:*}
  rest=${rest#*:}
  [ -x "$dir/github-ref" ] || NOREF_PATH=$NOREF_PATH:$dir
done
NOREF_PATH=${NOREF_PATH#:}
BESIDE_ENV=$(PATH=$NOREF_PATH /bin/bash "$SANDBOX/beside/gh-cc-id/bin/gh-cc-id-session-env" 2>>"$SANDBOX/all.stderr")
# in_beside <command>... -- run a command in the copy's session environment,
# in $SANDBOX/repo; leaves OUT, RC and ERR.
in_beside() {
  local line vars=()
  while IFS= read -r line; do
    vars+=("$line")
  done <<<"$BESIDE_ENV"
  OUT=$(cd "$SANDBOX/repo" && env "${vars[@]}" "$@" 2>"$SANDBOX/stderr")
  RC=$?
  ERR=$(cat "$SANDBOX/stderr")
}
check "$(PATH=$NOREF_PATH type -P github-ref)|$(printf '%s\n' "$BESIDE_ENV" | grep -c '^PATH=')" "|1" \
  "the copy's session is launched on a PATH holding no github-ref"
checkout git@github.com:acme/widgets.git
fresh
rm -f "$SANDBOX/git.calls"
in_beside GH_CC_ID_REAL_GIT="$SANDBOX/fakegit/git" git ls-remote git@github.com:acme/widgets.git
check "$RC|$ERR|$(cat "$SANDBOX/git.calls" 2>/dev/null)" \
  "0||-c url.https://github.com/acme/widgets.git.insteadOf=git@github.com:acme/widgets.git ls-remote git@github.com:acme/widgets.git" \
  "the git shim's github-ref and --dry-run find github-ref beside the plugin"
in_beside git credential fill <<<"$(printf 'protocol=https\nhost=github.com\npath=acme/widgets.git\n')"
check "$RC|$ERR|$(printf '%s\n' "$OUT" | grep -E '^(username|password)=' | cut -d= -f2- | tr '\n' '|')" \
  "0||x-access-token|ghs_1111111_51|" \
  "the credential helper git runs under the git shim mints with github-ref found beside the plugin"
checkout https://github.com/acme/widgets.git
rm -f "$SANDBOX/gh.calls"
in_beside git -c 'alias.issues=!gh issue list' issues </dev/null
check "$RC|$ERR|$(grep -c 'repo view' "$SANDBOX/gh.calls")|$(grep -c '^ghs_1111111_51|github.com|issue list$' "$SANDBOX/gh.calls")" \
  "0||1|1" "the gh shim git runs under the git shim looks the origin up with github-ref found beside the plugin"

# The plugin and github-tools in the plugin cache, github-tools installed for
# one project alone, and a session launched in that project. A push run from
# the project with -C naming a repository outside it asks the credential
# helper, which git runs in that repository, for the App's token: the mint
# there uses the github-ref the git shim found in the project. The push asks
# before its first request, as http.proactiveAuth (git 2.46 or later) makes
# it, and its proxy, a closed port on 127.0.0.1, then fails it. Under an
# older git the case is skipped.
CACHED_PLUGINS="$SANDBOX/cached/plugins"
CACHED_COPY="$CACHED_PLUGINS/cache/mkt/gh-cc-id/1.0.0"
mkdir -p "$CACHED_COPY" "$CACHED_PLUGINS/cache/mkt/github-tools/1.0.0/bin" "$SANDBOX/cachedproj"
cp -R "$TEST_DIR/../shim" "$TEST_DIR/../lib" "$TEST_DIR/../bin" "$CACHED_COPY/"
ln -sf "$GITHUB_TOOLS_BIN/github-ref" "$CACHED_PLUGINS/cache/mkt/github-tools/1.0.0/bin/github-ref"
P="$SANDBOX/cachedproj" yq eval -n -o=json \
  '{"plugins": {"github-tools@mkt": [{"scope": "project", "projectPath": strenv(P), "version": "1.0.0"}]}}' \
  >"$CACHED_PLUGINS/installed_plugins.json"
CACHED_ENV=$(cd "$SANDBOX/cachedproj" && PATH=$NOREF_PATH /bin/bash "$CACHED_COPY/bin/gh-cc-id-session-env" 2>>"$SANDBOX/all.stderr")
rm -rf "$SANDBOX/outside"
git init -q "$SANDBOX/outside"
git -C "$SANDBOX/outside" -c user.name=t -c user.email=t@example.com commit -q --allow-empty -m x
git -C "$SANDBOX/outside" remote add origin git@github.com:acme/widgets.git
vars=()
while IFS= read -r line; do
  vars+=("$line")
done <<<"$CACHED_ENV"
git_version=$(git --version)
if ! [[ $git_version =~ ([0-9]+)\.([0-9]+) ]] ||
  [ "${BASH_REMATCH[1]}" -lt 2 ] ||
  { [ "${BASH_REMATCH[1]}" -eq 2 ] && [ "${BASH_REMATCH[2]}" -lt 46 ]; }; then
  echo "SKIP  a push from a project-scope install, with -C outside the project (http.proactiveAuth needs git 2.46 or later: $git_version)"
else
  fresh
  rm -f "$SANDBOX/curl.calls"
  OUT=$(cd "$SANDBOX/cachedproj" && env "${vars[@]}" git -C "$SANDBOX/outside" \
    -c http.proactiveAuth=basic -c http.proxy=http://127.0.0.1:9 push origin HEAD:refs/heads/x 2>&1)
  RC=$?
  printf '%s\n' "$OUT" >>"$SANDBOX/all.stderr"
  check "$(printf '%s\n' "$CACHED_ENV" | grep -c '^PATH=')|$(printf '%s\n' "$OUT" | grep -c 'github-ref is not on PATH')|$(grep -c "^1111111 POST $GH/app/installations/51/access_tokens$" "$SANDBOX/curl.calls" 2>/dev/null)|$([ "$RC" -ne 0 ] && echo failed)" \
    "1|0|1|failed" \
    "a push from a project-scope install, with -C outside the project, has its credential helper mint the App's token"
fi

GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=user.name GIT_CONFIG_VALUE_0=Rui session
check "$(printf '%s\n' "$OUT" | grep -c 'GIT_CONFIG_KEY_0=')|$(printf '%s\n' "$OUT" | grep -c 'GIT_CONFIG_KEY_1=')|$(printf '%s\n' "$OUT" | grep '^GIT_CONFIG_COUNT=')" \
  "0|1|GIT_CONFIG_COUNT=$((1 + $(printf '%s\n' "$OUT" | grep -c '^GIT_CONFIG_KEY_')))" \
  "the pairs go on from those already in the environment, and the count is the total"

# session_fails <status> <stderr> <label> -- the script exits <status>,
# prints nothing on stdout, and prints <stderr> on stderr after its name.
session_fails() {
  session
  check "$RC|$OUT|$ERR" "$1||gh-cc-id-session-env: $2" "$3"
}
rm -f "$CONFIG"
session_fails 4 "$CONFIG: no config file" "an absent config exits 4"
config 'schema-version: [1'
session_fails 4 "$CONFIG: malformed YAML, or not one document" "a malformed config exits 4"
config 'schema-version: 1'
session_fails 4 "$CONFIG: schema-version 1 is lower than 2, the lowest this reader understands" "a schema-version 1 config exits 4"
config 'schema-version: 2
default-role: contributor'
session_fails 4 "$CONFIG: default-role contributor is defined by no identity" "an invalid config exits 4"
config "$GOOD_CONFIG"

# --- the grant hooks ----------------------------------------------------------
HOOKS="$(cd "$TEST_DIR/../hooks" && pwd)"
# The hooks' PATH carries no plugin's bin/, as a hook's does not; each finds
# github-ref in the github-tools plugin beside its own.
HOOK_PATH="$SANDBOX/real:$SANDBOX/bin:$PATH"
GRANTS="$STATE/grants"
export GH_CC_ID_REAL_GH="$SANDBOX/real/gh" GH_CC_ID_SESSION=s1
api token DELETE "$GH/installation/token" 204 ''
installed 2222222 "$GH" acme gadgets 58
installed 2222222 "$GH" ACME Widgets 52
show_keys

# hook <script> <event JSON> -- run a hook on the event, as a child of this
# shell, which therefore stands in for the session's claude process, and wait
# for the sweep grant-write.sh leaves running detached. Leaves OUT, ERR, RC,
# CALLS and TOKENS, the tokens the stub curl was sent as bearers.
hook() {
  printf '%s' "$2" >"$SANDBOX/event.json"
  rm -f "$SANDBOX/curl.calls" "$SANDBOX/curl.tokens"
  PATH="$HOOK_PATH" "$HOOKS/$1" <"$SANDBOX/event.json" >"$SANDBOX/hook.out" 2>"$SANDBOX/stderr"
  RC=$?
  while pgrep -f "$HOOKS/grant-write.sh" >/dev/null; do /bin/sleep 0.1; done
  OUT=$(cat "$SANDBOX/hook.out")
  ERR=$(cat "$SANDBOX/stderr")
  printf '%s\n%s\n' "$OUT" "$ERR" >>"$SANDBOX/all.stderr"
  CALLS=$(cat "$SANDBOX/curl.calls" 2>/dev/null)
  TOKENS=$(cat "$SANDBOX/curl.tokens" 2>/dev/null)
}
# bash_event <event name> <agent type> <command> [<agent id> [<tool use id>]]
# -- print a Bash tool event; an empty agent type is the main session's, whose
# agent fields are null.
bash_event() {
  E=$1 A=$2 C=$3 AID=${4-a1} TID=${5-t1} yq -n -o=json -I=0 \
    '{"hook_event_name": strenv(E), "tool_name": "Bash", "tool_input": {"command": strenv(C), "description": "d"},
      "agent_type": strenv(A), "agent_id": strenv(AID), "tool_use_id": strenv(TID), "cwd": "/"}
      | with(select(.agent_type == ""); .agent_type = null | .agent_id = null)'
}
# write <agent type> <command> [<agent id> [<tool use id>]] -- run
# grant-write.sh on a PreToolUse event.
write() {
  hook grant-write.sh "$(bash_event PreToolUse "$@")"
}
# grants -- the grants there are, on one line.
grants() {
  find "$GRANTS" -type f 2>/dev/null | sort | tr '\n' ' '
}
# only_grant -- the one grant's path.
only_grant() {
  find "$GRANTS" -type f 2>/dev/null
}

fresh
rm -rf "$GRANTS" "$SANDBOX/curl.argv"
write sdlc:pr-approver "pr-review-submit 'github.com/acme/widgets#7' --verdict approve"
G=$(only_grant)
NAME=${G##*/}
check "$RC|$ERR|$(printf '%s\n' "$G" | wc -l | tr -d ' ')" "0||1" "a listed agent's command naming a pull request writes one grant"
check "$OUT" "{\"hookSpecificOutput\":{\"hookEventName\":\"PreToolUse\",\"updatedInput\":{\"command\":\"export GH_CC_ID_GRANT=$NAME\\npr-review-submit 'github.com/acme/widgets#7' --verdict approve\",\"description\":\"d\"}}}" \
  "  and returns the command rewritten to carry the grant's name, its other input kept, and no permission decision"
check "$(find "$G" -perm 600 | wc -l | tr -d ' ')" 1 "  the grant has mode 600"
check "$(yq -o=json -I=0 '.' "$G")" \
  "{\"host\":\"github.com\",\"owner\":\"acme\",\"repo\":\"widgets\",\"number\":7,\"role\":\"approver\",\"claude-pid\":$$,\"agent-id\":\"a1\",\"tool-use-id\":\"t1\",\"background\":false,\"ended\":false,\"token\":\"ghs_2222222_52\"}" \
  "  and holds the pull request, the role, the claude process, the agent, the call and the approver's token"
check "$(grep -c -- '--data {"repositories":\["widgets"\],"permissions":{"pull_requests":"write"}}' "$SANDBOX/curl.argv")" 1 \
  "  a token asked for the grant's repository alone, with pull-request permissions alone"
check "$(printf '%s\n%s\n' "$OUT" "$ERR" | grep -c ghs_)" 0 "  and nothing the hook prints holds the token"
hide_keys
GH_CC_ID_GRANT=$NAME target "ghs_2222222_52|github.com" "the gh shim runs the pull request's calls under the grant" \
  pr review 7 --approve --repo github.com/acme/widgets
GH_CC_ID_GRANT=$NAME target "ghs_1111111_51|github.com" "  and any other call as the default role" \
  pr view 8 --repo github.com/acme/widgets
show_keys
hook grant-revoke.sh "$(bash_event PostToolUse sdlc:pr-approver x a1 t2)"
check "$RC|$OUT|$(grants)" "0||$G " "PostToolUse of another call leaves the grant"
rm -rf "$GRANTS"
for event in PostToolUse PostToolUseFailure; do
  write sdlc:pr-approver "x github.com/acme/widgets#7"
  hook grant-revoke.sh "$(bash_event "$event" sdlc:pr-approver x a1 t1)"
  check "$RC|$OUT|$ERR|$(grants)|$CALLS|$TOKENS" "0||||token DELETE $GH/installation/token|ghs_2222222_52" \
    "$event of the grant's call revokes its token and deletes it"
done
write sdlc:pr-approver "x github.com/acme/widgets#7" a9 t9
hook grant-revoke.sh "$(bash_event SubagentStop sdlc:pr-approver '' a8)"
check "$(grants)" "$(only_grant) " "SubagentStop of another agent leaves the grant"
hook grant-revoke.sh "$(bash_event SubagentStop sdlc:pr-approver '' a9)"
check "$(grants)|$CALLS" "|token DELETE $GH/installation/token" "SubagentStop of the grant's agent revokes and deletes it"
hook grant-write.sh "$(bash_event PreToolUse sdlc:pr-approver "x github.com/acme/widgets#7" a7 t7 |
  yq -p=json -o=json -I=0 '.tool_input.run_in_background = true')"
check "$(yq '.background' "$(only_grant)")|$(printf '%s' "$OUT" | yq -p=json '.hookSpecificOutput.updatedInput.run_in_background')" \
  "true|true" "a grant for a call run in the background says so, and the call still runs in the background"
hook grant-revoke.sh "$(bash_event PostToolUse sdlc:pr-approver x a7 t7)"
check "$(grants)|$CALLS" "$(only_grant) |" "PostToolUse of a background call, which comes as its command starts, leaves its grant"
hook grant-revoke.sh "$(bash_event SubagentStop sdlc:pr-approver '' a7)"
check "$(grants)|$CALLS" "|token DELETE $GH/installation/token" "  and its agent's SubagentStop revokes and deletes it"

# github-ref failing other than by refusing, on a word of the command or on
# a config key: the command is denied with github-ref's error, and no grant
# is written.
SAVED_HOOK_PATH=$HOOK_PATH
HOOK_PATH="$SANDBOX/failref:$HOOK_PATH"
rm -rf "$GRANTS"
printf '%s\n' 'github.com/acme/widgets#7' >"$SANDBOX/failref.on"
write sdlc:pr-approver "x github.com/acme/widgets#7"
check "$RC|$(printf '%s' "$OUT" | yq -p=json '.hookSpecificOutput.permissionDecision')|$(printf '%s' "$OUT" | yq -p=json '.hookSpecificOutput.permissionDecisionReason')|$(grants)|$CALLS" \
  "0|deny|stub github-ref: broken
grant-write.sh: github-ref item failed (exit 1) on github.com/acme/widgets#7||" \
  "github-ref failing on a word of the command: the command is denied with its error, no grant, no mint"
KEY=$(yq '.identities | keys | .[0]' "$CONFIG")
case "$KEY" in
  repo:*) printf '%s\n' "${KEY#*:}" >"$SANDBOX/failref.on" ;;
  *) printf '%s/x\n' "${KEY#*:}" >"$SANDBOX/failref.on" ;;
esac
write sdlc:pr-approver "x github.com/acme/widgets#7"
check "$RC|$(printf '%s' "$OUT" | yq -p=json '.hookSpecificOutput.permissionDecision')|$(printf '%s' "$OUT" | yq -p=json '.hookSpecificOutput.permissionDecisionReason')|$(grants)" \
  "0|deny|stub github-ref: broken
grant-write.sh: github-ref repo failed (exit 1)|" \
  "github-ref failing on a config key: the command is denied with its error, no grant"
HOOK_PATH=$SAVED_HOOK_PATH

# The plugin loaded as an override, in a set that holds no github-tools, with
# no github-ref on PATH: the hook uses the github-tools installed under the
# config directory, and with none installed denies a listed agent's command
# that can name a pull request, and no other.
OVERRIDE="$SANDBOX/overrides/default/gh-cc-id"
OVERRIDE_CLAUDE="$SANDBOX/overrideclaude"
mkdir -p "$OVERRIDE" "$OVERRIDE_CLAUDE/plugins/cache/thevoskamps/github-tools/1.0.0/bin"
cp -R "$TEST_DIR/../hooks" "$TEST_DIR/../lib" "$TEST_DIR/../bin" "$TEST_DIR/../shim" "$OVERRIDE/"
printf 'source: x\n' >"$OVERRIDE/.cr-plugin-override.yml"
ln -s "$GITHUB_TOOLS_BIN/github-ref" "$OVERRIDE_CLAUDE/plugins/cache/thevoskamps/github-tools/1.0.0/bin/github-ref"
yq eval -n -o=json '{"plugins": {"github-tools@thevoskamps": [{"scope": "user", "version": "1.0.0"}]}}' \
  >"$OVERRIDE_CLAUDE/plugins/installed_plugins.json"
SAVED_HOOKS=$HOOKS
HOOKS="$OVERRIDE/hooks"
HOOK_PATH="$SANDBOX/real:$SANDBOX/bin:$NOREF_PATH"
export CLAUDE_CONFIG_DIR="$OVERRIDE_CLAUDE"
rm -rf "$GRANTS"
write sdlc:pr-approver "x github.com/acme/widgets#7"
check "$RC|$(yq '.role' "$(only_grant)")|$(printf '%s' "$OUT" | yq -p=json '.hookSpecificOutput | has("updatedInput")')" \
  "0|approver|true" "an override whose set holds no github-tools writes the grant with the installed github-ref"
rm -rf "$GRANTS"
rm -f "$OVERRIDE_CLAUDE/plugins/installed_plugins.json"
write sdlc:pr-approver "x github.com/acme/widgets#7"
check "$RC|$(printf '%s' "$OUT" | yq -p=json '.hookSpecificOutput.permissionDecision')|$(printf '%s' "$OUT" | yq -p=json '.hookSpecificOutput.permissionDecisionReason')|$(grants)|$CALLS" \
  "0|deny|grant-write.sh: cannot find github-ref, so the command's pull request cannot be read and sdlc:pr-approver cannot be given its role approver; install or enable the github-tools plugin; the command was not run||" \
  "no github-ref anywhere: a listed agent's command naming a pull request is denied, saying why"
write sdlc:pr-approver "ls -l"
check "$RC|$OUT|$(grants)" "0||" "  while its command that names none runs as it stands"
write sdlc:issue-fixer "x github.com/acme/widgets#7"
check "$RC|$OUT|$(grants)" "0||" "  and so does an unlisted agent's"
unset CLAUDE_CONFIG_DIR
HOOKS=$SAVED_HOOKS
HOOK_PATH=$SAVED_HOOK_PATH

# A grant of another, live claude process, and one of a process gone.
/bin/sleep 600 &
LIVE=$!
/bin/sleep 0 &
GONE=$!
wait "$GONE"
# grant_for <pid> <name> -- write a grant of the claude process <pid>.
grant_for() {
  mkdir -p "$GRANTS"
  printf 'host: github.com\nowner: acme\nrepo: widgets\nnumber: 7\nrole: approver\nclaude-pid: %s\nagent-id: a5\ntool-use-id: t5\nended: false\ntoken: ghs_%s\n' \
    "$1" "$2" >"$GRANTS/$2"
}
grant_for "$LIVE" live
grant_for $$ mine
hook grant-revoke.sh '{"hook_event_name":"SessionEnd"}'
check "$(grants)|$TOKENS" "$GRANTS/live |ghs_mine" "SessionEnd revokes its own session's grants and leaves another live session's"
grant_for "$GONE" gone
write '' "x github.com/acme/widgets#7"
check "$RC|$OUT|$(grants)|$TOKENS" "0||$GRANTS/live |ghs_gone" "grant-write.sh revokes a grant whose claude process is gone, whatever the event"
grant_for "$GONE" gone
hook grant-revoke.sh "$(bash_event PostToolUse '' x '' t0)"
check "$(grants)|$TOKENS" "$GRANTS/live |ghs_gone" "  and so does grant-revoke.sh"
hook grant-revoke.sh "$(bash_event PostToolUse '' x '' t0)"
check "$(grants)|$CALLS" "$GRANTS/live |" "a grant whose command is still running is left, with no call"
kill "$LIVE"
wait "$LIVE" 2>/dev/null
rm -f "$GRANTS/live"

# A revoke GitHub fails stays, marked ended, until a later run revokes it.
grant_for $$ flaky
api token DELETE "$GH/installation/token" 500 '{"message":"Server Error"}'
hook grant-revoke.sh '{"hook_event_name":"SessionEnd"}'
check "$RC|$(grants)|$(yq '.ended' "$GRANTS/flaky")" "0|$GRANTS/flaky |true" "a failed revoke leaves the grant, marked ended"
check "$ERR" "grant-revoke.sh: DELETE /installation/token answered 500: Server Error
grant-revoke.sh: could not revoke the token of the grant $GRANTS/flaky; it stays, marked ended, for the next hook run to revoke" \
  "  and says so on stderr"
hook grant-revoke.sh "$(bash_event SubagentStop sdlc:pr-fixer '' a3)"
check "$(grants)|$TOKENS" "$GRANTS/flaky |ghs_flaky" "  the next run, whatever its event, tries again"
write '' "x"
check "$RC|$OUT|$ERR|$(grants)|$TOKENS" "0|||$GRANTS/flaky |ghs_flaky" \
  "  grant-write.sh tries again too, and prints nothing when the revoke fails"
api token DELETE "$GH/installation/token" 401 '{"message":"Bad credentials"}'
write '' "x"
check "$RC|$OUT|$(grants)|$TOKENS" "0|||ghs_flaky" "  and a token GitHub answers is no longer valid is deleted"
api token DELETE "$GH/installation/token" 204 ''

# A grant-write.sh killed before it renamed its temporary file leaves the
# token there; a sweep revokes it once that process is gone.
mkdir -p "$GRANTS"
for pair in "$GONE gone1 tmpgone" "$$ live1 tmplive"; do
  read -r writer suffix token <<<"$pair"
  printf 'host: github.com\nowner: acme\nrepo: widgets\nnumber: 7\nrole: approver\nclaude-pid: %s\nagent-id: a5\ntool-use-id: t5\nended: false\ntoken: ghs_%s\n' \
    $$ "$token" >"$GRANTS/.grant.$writer.$suffix"
done
printf 'host: github.com\n' >"$GRANTS/.grant.$GONE.half1"
hook grant-revoke.sh "$(bash_event PostToolUse '' x '' t0)"
check "$(grants)|$TOKENS" "$GRANTS/.grant.$$.live1 |ghs_tmpgone" \
  "a temporary grant file whose grant-write.sh is gone has its token revoked and is deleted, as is one holding no token yet, and one whose grant-write.sh runs is left"
rm -rf "$GRANTS"

# A grant that cannot be written has its token revoked.
mkdir -p "${GRANTS%/*}"
: >"$GRANTS"
write sdlc:pr-approver "x github.com/acme/widgets#7"
check "$RC|$OUT|$TOKENS" \
  "0|{\"hookSpecificOutput\":{\"hookEventName\":\"PreToolUse\",\"permissionDecision\":\"deny\",\"permissionDecisionReason\":\"grant-write.sh: could not write a grant in $GRANTS for github.com/acme/widgets#7; its token is revoked\"}}|ghs_2222222_52" \
  "when the grant cannot be written, the command is denied and the minted token revoked"
rm -f "$GRANTS"

# Every way out of grant-write.sh once a token is minted, for a call run in
# the foreground and one run in the background, either leaves the grant the
# rewritten command names or revokes the token and leaves no grant. The stubs
# in $SANDBOX/fail run the real command of their name unless FAIL_AT names the
# step they stand in for; at `signal`, mv renames the grant into place, then
# sends the hook SIGTERM.
mkdir -p "$SANDBOX/fail"
for cmd in openssl mkdir mktemp mv yq; do
  printf '#!/bin/bash\nREAL=%q\n' "$(command -v "$cmd")" >"$SANDBOX/fail/$cmd"
  cat >>"$SANDBOX/fail/$cmd" <<'EOF'
case "${FAIL_AT-}:${0##*/}:$*" in
  openssl:openssl:rand*) exit 1 ;;
  rewrite:yq:*updatedInput*) exit 1 ;;
  mkdir:mkdir:*/grants) exit 1 ;;
  mktemp:mktemp:*/.grant.*) exit 1 ;;
  write:yq:*'.host = strenv(H)'*) exit 1 ;;
  mv:mv:*/grants/*) exit 1 ;;
  signal:mv:*/grants/*)
    "$REAL" "$@"
    kill -TERM "$PPID"
    exit 0
    ;;
esac
exec "$REAL" "$@"
EOF
  chmod +x "$SANDBOX/fail/$cmd"
done
SAVED_HOOK_PATH=$HOOK_PATH
HOOK_PATH="$SANDBOX/fail:$HOOK_PATH"
DENIED_WRITE="{\"hookSpecificOutput\":{\"hookEventName\":\"PreToolUse\",\"permissionDecision\":\"deny\",\"permissionDecisionReason\":\"grant-write.sh: could not write a grant in $GRANTS for github.com/acme/widgets#7; its token is revoked\"}}"
DENIED_TOKEN='{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"grant-write.sh: gh-cc-id-app-token-mint printed no token for github.com/acme/widgets#7"}}'
for bg in false true; do
  bash_event PreToolUse sdlc:pr-approver "x github.com/acme/widgets#7" |
    B=$bg yq -p=json -o=json -I=0 '.tool_input.run_in_background = (strenv(B) == "true")' >"$SANDBOX/bg.json"
  EVENT_BG=$(cat "$SANDBOX/bg.json")
  rm -rf "$GRANTS"
  hook grant-write.sh "$EVENT_BG"
  G=$(only_grant)
  check "$(printf '%s' "$OUT" | yq -p=json '.hookSpecificOutput.updatedInput.command' | head -n 1)|$(grants)|$TOKENS" \
    "export GH_CC_ID_GRANT=${G##*/}|$G |" "background $bg: a grant written is the one the rewritten command names"
  for at in openssl rewrite mkdir mktemp write mv; do
    rm -rf "$GRANTS"
    FAIL_AT=$at hook grant-write.sh "$EVENT_BG"
    check "$RC|$OUT|$(grants)|$TOKENS" "0|$DENIED_WRITE||ghs_2222222_52" \
      "background $bg: when the step '$at' fails, the command is denied, no grant is left and the token is revoked"
  done
  rm -rf "$GRANTS"
  FAIL_AT=signal hook grant-write.sh "$EVENT_BG"
  check "$RC|$OUT|$(grants)|$TOKENS" "0|||ghs_2222222_52" \
    "background $bg: a hook signalled once its grant is in place revokes the token and leaves no grant"
  rm -rf "$GRANTS" "$SANDBOX/curl.tokens"
  PATH="$HOOK_PATH" "$HOOKS/grant-write.sh" <"$SANDBOX/bg.json" >&- 2>/dev/null
  RC=$?
  while pgrep -f "$HOOKS/grant-write.sh" >/dev/null; do /bin/sleep 0.1; done
  check "$RC|$(grants)|$(cat "$SANDBOX/curl.tokens" 2>/dev/null)" "0||ghs_2222222_52" \
    "background $bg: when the rewritten command cannot be printed, the token is revoked and no grant is left"
  api 2222222 POST "$GH/app/installations/52/access_tokens" 201 \
    '{"token":"ghs_2222222_52 not!a-token","expires_at":"2099-01-01T00:00:00Z"}'
  rm -rf "$GRANTS"
  hook grant-write.sh "$EVENT_BG"
  check "$RC|$OUT|$(grants)|$TOKENS" "0|$DENIED_TOKEN||ghs_2222222_52" \
    "background $bg: when the mint command prints no token, the command is denied, and each word shaped like a token is revoked"
  installed 2222222 "$GH" acme widgets 52
done
HOOK_PATH=$SAVED_HOOK_PATH
rm -rf "$GRANTS"

# grant-write.sh does not wait for the revokes its sweep makes.
grant_for $$ slow
yq -i '.ended = true' "$GRANTS/slow"
touch "$SANDBOX/curl.hold"
started=$(date +%s)
bash_event PreToolUse '' x >"$SANDBOX/event.json"
PATH="$HOOK_PATH" "$HOOKS/grant-write.sh" <"$SANDBOX/event.json" >/dev/null 2>&1
elapsed=$(($(date +%s) - started))
while pgrep -f "$HOOKS/grant-write.sh" >/dev/null; do /bin/sleep 0.1; done
rm -f "$SANDBOX/curl.hold"
check "$((elapsed < 2))|$(grants)" "1|" "grant-write.sh returns while the revoke its sweep makes is under way, and the revoke completes"

write sdlc:pr-approver "x github.com/acme/gadgets#8 https://github.com/acme/widgets/pull/7"
check "$(yq '.repo + "#" + (.number | tostring)' "$(only_grant)")" "gadgets#8" "of two pull requests a command names, the grant is the first's"
rm -rf "$GRANTS"
write sdlc:pr-approver 'a=(x "GitHub.com/ACME/Widgets#7"); y'
check "$(yq '.host + "/" + .owner + "/" + .repo' "$(only_grant)")" "GitHub.com/ACME/Widgets" "a quoted reference in a compound command is read"
hide_keys
GH_CC_ID_GRANT=$(basename "$(only_grant)") target "ghs_2222222_52|github.com" \
  "the gh shim matches a grant's host, owner and repository ignoring case" pr view 7 --repo github.com/acme/widgets
show_keys
rm -rf "$GRANTS"

write sdlc:pr-approver "x github.com/acme/private#7"
check "$RC|$OUT|$ERR|$(grants)" "0|||" "when the mint command exits 3, no grant is written and nothing returned"
write sdlc:pr-approver "x github.com/acme/notinstalled#7"
check "$RC|$(grants)" "0|" "when the mint command fails, no grant is written"
check "$OUT" '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"gh-cc-id-app-token-mint: the App 2222222 is not installed on github.com/acme/notinstalled"}}' \
  "  and the command is denied with the mint command's stderr"
for agent in '' sdlc:pr-fixer; do
  write "$agent" "x github.com/acme/widgets#7"
  check "$RC|$OUT|$ERR|$(grants)|$CALLS" "0||||" "agent '$agent' gets no grant, and no mint command runs"
done
for command in "x #7" "x 7" "x acme/widgets#7" "x acme/widgets/#7" "x 'see github.com/acme/widgets#7 here'" \
  "x # github.com/acme/widgets#7" "x https://github.com/acme/widgets/issues/7" "x github.com/acme/widgets#07"; do
  write sdlc:pr-approver "$command"
  check "$RC|$OUT|$ERR|$(grants)|$CALLS" "0||||" "'$command' names no pull request by host, owner, repository and number"
done
unset GH_CC_ID_SESSION
write sdlc:pr-approver "x github.com/acme/widgets#7"
check "$RC|$OUT|$ERR|$(grants)|$CALLS" "0||||" "with no session environment there is no grant, and no mint command runs"
export GH_CC_ID_SESSION=s1
config "${GOOD_CONFIG/  sdlc:pr-approver: approver/  sdlc:pr-approver: approver
  sdlc:pr-fixer: contributor}"
write sdlc:pr-fixer "x github.com/acme/widgets#7"
check "$RC|$OUT|$(grants)|$CALLS" "0|||" "an agent agent-roles gives the default role gets no grant"
for text in '' 'schema-version: [1' 'schema-version: 1'; do
  config "$text"
  [ -n "$text" ] || rm -f "$CONFIG"
  write sdlc:pr-approver "x github.com/acme/widgets#7"
  check "$RC|$OUT|$ERR|$(grants)" "0|||" "with the config '$text' no grant is written and nothing printed"
  hook grant-revoke.sh "$(bash_event PostToolUse sdlc:pr-approver x)"
  check "$RC|$OUT" "0|" "with the config '$text' the revoke hook exits 0"
done
config "$GOOD_CONFIG"
for script in grant-write.sh grant-revoke.sh file-guard.sh; do
  hook "$script" 'not json'
  check "$RC|$OUT|$(grants)" "0||" "$script exits 0 and prints nothing on an event that is not JSON"
done
hook grant-write.sh 'not json'
check "$ERR" "" "  grant-write.sh prints nothing on stderr either"
TMPDIR="$SANDBOX/no-such-dir" write sdlc:pr-approver "x github.com/acme/widgets#7"
check "$RC|$OUT|$ERR|$(grants)" "0|||" "with an unusable TMPDIR grant-write.sh writes no grant, blocks nothing and prints nothing"
rm -rf "$GRANTS"

# The hooks are registered where they must run.
for pair in 'PreToolUse Bash grant-write.sh' 'PreToolUse Read|Edit|Write|Grep|NotebookEdit file-guard.sh' \
  'PostToolUse Bash grant-revoke.sh' 'PostToolUseFailure Bash grant-revoke.sh' 'SubagentStop  grant-revoke.sh' \
  'SessionEnd  grant-revoke.sh'; do
  read -r event matcher script <<<"$pair"
  [ -n "$script" ] || {
    script=$matcher
    matcher=
  }
  check "$(E=$event M=$matcher yq -p=json -o=yaml '[.hooks[strenv(E)][] | select((.matcher // "") == strenv(M)) | .hooks[].command | sub(".*/hooks/", "") | sub("\"$", "")] | join(" ")' \
    "$HOOKS/hooks.json")" "$script" "$script is registered on $event${matcher:+ for $matcher}"
done

# --- file-guard.sh --------------------------------------------------------------
# guard <tool> <path field> <path> [<cwd>] -- run file-guard.sh on a call.
guard() {
  hook file-guard.sh "$(T=$1 F=$2 P=$3 C=${4-/} yq -n -o=json -I=0 \
    '{"hook_event_name": "PreToolUse", "tool_name": strenv(T), "tool_input": {}, "cwd": strenv(C)}
      | with(select(strenv(F) != ""); .tool_input[strenv(F)] = strenv(P))')"
}
# denied -- print `denied` when OUT holds a deny decision, else OUT itself.
denied() {
  case "$OUT" in
    *'"permissionDecision":"deny"'*) echo denied ;;
    *) echo "$OUT" ;;
  esac
}
mkdir -p "$GRANTS" "$SANDBOX/links"
ln -sf "$CONFIG_DIR/acme-approver.pem" "$SANDBOX/links/key"
ln -sfn "$CONFIG_DIR" "$SANDBOX/links/dir"
ln -sfn "$GRANTS" "$SANDBOX/links/grants"
for tool in Read Edit Write NotebookEdit Grep; do
  field=file_path
  [ "$tool" != NotebookEdit ] || field=notebook_path
  [ "$tool" != Grep ] || field=path
  for path in "$CONFIG_DIR/acme-approver.pem" "$SANDBOX/links/key" "$SANDBOX/links/dir/ent-approver.pem" \
    "$SANDBOX/links/dir/../gh-cc-id/acme-approver.pem" "$GRANTS" "$GRANTS/g1" "$SANDBOX/links/grants/new"; do
    guard "$tool" "$field" "$path"
    check "$RC|$(denied)" "0|denied" "$tool on $path is denied"
  done
  guard "$tool" "$field" "$CONFIG_DIR/acme-contributor.pem"
  check "$RC|$OUT|$ERR" "0||" "$tool on the default role's key prints nothing"
done
guard Read file_path links/key "$SANDBOX"
check "$(denied)" denied "a relative path is read against the call's working directory"
# A relative working directory is read against the hook's own: REL_UP climbs
# from there to /, with one .. per component of its resolved path.
REL_UP=''
UP=$(pwd -P)
while [ "$UP" != / ]; do
  UP=$(dirname "$UP")
  REL_UP=$REL_UP../
done
guard Read file_path links/key "$REL_UP${SANDBOX#/}"
check "$RC|$(denied)" "0|denied" "a relative working directory is read against the hook's own"
guard Grep '' '' "$REL_UP${CONFIG_DIR#/}"
check "$RC|$(denied)" "0|denied" "  and Grep with no path there is denied"
guard Read file_path x no-such-dir
check "$RC|$OUT|$ERR" "0||" "  and a call it allows ends, printing nothing"
# On a case-insensitive file system, such as macOS's APFS by default, another
# spelling of a protected path names the same file.
UPPER_KEY=$(printf '%s' "$CONFIG_DIR/acme-approver.pem" | tr '[:lower:]' '[:upper:]')
if [ -e "$UPPER_KEY" ]; then
  LOWER_SANDBOX=$(printf '%s' "$SANDBOX" | tr '[:upper:]' '[:lower:]')
  for path in "$UPPER_KEY" "$CONFIG_DIR/ACME-Approver.pem" "$(printf '%s' "$GRANTS" | tr '[:lower:]' '[:upper:]')/g1"; do
    guard Read file_path "$path"
    check "$(denied)" denied "Read on $path, another spelling of a protected path, is denied"
  done
  guard Grep path "$LOWER_SANDBOX/CONFIG"
  check "$(denied)" denied "Grep on another spelling of a directory holding a protected key is denied"
else
  echo "SKIP  another spelling of a protected path (the sandbox's file system is case-sensitive)"
fi
for path in "$CONFIG_DIR" "$SANDBOX/links/dir" "$STATE" "$SANDBOX"; do
  guard Grep path "$path"
  check "$(denied)" denied "Grep on $path, which holds a protected key or the grants directory, is denied"
done
guard Grep '' '' "$CONFIG_DIR"
check "$(denied)" denied "Grep with no path searches the working directory, and is denied there"
# Every spelling of /, the directory above every protected path, is denied.
ln -sfn / "$SANDBOX/links/root"
# ROOT_UP climbs from the sandbox with one .. more than the sandbox's
# resolved path is deep, since a .. at / stays there.
UP=$(cd "$SANDBOX" && pwd -P)
ROOT_UP=$SANDBOX/..
while [ "$UP" != / ]; do
  UP=$(dirname "$UP")
  ROOT_UP=$ROOT_UP/..
done
for path in / // /// /. /./ /.. /../.. /a/.. //a//..// "$ROOT_UP" "$SANDBOX/links/root" "$SANDBOX/links/root/"; do
  guard Grep path "$path"
  check "$(denied)" denied "Grep on $path, which is /, is denied"
done
for path in . ./ .. '' links/root; do
  cwd=/
  [ "$path" != links/root ] || cwd=$SANDBOX
  guard Grep path "$path" "$cwd"
  check "$(denied)" denied "Grep on '$path' from $cwd, which is /, is denied"
done
guard Grep '' '' /
check "$(denied)" denied "Grep with no path from the working directory / is denied"
for path in "$CONFIG_DIR/" "$CONFIG_DIR//" "${CONFIG_DIR%/*}//${CONFIG_DIR##*/}"; do
  guard Grep path "$path"
  check "$(denied)" denied "Grep on $path, a spelling of a directory holding a protected key, is denied"
done
guard Read file_path "$CONFIG_DIR//acme-approver.pem"
check "$(denied)" denied "Read on a protected key spelled with an empty component is denied"
guard Grep path "$SANDBOX/real"
check "$RC|$OUT|$ERR" "0||" "Grep elsewhere prints nothing"
guard Read file_path "$SANDBOX"
check "$RC|$OUT|$ERR" "0||" "Read of a directory holding a key prints nothing"
guard Bash file_path "$CONFIG_DIR/acme-approver.pem"
check "$RC|$OUT|$ERR" "0||" "another tool prints nothing"
rm -rf "$GRANTS"
unset GH_CC_ID_REAL_GH GH_CC_ID_SESSION
fresh

# --- github-ref beside the plugin ---------------------------------------------
# find_ref <plugin-root> -- run find_github_ref from $SANDBOX/proj with no
# github-ref on PATH; print the directory it appended, or `none`.
find_ref() {
  (
    cd "$SANDBOX/proj" || exit 1
    PROG='gh-cc-id test'
    # shellcheck source=../lib/gh-cc-id-common.sh
    . "$TEST_DIR/../lib/gh-cc-id-common.sh"
    PATH=$YQ_DIR:$SANDBOX/real:$SANDBOX/bin:/usr/bin:/bin
    before=$PATH
    if find_github_ref "$1"; then printf '%s\n' "${PATH#"$before":}"; else echo none; fi
  )
}
YQ_DIR=$(dirname "$(command -v yq)")
PCACHE="$SANDBOX/claude/plugins/cache/mkt"
mkdir -p "$SANDBOX/proj/sub" "$PCACHE/gh-cc-id/0.4.0"
for v in 0.1.0 0.2.0 0.10.0; do
  mkdir -p "$PCACHE/github-tools/$v/bin"
  printf '#!/bin/sh\n' >"$PCACHE/github-tools/$v/bin/github-ref"
  chmod +x "$PCACHE/github-tools/$v/bin/github-ref"
done
P="$SANDBOX/proj" yq eval -n -o=json '{"plugins": {"github-tools@mkt": [
    {"scope": "user", "version": "0.2.0"},
    {"scope": "project", "projectPath": strenv(P) + "/other", "version": "0.10.0"}]}}' \
  >"$SANDBOX/claude/plugins/installed_plugins.json"
check "$(find_ref "$PCACHE/gh-cc-id/0.4.0")" "$PCACHE/gh-cc-id/0.4.0/../../github-tools/0.2.0/bin" \
  "with several versions cached, the user-scope one installed_plugins.json records is taken"
P="$SANDBOX/proj" yq eval -n -o=json '{"plugins": {"github-tools@mkt": [
    {"scope": "user", "version": "0.2.0"},
    {"scope": "project", "projectPath": strenv(P), "version": "0.10.0"}]}}' \
  >"$SANDBOX/claude/plugins/installed_plugins.json"
check "$(find_ref "$PCACHE/gh-cc-id/0.4.0")" "$PCACHE/gh-cc-id/0.4.0/../../github-tools/0.10.0/bin" \
  "a project-scope entry for the working directory beats the user-scope one"
rm -f "$SANDBOX/claude/plugins/installed_plugins.json"
check "$(find_ref "$PCACHE/gh-cc-id/0.4.0")" none "with no record of the installed version, no cached version is taken"

# This plugin as an override: the set's github-tools first, else the
# installed one, under CLAUDE_CONFIG_DIR or ~/.claude when it is unset.
REF_SET="$SANDBOX/refset"
REF_HOME="$SANDBOX/refhome"
mkdir -p "$REF_SET/gh-cc-id"
printf 'source: x\n' >"$REF_SET/gh-cc-id/.cr-plugin-override.yml"
for dir in "$REF_HOME/.claude" "$REF_HOME/.claude.work"; do
  mkdir -p "$dir/plugins/cache/thevoskamps/github-tools/0.2.0/bin"
  cp "$PCACHE/github-tools/0.2.0/bin/github-ref" "$dir/plugins/cache/thevoskamps/github-tools/0.2.0/bin/"
  yq eval -n -o=json '{"plugins": {"github-tools@thevoskamps": [{"scope": "user", "version": "0.2.0"}]}}' \
    >"$dir/plugins/installed_plugins.json"
done
check "$(HOME=$REF_HOME find_ref "$REF_SET/gh-cc-id")" \
  "$REF_HOME/.claude/plugins/cache/thevoskamps/github-tools/0.2.0/bin" \
  "an override whose set holds no github-tools takes the installed one under ~/.claude"
check "$(HOME=$REF_HOME CLAUDE_CONFIG_DIR=$REF_HOME/.claude.work find_ref "$REF_SET/gh-cc-id")" \
  "$REF_HOME/.claude.work/plugins/cache/thevoskamps/github-tools/0.2.0/bin" \
  "  and under CLAUDE_CONFIG_DIR when that is set"
mkdir -p "$REF_SET/github-tools/bin"
check "$(HOME=$REF_HOME find_ref "$REF_SET/gh-cc-id")" none \
  "an override whose set's github-tools holds no github-ref does not take the installed one"
cp "$PCACHE/github-tools/0.2.0/bin/github-ref" "$REF_SET/github-tools/bin/"
check "$(HOME=$REF_HOME find_ref "$REF_SET/gh-cc-id")" "$REF_SET/gh-cc-id/../github-tools/bin" \
  "an override takes the github-tools of its set ahead of the installed one"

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
