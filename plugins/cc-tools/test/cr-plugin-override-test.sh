#!/usr/bin/env bash
#
# cr-plugin-override-test.sh -- drive plugins/cc-tools/bin/cr-plugin-override
# under the bash 3.2 macOS ships, with HOME and XDG_STATE_HOME in a sandbox
# and a stub gh, a stub security and a stub sleep first on PATH. GitHub's
# repositories are bare repositories in the sandbox, reached through an
# insteadOf the stub git adds to each fetch. Covers the prerequisites, the
# arguments, the account and its token, every source form, the plugins a
# source touches, the git config and the login a fetch runs on, the conflicts,
# the marker, the retries, the cache, the symlinked folders, and clear, list
# and prune.
#
# Needs git, jq and mikefarah yq v4+ on PATH, /usr/bin/perl, and
# plugins/github-tools/bin/github-ref in the same checkout. Reaches no
# network but a server of its own on 127.0.0.1.
#
# Usage: cr-plugin-override-test.sh    (exit 0 when every case passes)

set -uo pipefail

TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TOOL="$TEST_DIR/../bin/cr-plugin-override"
GITHUB_TOOLS_BIN="$(cd "$TEST_DIR/../../github-tools/bin" && pwd)"
SANDBOX="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/cr-plugin-override-test.XXXXXX")" && pwd -P)"
SERVER=
trap '[ -z "$SERVER" ] || kill "$SERVER"; rm -rf "$SANDBOX"' EXIT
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

# check_contains <actual> <substring> <label> -- passes when the actual text
# contains the substring.
check_contains() {
  case "$1" in
    *"$2"*) echo "PASS  $3" ;;
    *)
      echo "FAIL  $3"
      echo "      expected to contain: $2"
      echo "      actual:              $1"
      FAILURES=$((FAILURES + 1))
      ;;
  esac
}

export HOME="$SANDBOX/home"
export XDG_STATE_HOME="$SANDBOX/state"
unset CLAUDE_CONFIG_DIR GH_TOKEN GITHUB_TOKEN GIT_CONFIG_GLOBAL GIT_CONFIG_COUNT GIT_CONFIG_PARAMETERS GIT_CONFIG_NOSYSTEM
export GIT_CONFIG_SYSTEM="$SANDBOX/system.gitconfig"
export GIT_CEILING_DIRECTORIES="$SANDBOX"
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
mkdir -p "$HOME/.claude.work" "$SANDBOX/bin"
SETS="$XDG_STATE_HOME/cc-tools/plugin-overrides"
CACHES="$XDG_STATE_HOME/cc-tools/plugin-overrides-cache"

# The stub gh logs each call to $SANDBOX/gh.calls and GH_TOKEN and
# GITHUB_TOKEN, `unset` when they are, to $SANDBOX/gh.tokens. While
# $SANDBOX/gh.fails holds a positive number it counts that down and fails.
# `repo view <url>` prints the URL, without .git, with the owner and
# repository spelled Acme/Widgets as GitHub spells them. `api graphql`
# answers from $SANDBOX/gh/<number>.json, or for a query of no number with
# the default branch main; a number with no file fails as gh does.
# `auth git-credential get` prints $HOME/gh-login, or fails when that file is
# absent, as gh does with no login.
cat >"$SANDBOX/bin/gh" <<EOF
#!/bin/bash
printf '%s\n' "\${*//\$'\n'/ }" >>"$SANDBOX/gh.calls"
echo "\${GH_TOKEN-unset} \${GITHUB_TOKEN-unset}" >>"$SANDBOX/gh.tokens"
left=\$(cat "$SANDBOX/gh.fails" 2>/dev/null || echo 0)
if [ "\$left" -gt 0 ]; then
  echo \$((left - 1)) >"$SANDBOX/gh.fails"
  echo "stub gh: failure \$left" >&2
  exit 1
fi
case "\$1 \$2" in
  "repo view")
    u=\${3%.git}
    case "\$u" in
      https://github.com/[Aa]cme/[Ww]idgets) echo https://github.com/Acme/Widgets ;;
      *) echo "\$u" ;;
    esac
    ;;
  "api graphql")
    number=
    for a in "\$@"; do case "\$a" in number=*) number=\${a#number=} ;; esac done
    if [ -z "\$number" ]; then
      echo '{"data": {"repository": {"defaultBranchRef": {"name": "main"}}}}'
    elif [ -f "$SANDBOX/gh/\$number.json" ]; then
      cat "$SANDBOX/gh/\$number.json"
    else
      echo "gh: Could not resolve to an issue or pull request with the number of \$number." >&2
      exit 1
    fi
    ;;
  "auth git-credential") [ "\$3" != get ] || cat "\$HOME/gh-login" 2>/dev/null ;;
esac
EOF
# The stub security logs its call and prints $SANDBOX/security.token.
cat >"$SANDBOX/bin/security" <<EOF
#!/bin/sh
printf '%s\n' "\$*" >>"$SANDBOX/security.calls"
cat "$SANDBOX/security.token" 2>/dev/null
EOF
# The stub sleep logs the seconds asked for.
cat >"$SANDBOX/bin/sleep" <<EOF
#!/bin/sh
printf '%s\n' "\$1" >>"$SANDBOX/sleeps"
EOF
# The git on PATH logs each fetch's GIT_TERMINAL_PROMPT and GIT_ASKPASS,
# `unset` when they are, and arguments to $SANDBOX/fetches, and the config its
# environment gives it to $SANDBOX/fetch-config. It runs the real git, a fetch
# with $SANDBOX/github.gitconfig included, which sends GitHub's URLs to the
# sandbox.
GIT="$(command -v git)"
cat >"$SANDBOX/bin/git" <<EOF
#!/bin/sh
case " \$* " in
  *' fetch '*)
    printf 'prompt=%s askpass=%s %s\n' "\${GIT_TERMINAL_PROMPT-unset}" "\${GIT_ASKPASS-unset}" "\$*" >>"$SANDBOX/fetches"
    (cd "$SANDBOX" && "$GIT" config --list) >"$SANDBOX/fetch-config"
    exec "$GIT" -c include.path="$SANDBOX/github.gitconfig" "\$@"
    ;;
esac
exec "$GIT" "\$@"
EOF
chmod +x "$SANDBOX"/bin/*

# --- the repositories -------------------------------------------------------
# upstream is github.com/Acme/Widgets, with plugins alpha, beta, whose
# folder is beta-dir, and gone on main; the checkout is a clone of it.
UP="$SANDBOX/upstream.git"
SEED="$SANDBOX/seed"
git init -q --bare "$UP"
git init -q "$SEED"
git -C "$SEED" checkout -q -b main

# plugin <folder> <name> -- write a plugin's manifest and a file in SEED.
plugin() {
  mkdir -p "$SEED/$1/.claude-plugin" "$SEED/$1/bin"
  printf '{"name": "%s"}\n' "$2" >"$SEED/$1/.claude-plugin/plugin.json"
  echo one >"$SEED/$1/bin/tool"
  chmod +x "$SEED/$1/bin/tool"
}

# commit <message> -- commit everything in SEED and print the commit.
commit() {
  git -C "$SEED" add -A
  git -C "$SEED" commit -q -m "$1"
  git -C "$SEED" rev-parse HEAD
}

# branch <name> [<start>] -- start a branch in SEED at main, or at <start>.
branch() {
  git -C "$SEED" checkout -q -b "$1" "${2:-main}"
}

plugin plugins/alpha alpha
plugin plugins/beta-dir beta
plugin plugins/gone gone
echo readme >"$SEED/README.md"
commit base >/dev/null

# 1: alpha, with files git archive or a plain checkout would treat apart.
branch pr1
echo two >"$SEED/plugins/alpha/bin/tool"
echo 'secret export-ignore' >"$SEED/plugins/alpha/.gitattributes"
echo kept >"$SEED/plugins/alpha/secret"
ln -s bin/tool "$SEED/plugins/alpha/link"
echo readme2 >"$SEED/README.md"
C1=$(commit pr1)
# 2: beta, one deep file, and the deletion of gone.
branch pr2
mkdir -p "$SEED/plugins/beta-dir/a/b"
echo deep >"$SEED/plugins/beta-dir/a/b/c"
git -C "$SEED" rm -rq plugins/gone
C2=$(commit pr2)
# 3: no plugin.
branch pr3
echo readme3 >"$SEED/README.md"
commit pr3 >/dev/null
# 4: alpha again, from a base branch that itself changed beta.
branch base4
echo base4 >"$SEED/plugins/beta-dir/base4"
commit base4 >/dev/null
branch pr4 base4
echo four >"$SEED/plugins/alpha/bin/tool"
C4=$(commit pr4)
# 5: a plugin whose name cannot be a folder's.
branch pr5
plugin plugins/evil ../evil
commit pr5 >/dev/null
# 6: two plugins of one name.
branch pr6
plugin plugins/twin-a twin
plugin plugins/twin-b twin
commit pr6 >/dev/null
# A branch and a tag, pushed, with a plugin nested in alpha's folder.
branch feature/x
plugin plugins/alpha/nested nested
CX=$(commit feature)
git -C "$SEED" tag -a v1 -m v1 feature/x
git -C "$SEED" checkout -q main
echo main2 >"$SEED/README.md"
commit main2 >/dev/null

git -C "$SEED" push -q "$UP" main base4 feature/x v1 pr1:refs/pull/1/head pr2:refs/pull/2/head pr3:refs/pull/3/head \
  pr4:refs/pull/4/head pr5:refs/pull/5/head pr6:refs/pull/6/head

# The URL is Acme/Widgets whatever spelling the source has, so that only
# the repository GitHub returns is ever fetched from. Any other github.com
# URL leads nowhere, so no case reaches the network.
git config --file "$SANDBOX/github.gitconfig" url."$UP".insteadOf https://github.com/Acme/Widgets.git
git config --file "$SANDBOX/github.gitconfig" url."$SANDBOX/nowhere/".insteadOf https://github.com/

CHECKOUT="$SANDBOX/checkout"

# The user's and the system's git config send every fetch of the script's,
# from GitHub and from the checkout, to a repository that is not there, by a
# rule as long as the whole URL or path and by a shorter one, and give it
# another login.
git config --global url."$SANDBOX/wrong/".insteadOf https://github.com/
git config --global url."$SANDBOX/wrong.git".insteadOf https://github.com/Acme/Widgets.git
git config --global --add url."$SANDBOX/wrong.git".insteadOf "$CHECKOUT/.git"
git config --global remote.https://github.com/Acme/Widgets.git.url "$SANDBOX/wrong.git"
git config --global credential.helper '!echo wrong'
git config --global credential.https://github.com.username wrong
git config --global core.askPass "$SANDBOX/wrong-askpass"
git config --global http.extraHeader 'Authorization: wrong'
git config --global http.https://github.com/Acme/Widgets.git.extraHeader 'Authorization: wrong'
git config --global http.cookieFile "$SANDBOX/wrong-cookies"
git config --global protocol.version 0
git config --file "$GIT_CONFIG_SYSTEM" url."$SANDBOX/wrong-system.git".insteadOf https://github.com/Acme/Widgets.git
git config --file "$GIT_CONFIG_SYSTEM" --add url."$SANDBOX/wrong-system.git".insteadOf "$CHECKOUT/.git"
# These a fetch may need to reach its host, so they stay in force.
git config --global http.lowSpeedTime 99
git config --global http.https://github.com.sslCAInfo "$SANDBOX/ca \"1\".pem"
git config --global http.https://github.com.sslCert ':(optional)~/cert.pem'
git config --global http.https://github.com.sslKey \~/key.pem
git config --global safe.directory '*'

# Through file://, since a clone by path takes every object, reachable or not.
git clone -q "file://$UP" "$CHECKOUT"
git -C "$CHECKOUT" remote set-url origin git@github.com:acme/widgets.git
git -C "$CHECKOUT" branch -q feature/x origin/feature/x
git -C "$CHECKOUT" branch -q 77 origin/feature/x

# pr_json <number> <state> [<base>] [<head>] [<host/owner/repo>] -- the
# answer about a pull request, for add and prune alike.
mkdir -p "$SANDBOX/gh"
pr_json() {
  jq -n --argjson n "$1" --arg s "$2" --arg b "${3:-main}" --arg h "${4-}" --arg r "${5:-github.com/Acme/Widgets}" '
    {data: {repository: {defaultBranchRef: {name: "main"},
      issueOrPullRequest: {__typename: "PullRequest", number: $n, state: $s, baseRefName: $b, repository: {url: "https://\($r)"}},
      pullRequest: {state: $s, baseRefName: $b, headRefOid: $h}}}}' >"$SANDBOX/gh/$1.json"
}
# issue_json <issue> [<pr> <state>]… -- the answer about an issue those pull
# requests close.
issue_json() {
  local n=$1 nodes='[]'
  shift
  while [ "$#" -gt 0 ]; do
    nodes=$(jq -n --argjson a "$nodes" --argjson n "$1" --arg s "$2" \
      '$a + [{number: $n, state: $s, baseRefName: "main", repository: {url: "https://github.com/Acme/Widgets"}}]')
    shift 2
  done
  jq -n --argjson nodes "$nodes" '{data: {repository: {issueOrPullRequest:
    {__typename: "Issue", closedByPullRequestsReferences: {nodes: $nodes}}}}}' >"$SANDBOX/gh/$n.json"
}
pr_json 1 OPEN main "$C1"
pr_json 2 OPEN main "$C2"
pr_json 3 OPEN
pr_json 4 OPEN base4 "$C4"
pr_json 5 OPEN
pr_json 6 OPEN
pr_json 9 OPEN
issue_json 21 1 OPEN 3 CLOSED
issue_json 22 1 OPEN
issue_json 23
issue_json 24 1 MERGED
issue_json 25 1 OPEN 2 OPEN

# tool [--dir <dir>] <argument>… -- run the script from <dir>, the checkout
# by default; leaves OUT, ERR, RC, SLEEPS (the waits, on one line) and
# TOKENS (gh's distinct token environments).
tool() {
  local dir=$CHECKOUT
  if [ "${1-}" = --dir ]; then
    dir=$2
    shift 2
  fi
  rm -f "$SANDBOX/sleeps" "$SANDBOX/gh.calls" "$SANDBOX/gh.tokens" "$SANDBOX/security.calls" "$SANDBOX/fetches"
  OUT=$(cd "$dir" && PATH="$SANDBOX/bin:$GITHUB_TOOLS_BIN:$PATH" /bin/bash "$TOOL" "$@" 2>"$SANDBOX/stderr")
  RC=$?
  ERR=$(cat "$SANDBOX/stderr")
  SLEEPS=$(tr '\n' ' ' 2>/dev/null <"$SANDBOX/sleeps")
  TOKENS=$(sort -u "$SANDBOX/gh.tokens" 2>/dev/null)
}

# fresh -- remove every override set and cache.
fresh() {
  rm -rf "$XDG_STATE_HOME"
}

# plugins [<account>] -- the names in the account's set, on one line, hidden
# ones included.
plugins() {
  find "$SETS/${1:-default}/" -mindepth 1 -maxdepth 1 2>/dev/null | sed 's|.*/||' | sort | tr '\n' ' '
}

# marker <plugin> <key> [<account>] -- a key of the plugin's marker.
marker() {
  yq ".$2" "$SETS/${3:-default}/$1/.cr-plugin-override.yml"
}

# snapshot -- every path under the sets, with each file's hash.
snapshot() {
  find "$SETS" -print 2>/dev/null | sort
  find "$SETS" -type f -print0 2>/dev/null | sort -z | xargs -0 cksum
}

# refuses <status> <message> <argument>… -- that status, the message in
# stderr, and no change to any set.
refuses() {
  local want=$1 message=$2 before
  shift 2
  before=$(snapshot)
  tool "$@"
  check "$RC" "$want" "\`$*\`: exit $want"
  check_contains "$ERR" "$message" "\`$*\`: stderr says why"
  check "$(snapshot)" "$before" "\`$*\`: no override changed"
}

check "$([ -x "$TOOL" ] && echo yes)" "yes" "bin/cr-plugin-override is executable"

# --- prerequisites ----------------------------------------------------------
mkdir "$SANDBOX/nothing"
for args in "" list "add 1" bogus; do
  read -ra words <<<"$args"
  ERR=$(env -u HOME PATH="$SANDBOX/nothing" /bin/bash "$TOOL" ${words[@]+"${words[@]}"} 2>&1)
  check "$?:$ERR" "1:cr-plugin-override: cannot start: HOME is not set; git is not on PATH; gh is not on PATH; jq is not on PATH; yq is not on PATH; security is not on PATH; github-ref is not on PATH; cat is not on PATH; mkdir is not on PATH; mktemp is not on PATH; mv is not on PATH; rm is not on PATH; sleep is not on PATH; tr is not on PATH" \
    "no HOME and no tool, arguments '$args': every one named"
done
mkdir "$SANDBOX/yq-v3"
printf '#!/bin/sh\necho "yq (https://github.com/mikefarah/yq/) version 3.4.1"\n' >"$SANDBOX/yq-v3/yq"
chmod +x "$SANDBOX/yq-v3/yq"
ERR=$(PATH="$SANDBOX/yq-v3:$SANDBOX/bin:$GITHUB_TOOLS_BIN:$PATH" /bin/bash "$TOOL" list 2>&1)
check_contains "$ERR" "cannot start: yq is not mikefarah yq v4 or higher: yq (https" "yq v3: refused"

# --- usage ------------------------------------------------------------------
refuses 2 "no subcommand was given"
refuses 2 "\`bogus\` is not a subcommand" bogus
refuses 2 "add needs at least one source" add
refuses 2 "\`--force\` is not an option" add --force 1
refuses 2 "only add takes --replace" clear --replace
refuses 2 "list takes no argument" list x
refuses 2 "prune takes no argument" prune x
refuses 2 "--as needs an account name" list --as
refuses 2 "--as is given twice" --as work list --as work
for bad in default backup a.b a/b '' é; do
  refuses 2 "--as: '$bad' is not a valid account name" --as "$bad" list
done
refuses 1 "--as: no account directory $HOME/.claude.nobody" --as nobody list

# --- the account ------------------------------------------------------------
fresh
tool add 1
check "$RC:$(plugins)" "0:alpha " "no CLAUDE_CONFIG_DIR: default's set"
CLAUDE_CONFIG_DIR="$HOME/.claude.work" tool add 2
check "$RC:$(plugins work):$(plugins)" "0:beta :alpha " "CLAUDE_CONFIG_DIR names an account: its set"
CLAUDE_CONFIG_DIR="$HOME/.claude.other" tool --as work list
check "$RC:${OUT%%$'\t'*}" "0:beta" "--as over CLAUDE_CONFIG_DIR: the named account's set"
tool list --as work
check "$RC:${OUT%%$'\t'*}" "0:beta" "--as after the subcommand"
for bad in "$HOME/.claude" "$HOME/.claude.default" "$HOME/.claude.backup" "$HOME/.claude.work/" /elsewhere ''; do
  CLAUDE_CONFIG_DIR="$bad" refuses 1 "CLAUDE_CONFIG_DIR is '$bad'" list
done

# The token: a keychain's, the machine's login with none, the environment
# without --as.
check "$TOKENS" "" "list: no gh call"
GH_TOKEN=inherited GITHUB_TOKEN=inherited2 tool --as work prune
check "$RC:$TOKENS:$([ -e "$SANDBOX/security.calls" ] && echo asked)" "0:unset unset:" "--as, no keychain: gh runs with no inherited token"
mkdir "$HOME/.claude.work/gh"
: >"$HOME/.claude.work/gh/work.keychain-db"
echo stored >"$SANDBOX/security.token"
GH_TOKEN=inherited GITHUB_TOKEN=inherited2 tool --as work prune
check "$RC:$TOKENS:$(cat "$SANDBOX/security.calls")" \
  "0:stored inherited2:find-generic-password -s cr-gh:github.com -a work -w $HOME/.claude.work/gh/work.keychain-db" \
  "--as, a keychain: gh runs on its token"
: >"$SANDBOX/security.token"
refuses 1 "--as: no gh token for work in $HOME/.claude.work/gh/work.keychain-db; log in with: cr-account-links gh-login work" --as work prune
rm -r "$HOME/.claude.work/gh"
GH_TOKEN=session tool prune
check "$RC:$TOKENS" "0:session unset" "no --as: gh runs on the environment's token"

# --- add: the item forms and the marker -------------------------------------
for form in 1 '#1' 'widgets#1' 'acme/widgets#1' 'github.com/ACME/widgets#1' https://github.com/acme/WIDGETS/pull/1; do
  fresh
  tool add "$form"
  check "$RC:$ERR:$OUT" "0::alpha  from $form  at $C1" "add $form: says what it wrote"
  check "$(marker alpha source)|$(marker alpha kind)|$(marker alpha repository)|$(marker alpha commit)|$(marker alpha ref)" \
    "$form|pr|github.com/Acme/Widgets|$C1|refs/pull/1/head" "add $form: the marker"
done
check "$(yq '.source | tag' "$SETS/default/alpha/.cr-plugin-override.yml")" '!!str' "the marker's source is a string"
check "$(yq 'keys | join(" ")' "$SETS/default/alpha/.cr-plugin-override.yml")" "source kind repository commit ref" "the marker's keys"
check "$(find "$CACHES" -name '*.git' -prune)" "$CACHES/default/github.com/Acme/Widgets.git" "the cache is per account and repository"
tool list
check "$RC:$OUT" "0:alpha	https://github.com/acme/WIDGETS/pull/1	pr	github.com/Acme/Widgets	$C1" "list: one line of five fields"

# The plugin's whole tree at the commit.
git -C "$SEED" ls-tree -r "$C1:plugins/alpha" >"$SANDBOX/want"
git init -q "$SANDBOX/tree"
cp -R "$SETS/default/alpha/." "$SANDBOX/tree/"
rm "$SANDBOX/tree/.cr-plugin-override.yml"
git -C "$SANDBOX/tree" add -A
check "$(git -C "$SANDBOX/tree" ls-tree -r "$(git -C "$SANDBOX/tree" write-tree)")" "$(cat "$SANDBOX/want")" \
  "the override is the plugin's complete tree: an export-ignored file, a link and modes included"

# Fetches: as gh's user, without a prompt, from the URL GitHub returned.
tool add 1
check "$(grep -c '' "$SANDBOX/fetches"):$(grep -c "^prompt=0 askpass= .* -c credential.helper= -c credential.helper=!HOME=\"\$GH_HOME\" gh auth git-credential .* https://github.com/Acme/Widgets.git " "$SANDBOX/fetches")" \
  "2:2" "every fetch goes through gh's credential helper alone"
# fetch_settings -- the settings the last fetch ran on, sorted.
fetch_settings() {
  sort "$SANDBOX/fetch-config"
}
REACH="http.https://github.com.sslcainfo=$SANDBOX/ca \"1\".pem
http.https://github.com.sslcert=:(optional)$HOME/cert.pem
http.https://github.com.sslkey=$HOME/key.pem
http.lowspeedtime=99
safe.directory=*"
check "$(fetch_settings)" "$REACH" "a fetch from GitHub runs on the settings that reach its host, and no other"
fresh
GIT_CONFIG_COUNT=2 GIT_CONFIG_KEY_0=url."$SANDBOX/wrong.git".insteadOf GIT_CONFIG_VALUE_0=https://github.com/Acme/Widgets.git \
  GIT_CONFIG_KEY_1=http.proxy GIT_CONFIG_VALUE_1=http://proxy.example tool add 1
check "$RC:$(plugins):$(fetch_settings)" "0:alpha :http.https://github.com.sslcainfo=$SANDBOX/ca \"1\".pem
http.https://github.com.sslcert=:(optional)$HOME/cert.pem
http.https://github.com.sslkey=$HOME/key.pem
http.lowspeedtime=99
http.proxy=http://proxy.example
safe.directory=*" "the config in the environment is filtered the same"
mkdir "$SANDBOX/template"
git config --file "$SANDBOX/template/config" url."$SANDBOX/wrong.git".insteadOf https://github.com/Acme/Widgets.git
fresh
GIT_TEMPLATE_DIR="$SANDBOX/template" tool add 1
check "$RC:$(plugins)" "0:alpha " "the user's repository template gives the cache no config"

# The login a fetch sends, with an entry for the host in ~/.netrc. The server
# answers every request 401, logging the login it came with, or `none`, to
# $SANDBOX/logins.
/usr/bin/perl -MIO::Socket::INET -MMIME::Base64 -e '
  my ($port, $log) = @ARGV;
  my $s = IO::Socket::INET->new(LocalAddr => "127.0.0.1", LocalPort => 0, Listen => 5) or die "listen: $!";
  open(my $p, ">", "$port.new") or die "$port.new: $!";
  print $p $s->sockport;
  close $p;
  rename "$port.new", $port;
  while (my $c = $s->accept) {
    my $login = "none";
    while (my $line = <$c>) {
      $login = decode_base64($1) if $line =~ /^Authorization: Basic (\S+)/i;
      last if $line =~ /^\r?\n$/;
    }
    open(my $l, ">>", $log) or die "$log: $!";
    print $l "$login\n";
    close $l;
    print $c "HTTP/1.1 401 Unauthorized\r\nWWW-Authenticate: Basic realm=\"x\"\r\nContent-Length: 0\r\nConnection: close\r\n\r\n";
    close $c;
  }' "$SANDBOX/port" "$SANDBOX/logins" &
SERVER=$!
while [ ! -e "$SANDBOX/port" ] && kill -0 "$SERVER" 2>/dev/null; do /bin/sleep 0.1; done
SERVER_URL="http://127.0.0.1:$(cat "$SANDBOX/port")/widgets.git"
printf 'machine 127.0.0.1 login netrc password wrong\n' >"$HOME/.netrc"
git config --file "$SANDBOX/github.gitconfig" --rename-section url."$UP" url."$SERVER_URL"
# logins <source> -- the distinct logins the fetches of adding it sent.
logins() {
  fresh
  rm -f "$SANDBOX/logins"
  no_proxy=127.0.0.1 tool add "$1"
  sort -u "$SANDBOX/logins" | tr '\n' ' '
}
for form in 1 feature/x; do
  check "$(logins "$form")" "none " "add $form, gh with no login: the one in ~/.netrc is not sent"
done
printf 'username=gh-user\npassword=gh-token\n' >"$HOME/gh-login"
for form in 1 feature/x; do
  check "$(logins "$form")" "gh-user:gh-token none " "add $form, gh with a login: no other is sent"
done
rm "$HOME/.netrc" "$HOME/gh-login"
git config --file "$SANDBOX/github.gitconfig" --rename-section url."$SERVER_URL" url."$UP"
kill "$SERVER"
wait "$SERVER" 2>/dev/null
SERVER=

# Issues.
for form in 21 '#21' https://github.com/acme/widgets/issues/21; do
  fresh
  tool add "$form"
  check "$RC:$(marker alpha source)|$(marker alpha kind)|$(marker alpha ref)" "0:$form|pr|refs/pull/1/head" \
    "add $form: an issue stands for its one open pull request"
done
tool add 21 22 '#1' acme/widgets#1
check "$RC:$(plugins):$(marker alpha source)" "0:alpha :21" "two issues and two spellings of one pull request are one source"
refuses 1 "\`23\` is an issue, and 0 open pull requests close it rather than one; pull requests closing it: none" add 23
refuses 1 "0 open pull requests close it rather than one; pull requests closing it: github.com/Acme/Widgets#1 (MERGED)" add 24
refuses 1 "2 open pull requests close it rather than one; pull requests closing it: github.com/Acme/Widgets#1 (OPEN), github.com/Acme/Widgets#2 (OPEN)" add 25

# --- add: the checkout's refs -----------------------------------------------
# added <source> <kind> <ref> <commit> -- add it to an empty set, and check
# the marker.
added() {
  fresh
  tool add "$1"
  check "$RC:$(plugins)|$(marker nested kind)|$(marker nested ref)|$(marker nested commit)|$(marker nested repository)" \
    "0:nested |$2|$3|$4|github.com/Acme/Widgets" "add $1: a $2 of the checkout"
}
added feature/x branch refs/heads/feature/x "$CX"
added refs/heads/feature/x branch refs/heads/feature/x "$CX"
added refs/heads/77 branch refs/heads/77 "$CX"
added origin/feature/x branch refs/remotes/origin/feature/x "$CX"
added v1 tag refs/tags/v1 "$CX"
added refs/tags/v1 tag refs/tags/v1 "$CX"
added "$CX" commit "$CX" "$CX"
case "${CX%"${CX#????????????}"}" in
  *[a-f]*) added "${CX%"${CX#????????????}"}" commit "$CX" "$CX" ;;
esac
refuses 1 "cannot look up \`77\`" add 77
for bad in no-such-branch deadbeef refs/heads/none v1:README.md; do
  refuses 1 "\`$bad\` is not a PR reference, branch, tag or commit in this checkout" add "$bad"
done
refuses 1 "\`a#b#7\` is no reference GitHub can hold: 'a#b' is not a valid repo name" add 'a#b#7'

# A commit nobody pushed comes from the checkout, a linked worktree's too.
git -C "$CHECKOUT" worktree add -q "$SANDBOX/linked" -b unpushed origin/main
echo local >"$SANDBOX/linked/plugins/alpha/local"
git -C "$SANDBOX/linked" add -A
git -C "$SANDBOX/linked" commit -q -m unpushed
fresh
tool --dir "$SANDBOX/linked" add unpushed
check "$RC:$(plugins):$(cat "$SETS/default/alpha/local")" "0:alpha :local" "add an unpushed branch from a linked worktree"
check "$SLEEPS" "" "add an unpushed branch: no retry"
check "$(grep -c " $CHECKOUT/.git +" "$SANDBOX/fetches"):$(fetch_settings)" "1:$REACH" \
  "a fetch from the checkout runs on those settings too"

# Checkouts whose origin does not resolve.
git init -q "$SANDBOX/no-origin"
git -C "$SANDBOX/no-origin" commit -q --allow-empty -m x
git -C "$SANDBOX/no-origin" branch -q topic
refuses 1 "cannot resolve the repository of this checkout's \`origin\`, which \`topic\` needs" --dir "$SANDBOX/no-origin" add topic
refuses 1 "\`7\` leaves its repository out, and this checkout's \`origin\` does not resolve" --dir "$SANDBOX/no-origin" add 7
mkdir "$SANDBOX/plain"
fresh
refuses 1 "\`topic\` is not a PR reference" --dir "$SANDBOX/plain" add topic
tool --dir "$SANDBOX/plain" add acme/widgets#1
check "$RC" "1" "owner/repo#N outside a checkout: its host is unknown"
tool --dir "$SANDBOX/plain" add github.com/acme/widgets#1
check "$RC" "0" "host/owner/repo#N needs no checkout"

# --- add: nothing reaches the checkout --------------------------------------
fresh
before=$(git -C "$CHECKOUT" for-each-ref && git -C "$CHECKOUT" count-objects -v)
tool add 1 2 feature/x
check "$RC:$(plugins)" "0:alpha beta nested " "three sources at once"
check "$(git -C "$CHECKOUT" for-each-ref && git -C "$CHECKOUT" count-objects -v)" "$before" "the checkout gains no ref and no object"
check "$(git -C "$CHECKOUT" cat-file -e "$C1" 2>/dev/null && echo there)" "" "the checkout lacks the pull request's commit"

# --- add: which plugins a source touches ------------------------------------
check "$(marker beta commit):$(cat "$SETS/default/beta/a/b/c")" "$C2:deep" \
  "a plugin is named by its manifest, its deleted neighbour skipped"
fresh
tool add 4
check "$RC:$(plugins):$(marker alpha commit)" "0:alpha :$C4" "a pull request's files are those since its own base branch"
refuses 1 "\`3\` touches no plugin" add 3
refuses 1 "holds '../evil', which is not a valid plugin name" add 5
refuses 1 "\`6\` holds two plugins named twin, in plugins/twin-a/ and plugins/twin-b/" add 6
refuses 1 "cannot fetch pull request \`9\`:
fatal: couldn't find remote ref refs/pull/9/head" add 9
check "$SLEEPS" "10 10 " "a fetch that fails is retried twice, ten seconds apart"

# A plugin at the repository's own root.
ROOT_UP="$SANDBOX/rooted.git"
git init -q --bare "$ROOT_UP"
git init -q "$SANDBOX/rooted"
mkdir "$SANDBOX/rooted/.claude-plugin"
echo '{"name": "rooted"}' >"$SANDBOX/rooted/.claude-plugin/plugin.json"
git -C "$SANDBOX/rooted" add -A
git -C "$SANDBOX/rooted" commit -q -m base
git -C "$SANDBOX/rooted" push -q "$ROOT_UP" HEAD:refs/heads/main
echo x >"$SANDBOX/rooted/file"
git -C "$SANDBOX/rooted" add -A
git -C "$SANDBOX/rooted" commit -q -m change
git -C "$SANDBOX/rooted" push -q "$ROOT_UP" HEAD:refs/pull/31/head
git config --file "$SANDBOX/github.gitconfig" url."$ROOT_UP".insteadOf https://github.com/Other/rooted.git
pr_json 31 OPEN main "" github.com/Other/rooted
fresh
tool add other/rooted#31 1
check "$RC:$(plugins):$(cat "$SETS/default/rooted/file")" "0:alpha rooted :x" "a plugin at its repository's root, beside one from another repository"

# --- add: conflicts ---------------------------------------------------------
fresh
refuses 3 "\`1\` and \`4\` both touch alpha" add 1 4
check "$([ -e "$SETS" ] && echo there)" "" "exit 3: no set is created"
tool add 1
refuses 4 "alpha is overridden from \`1\` (github.com/Acme/Widgets refs/pull/1/head), not from \`4\` (github.com/Acme/Widgets refs/pull/4/head)" add 2 4
check "$(plugins)" "alpha " "exit 4: the plugin with no conflict is not written either"
tool add 4 --replace
check "$RC:$(marker alpha source):$(cat "$SETS/default/alpha/bin/tool"):$([ -e "$SETS/default/alpha/secret" ] && echo stale)" "0:4:four:" \
  "--replace: the new source's tree and nothing of the old one"

# A new push is picked up from the same source, by the issue too.
fresh
tool add 1
git -C "$SEED" checkout -q pr1
echo pushed >"$SEED/plugins/alpha/bin/tool"
C1B=$(commit pr1b)
git -C "$SEED" push -q "$UP" pr1:refs/pull/1/head
tool add '#21'
check "$RC:$(marker alpha commit):$(marker alpha source):$(cat "$SETS/default/alpha/bin/tool")" "0:$C1B:#21:pushed" \
  "the same source replaces its override without --replace"
# A rewritten branch is picked up as well.
git -C "$SEED" push -qf "$UP" "$C1:refs/pull/1/head"
tool add 1
check "$RC:$(marker alpha commit)" "0:$C1" "a force-pushed pull request is picked up"

# An override with no marker stops every reader, and clear removes it.
rm "$SETS/default/alpha/.cr-plugin-override.yml"
for args in list prune "add 1"; do
  read -ra words <<<"$args"
  refuses 1 "the override of alpha has no readable marker $SETS/default/alpha/.cr-plugin-override.yml; remove it with: cr-plugin-override clear alpha" "${words[@]}"
done
tool clear alpha
check "$RC:$OUT:$(plugins)" "0:cleared alpha:" "clear removes an override with no marker"

# --- add: a reader never sees a partial plugin ------------------------------
# An mv that stops the script halfway through a replacement: the old override
# is back, whole, and no staging folder stays.
fresh
tool add 1
before=$(snapshot)
mkdir "$SANDBOX/mv"
cat >"$SANDBOX/mv/mv" <<EOF
#!/bin/sh
ls "$SETS/default" >>"$SANDBOX/during"
case "\$2" in */new/*) exit 1 ;; esac
exec /bin/mv "\$@"
EOF
chmod +x "$SANDBOX/mv/mv"
ERR=$(cd "$CHECKOUT" && PATH="$SANDBOX/mv:$SANDBOX/bin:$GITHUB_TOOLS_BIN:$PATH" /bin/bash "$TOOL" add --replace 4 2>&1)
check "$?:$ERR" "1:cr-plugin-override: cannot write $SETS/default/alpha" "a failed swap: exit 1"
check "$(snapshot)" "$before" "a failed swap: the old override stands, and no staging folder is left"
check "$(tr '\n' ' ' <"$SANDBOX/during")" "alpha " "during a swap: the set holds the old override or nothing, never a staging folder"
check "$(find "$SETS" -mindepth 1 -maxdepth 1)" "$SETS/default" "no staging folder beside the set"

# --- retries ----------------------------------------------------------------
fresh
echo 2 >"$SANDBOX/gh.fails"
tool add github.com/acme/widgets#1
check "$RC:$SLEEPS:$ERR" "0:10 10 :" "a gh call that works the third time"
echo 3 >"$SANDBOX/gh.fails"
refuses 1 "cannot look up \`github.com/acme/widgets#1\` on github.com:
stub gh: failure 1" add github.com/acme/widgets#1
check "$SLEEPS" "10 10 " "a gh call that keeps failing: two retries, the last error quoted"
echo 3 >"$SANDBOX/gh.fails"
refuses 1 "this checkout's \`origin\` does not resolve to one
stub gh: failure 1" add 1
echo 0 >"$SANDBOX/gh.fails"

# --- symlinked folders ------------------------------------------------------
fresh
tool add 1
mkdir -p "$SETS" "$CACHES"
ln -s default "$SETS/work"
ln -s default "$CACHES/work"
tool --as work add 2
check "$RC:$(plugins):$(readlink "$SETS/work"):$(readlink "$CACHES/work")" "0:alpha beta :default:default" "add writes through both links"
pr_json 2 MERGED main "$C2"
tool --as work prune
check "$RC:$(plugins):$(readlink "$SETS/work"):$(readlink "$CACHES/work")" "0:alpha :default:default" "prune writes through both links"
tool --as work clear
check "$RC:$(plugins):$(readlink "$SETS/work")" "0::default" "clear writes through the link"
pr_json 2 OPEN main "$C2"
fresh
mkdir -p "$SETS" "$CACHES"
ln -s default "$SETS/work"
ln -s default "$CACHES/work"
tool --as work add 1
check "$RC:$(readlink "$SETS/work"):$(readlink "$CACHES/work")" "1:default:default" "a link to folders not made yet: refused, the links kept"

# --- clear and list ---------------------------------------------------------
fresh
tool list
check "$RC:$OUT:$ERR" "0::" "list, no set: nothing"
tool clear
check "$RC:$OUT:$([ -e "$SETS" ] && echo there)" "0::" "clear, no set: nothing"
tool add 1 2
mkdir -p "$HOME/.claude/plugins/data/alpha-inline"
refuses 1 "cr-plugin-override: 'nope' has no override
cr-plugin-override: '../default' has no override
cr-plugin-override: nothing was removed" clear alpha nope ../default
tool clear alpha alpha
check "$RC:$OUT:$(plugins)" "0:cleared alpha:beta " "clear <name>: that override alone"
tool add 1
tool clear
check "$RC:$(plugins):$([ -d "$HOME/.claude/plugins/data/alpha-inline" ] && echo data)" "0::data" \
  "clear: the set is empty, and the plugin's data folder stands"
check "$(find "$SETS" -mindepth 1)" "$SETS/default" "clear leaves nothing beside the empty set"

# --- prune ------------------------------------------------------------------
# pruned <stdout> <stderr> <left> <label> -- prune prints those and leaves
# those plugins, with exit 0.
pruned() {
  tool prune
  check "$RC:$OUT:$ERR:$(plugins)" "0:$1:$2:$3" "$4"
}
fresh
pruned "" "" "" "prune, no set: nothing"
check "$([ -e "$XDG_STATE_HOME" ] && echo there)" "" "prune, no set: creates nothing"
tool add 21 2
pruned "" "" "alpha beta " "prune, two open pull requests: kept, nothing printed"
pr_json 1 OPEN main "$C1B"
pruned "" "cr-plugin-override: warning: kept alpha: it is stale: github.com/Acme/Widgets#1 has moved from $C1 to $C1B; add \`21\` again to update it" \
  "alpha beta " "prune, a newer head: kept with a warning"
pr_json 1 MERGED release "$C1"
pruned "" "cr-plugin-override: warning: kept alpha: github.com/Acme/Widgets#1 is merged into release, not into the default branch main" \
  "alpha beta " "prune, merged into another branch: kept with a warning naming it"
# Nothing is cleared when a later override cannot be judged.
pr_json 1 MERGED main "$C1"
rm "$SANDBOX/gh/2.json"
refuses 1 "cannot reach github.com/Acme/Widgets about pull request 2; nothing was changed:
gh: Could not resolve" prune
check "$SLEEPS" "10 10 " "prune, gh unreachable: two retries, ten seconds apart"
pr_json 2 CLOSED main "$C2"
pruned "cleared alpha: github.com/Acme/Widgets#1 is merged into main
cleared beta: github.com/Acme/Widgets#2 is closed without merging" "" "" "prune, merged and closed: cleared, saying why"

tool add feature/x
pruned "" "" "nested " "prune, a branch not on the default branch: kept"
git config --file "$SANDBOX/github.gitconfig" --unset url."$UP".insteadOf
refuses 1 "cannot fetch the branch main of github.com/Acme/Widgets; nothing was changed:" prune
git config --file "$SANDBOX/github.gitconfig" url."$UP".insteadOf https://github.com/Acme/Widgets.git
git -C "$SEED" checkout -q main
git -C "$SEED" merge -q --no-edit feature/x
git -C "$SEED" push -q "$UP" main
for form in feature/x v1 "$CX"; do
  fresh
  # The merge base is the commit itself once it is merged, so it is added
  # against the branch as it was.
  git -C "$SEED" push -qf "$UP" main^1:main
  tool add "$form"
  check "$RC" "0" "add $form before its merge"
  git -C "$SEED" push -qf "$UP" main
  pruned "cleared nested: $CX is on main of github.com/Acme/Widgets" "" "" "prune, $form merged: cleared, saying why"
done

echo
if [ "$FAILURES" -eq 0 ]; then
  echo "all passed"
else
  echo "$FAILURES failed"
  exit 1
fi
