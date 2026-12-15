#!/usr/bin/env bash
#
# cr-plugin-override-test.sh -- drive plugins/cc-tools/bin/cr-plugin-override
# under the bash 3.2 macOS ships, with HOME and XDG_STATE_HOME pointed at
# scratch directories, a stub gh, a stub ssh and a stub security first on
# PATH beside this checkout's github-ref, and git's https://github.com/
# rewritten to bare repositories in the sandbox: the account each run works
# on and the GitHub user its gh calls run as under --as, add's source
# forms, its issue resolution, refusals, conflicts and exit statuses, the
# plugins it finds, the marker it writes, the cache it fetches into and the
# checkout it leaves alone; clear, list, and prune's verdicts.
#
# Needs git and jq on PATH, and plugins/github-tools/bin/github-ref in the
# same checkout. Reaches no network.
#
# Usage: cr-plugin-override-test.sh    (exit 0 when every case passes)

set -uo pipefail

TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OVERRIDE="$TEST_DIR/../bin/cr-plugin-override"
GITHUB_REF="$(cd "$TEST_DIR/../../github-tools/bin" && pwd)/github-ref"
SANDBOX="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/cr-plugin-override-test.XXXXXX")" && pwd -P)"
trap 'rm -rf "$SANDBOX"' EXIT
FAILURES=0

# check <actual> <expected> <label>: passes when the two are equal, and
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

# check_contains <actual> <substring> <label>: passes when the actual
# text contains the substring, and otherwise prints both and counts a
# failure in FAILURES.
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

# entries <dir> [all]: the names in <dir>, each followed by a space, in glob
# order; with `all`, the names beginning with `.` too, after the rest.
entries() {
  local path out=
  local paths=("$1"/*)
  if [ "${2-}" = all ]; then paths+=("$1"/.[!.]* "$1"/..?*); fi
  for path in "${paths[@]}"; do
    if [ -e "$path" ] || [ -L "$path" ]; then out="$out${path##*/} "; fi
  done
  printf '%s' "$out"
}

export HOME="$SANDBOX/home"
export XDG_STATE_HOME="$SANDBOX/state"
mkdir -p "$HOME"
unset CLAUDE_CONFIG_DIR GH_TOKEN XDG_CONFIG_HOME
export GIT_CEILING_DIRECTORIES="$SANDBOX"
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
REMOTES="$SANDBOX/remotes"
# Every https://github.com/ URL git fetches reaches a bare repository under
# $REMOTES instead.
export GIT_CONFIG_GLOBAL="$SANDBOX/gitconfig"
git config --file "$GIT_CONFIG_GLOBAL" url."file://$REMOTES/".insteadOf https://github.com/
git config --file "$GIT_CONFIG_GLOBAL" init.defaultBranch main
GQL="$SANDBOX/gql"
SETS="$XDG_STATE_HOME/cc-tools/plugin-overrides"
CACHES="$XDG_STATE_HOME/cc-tools/plugin-overrides-cache"

# The stub gh answers `repo view <url> --json url --jq .url` with <url>,
# as github-ref's origin lookup needs, and `api graphql` with
# $GQL/<owner>/<repo>/<number>.json, or an item-less repository when that
# is absent, appending the arguments of each call to $SANDBOX/gh.calls and
# GH_TOKEN, `unset` when it is, to $SANDBOX/gh.token, and exiting with the
# status in $SANDBOX/gh.rc, 0 when absent. Any other call exits 1.
mkdir -p "$SANDBOX/bin"
cat >"$SANDBOX/bin/gh" <<EOF
#!/bin/sh
printf '%s\n' "\$*" >>"$SANDBOX/gh.calls"
echo "\${GH_TOKEN-unset}" >>"$SANDBOX/gh.token"
rc=\$(/bin/cat "$SANDBOX/gh.rc" 2>/dev/null || echo 0)
[ "\$rc" -eq 0 ] || { echo "gh: unreachable" >&2; exit "\$rc"; }
if [ "\$1 \$2" = "repo view" ]; then echo "\${3%.git}"; exit 0; fi
[ "\$1 \$2" = "api graphql" ] || exit 1
for a in "\$@"; do
  case "\$a" in
    owner=*) o=\${a#owner=} ;;
    repo=*) r=\${a#repo=} ;;
    number=*) n=\${a#number=} ;;
  esac
done
f="$GQL/\$o/\$r/\$n.json"
if [ -f "\$f" ]; then /bin/cat "\$f"; else
  echo '{"data": {"repository": {"defaultBranchRef": {"name": "main"}, "issueOrPullRequest": null}}}'
fi
EOF
# The stub ssh reports each host as its own hostname.
cat >"$SANDBOX/bin/ssh" <<EOF
#!/bin/sh
printf 'host %s\nhostname %s\n' "\$3" "\$3"
EOF
# The stub security stands in for the keychain: it appends its arguments,
# one line per call, to $SANDBOX/security.calls, prints the contents of
# $SANDBOX/security.token, and exits with the status in
# $SANDBOX/security.rc, 0 when absent.
cat >"$SANDBOX/bin/security" <<EOF
#!/bin/sh
printf '%s\n' "\$*" >>"$SANDBOX/security.calls"
/bin/cat "$SANDBOX/security.token" 2>/dev/null
exit "\$(/bin/cat "$SANDBOX/security.rc" 2>/dev/null || echo 0)"
EOF
chmod +x "$SANDBOX/bin/gh" "$SANDBOX/bin/ssh" "$SANDBOX/bin/security"
ln -s "$GITHUB_REF" "$SANDBOX/bin/github-ref"
export PATH="$SANDBOX/bin:$PATH"

# pr_json <owner> <repo> <number> <state> <base> <head> -- record a pull
# request for the stub gh.
pr_json() {
  mkdir -p "$GQL/$1/$2"
  printf '{"data": {"repository": {"defaultBranchRef": {"name": "main"}, "issueOrPullRequest": {"__typename": "PullRequest", "number": %s, "state": "%s", "baseRefName": "%s", "headRefOid": "%s"}}}}\n' \
    "$3" "$4" "$5" "$6" >"$GQL/$1/$2/$3.json"
}

# issue_json <owner> <repo> <number> [<pr-owner>:<pr-repo>:<n>:<state>]…
# -- record an issue and the pull requests whose closing references name
# it.
issue_json() {
  local o=$1 r=$2 n=$3 nodes='' p po pr pn
  shift 3
  for p in "$@"; do
    IFS=: read -r po pr pn ps <<<"$p"
    nodes="$nodes${nodes:+, }{\"number\": $pn, \"state\": \"$ps\", \"repository\": {\"owner\": {\"login\": \"$po\"}, \"name\": \"$pr\"}}"
  done
  nodes="[$nodes]"
  mkdir -p "$GQL/$o/$r"
  printf '{"data": {"repository": {"defaultBranchRef": {"name": "main"}, "issueOrPullRequest": {"__typename": "Issue", "closedByPullRequestsReferences": {"nodes": %s}}}}}\n' \
    "$nodes" >"$GQL/$o/$r/$n.json"
}

# --- the remote and the checkout ----------------------------------------------
# owner/repo holds plugins a and b, each with a manifest naming it, plugin c,
# whose manifest names it `see`, and a README under no manifest. Each
# branch changes what its name says.
WORK="$SANDBOX/work"
git init -q "$WORK"
mkdir -p "$WORK/plugins/a/.claude-plugin" "$WORK/plugins/b/.claude-plugin" "$WORK/plugins/c/.claude-plugin" \
  "$WORK/plugins/a/bin"
echo '{"name": "a"}' >"$WORK/plugins/a/.claude-plugin/plugin.json"
echo '{"name": "b"}' >"$WORK/plugins/b/.claude-plugin/plugin.json"
echo '{"name": "see"}' >"$WORK/plugins/c/.claude-plugin/plugin.json"
echo one >"$WORK/plugins/a/file"
printf '#!/bin/sh\n' >"$WORK/plugins/a/bin/tool"
chmod +x "$WORK/plugins/a/bin/tool"
echo one >"$WORK/plugins/b/file"
echo one >"$WORK/plugins/c/file"
echo readme >"$WORK/README"
git -C "$WORK" add -A
git -C "$WORK" commit -qm base
# branch <name> <from> <command>… -- commit on a new branch <name> off <from>
# what the command does in the work tree, and print the commit.
branch() {
  local name=$1 from=$2
  shift 2
  git -C "$WORK" switch -q -c "$name" "$from"
  (cd "$WORK" && "$@")
  git -C "$WORK" add -A
  git -C "$WORK" commit -qm "$name"
  git -C "$WORK" rev-parse HEAD
}
A1=$(branch feat-a main sh -c 'echo two >plugins/a/file')
A2=$(branch feat-a2 main sh -c 'echo three >plugins/a/file')
B1=$(branch feat-b main sh -c 'echo two >plugins/b/file && echo more >README')
AB=$(branch feat-ab main sh -c 'echo four >plugins/a/file && echo four >plugins/b/file')
NONE=$(branch feat-none main sh -c 'echo two >README')
DELC=$(branch del-c main sh -c 'rm -r plugins/c && echo five >plugins/b/file')
SEE=$(branch feat-c main sh -c 'echo two >plugins/c/file')
FORK=$(branch fork main sh -c 'echo fork >plugins/a/file')
git -C "$WORK" switch -q main
mkdir -p "$REMOTES/owner"
git clone -q --bare "$WORK" "$REMOTES/owner/repo.git"
# The fork's commit reaches the base repository only as a pull request
# ref, as a fork's head does on GitHub.
git -C "$REMOTES/owner/repo.git" update-ref refs/pull/10/head "$FORK"
git -C "$REMOTES/owner/repo.git" branch -D fork >/dev/null
for p in 7:$A1 8:$B1 9:$A2 11:$AB 12:$NONE 13:$DELC 14:$SEE; do
  git -C "$REMOTES/owner/repo.git" update-ref "refs/pull/${p%%:*}/head" "${p#*:}"
  pr_json owner repo "${p%%:*}" OPEN main "${p#*:}"
done
pr_json owner repo 10 OPEN main "$FORK"
# A pull request GitHub knows and the remote has no ref for.
pr_json owner repo 99 OPEN main "$A1"

# The checkout: a clone whose origin names github.com, with a local
# branch, a tag and a branch named only with digits, none of them pushed.
CHECKOUT="$SANDBOX/checkout"
git clone -q "$REMOTES/owner/repo.git" "$CHECKOUT"
git -C "$CHECKOUT" remote set-url origin git@github.com:owner/repo.git
LOCAL_A=$(git -C "$CHECKOUT" switch -q -c local-a origin/main && echo local >"$CHECKOUT/plugins/a/file" &&
  git -C "$CHECKOUT" commit -qam local-a && git -C "$CHECKOUT" rev-parse HEAD)
git -C "$CHECKOUT" tag v1 "$LOCAL_A"
git -C "$CHECKOUT" branch 123 "$LOCAL_A"
git -C "$CHECKOUT" switch -q main
# A checkout whose origin gh cannot resolve.
NOORIGIN="$SANDBOX/noorigin"
git clone -q "$REMOTES/owner/repo.git" "$NOORIGIN"
git -C "$NOORIGIN" remote remove origin

# run <dir> [<arg>…] -- run the script from <dir>; leaves OUT, ERR, RC,
# GHT (GH_TOKEN at each gh call) and SEC (security's calls).
run() {
  local dir=$1
  shift
  rm -f "$SANDBOX/gh.calls" "$SANDBOX/gh.token" "$SANDBOX/security.calls"
  OUT=$(cd "$dir" && /bin/bash "$OVERRIDE" "$@" 2>"$SANDBOX/stderr")
  RC=$?
  ERR=$(cat "$SANDBOX/stderr")
  GHT=$(sort -u "$SANDBOX/gh.token" 2>/dev/null)
  SEC=$(cat "$SANDBOX/security.calls" 2>/dev/null)
}

# marker <set> <plugin> <key> -- the key's value in the plugin's marker.
marker() {
  sed -n "s/^$3: //p" "$SETS/$1/$2/.cr-plugin-override.yml" | jq -r .
}

# fresh -- remove every override set and cache.
fresh() {
  rm -rf "$SETS" "$CACHES"
}

# checkout_state -- the checkout's refs and object count, to compare before
# and after.
checkout_state() {
  git -C "$CHECKOUT" for-each-ref
  git -C "$CHECKOUT" count-objects -v
}

check "$([ -x "$OVERRIDE" ] && echo yes)" "yes" "bin/cr-plugin-override is executable"

# keychain <account> -- give <account> a gh keychain; the stub security
# answers stored-token for it.
keychain() {
  mkdir -p "$HOME/.claude.$1/gh"
  : >"$HOME/.claude.$1/gh/$1.keychain-db"
  echo stored-token >"$SANDBOX/security.token"
}

# --- the account --------------------------------------------------------------
fresh
keychain work
keychain other
run "$CHECKOUT" add '#7'
check "$RC:$([ -d "$SETS/default/a" ] && echo a)" "0:a" "CLAUDE_CONFIG_DIR unset: the default set"
CLAUDE_CONFIG_DIR="$HOME/.claude.work" run "$CHECKOUT" add '#7'
check "$RC:$([ -d "$SETS/work/a" ] && echo a)" "0:a" "CLAUDE_CONFIG_DIR \$HOME/.claude.work: the work set"
CLAUDE_CONFIG_DIR="$HOME/.claude.work" run "$CHECKOUT" --as other add '#7'
check "$RC:$([ -d "$SETS/other/a" ] && echo a)" "0:a" "--as other: the other set, whatever CLAUDE_CONFIG_DIR holds"
for ccd in "$HOME/.claude" /elsewhere "$HOME/.claude.default" "$HOME/.claude.a.b" ""; do
  CLAUDE_CONFIG_DIR="$ccd" run "$CHECKOUT" list
  check "$RC:$ERR" \
    "1:cr-plugin-override: CLAUDE_CONFIG_DIR is '$ccd', which is no cr account's directory; name the account with --as <name>" \
    "CLAUDE_CONFIG_DIR '$ccd': refused, naming the value"
done
for bad in default backup a.b ""; do
  run "$CHECKOUT" --as "$bad" list
  check "$RC" "2" "--as '$bad': a usage error"
  check_contains "$ERR" "--as: '$bad' is not a valid account name" "--as '$bad': refused"
done
check "$([ -d "$CACHES/default/github.com/owner/repo.git" ] && echo there)" "there" \
  "the cache is plugin-overrides-cache/<account>/<host>/<owner>/<repo>.git"
check "$(git -C "$CACHES/default/github.com/owner/repo.git" rev-parse refs/cr/pull/7/head)" "$A1" \
  "the pull request's head is fetched into the cache"
rm -r "$HOME/.claude.work" "$HOME/.claude.other" "$SANDBOX/security.token"

# --- the account's GitHub user --------------------------------------------------
KEYCHAIN="$HOME/.claude.other/gh/other.keychain-db"
fresh
GH_TOKEN=inherited run "$CHECKOUT" add '#7'
check "$RC:$SEC:$GHT" "0::inherited" "the default account: no security call, an inherited GH_TOKEN is left as it is"
run "$CHECKOUT" add '#7'
check "$RC:$SEC:$GHT" "0::unset" "the default account: GH_TOKEN stays unset"

# A named account with no keychain: every gh call and fetch is refused.
NO_LOGIN="cr-plugin-override: other has no saved GitHub login, $KEYCHAIN being absent; log that account in first with: cr-account-links gh-login other"
fresh
GH_TOKEN=inherited run "$CHECKOUT" --as other add '#7'
check "$RC:$ERR:$SEC:$GHT:$(entries "$SETS/other")" "5:$NO_LOGIN:::" \
  "--as, no keychain: add refuses with exit 5, saying to log the account in, with no gh call and nothing written"
check "$([ -e "$CACHES/other" ] && echo fetched)" "" "--as, no keychain: add fetches nothing"
GH_TOKEN=inherited CLAUDE_CONFIG_DIR="$HOME/.claude.other" run "$CHECKOUT" add '#7'
check "$RC:$ERR:$GHT" "5:$NO_LOGIN:" "no --as, CLAUDE_CONFIG_DIR names an account with no keychain: add refuses alike"
run "$CHECKOUT" --as other prune
check "$RC:$ERR:$SEC" "0::" "--as, no keychain, an empty set: prune needs no fetch and succeeds"
# The default set gains a branch override of a and a pull request override
# of see, copied into the other account's set.
run "$CHECKOUT" add local-a '#14'
check "$RC:$(entries "$SETS/default")" "0:a see " "the default set holds a branch and a pull request override"
mkdir -p "$SETS/other"
cp -R "$SETS/default/a" "$SETS/default/see" "$SETS/other/"
GH_TOKEN=inherited run "$CHECKOUT" --as other prune
check "$RC:$ERR:$GHT:$(entries "$SETS/other")" "5:$NO_LOGIN::a see " \
  "--as, no keychain, overrides in the set: prune refuses with exit 5, with no gh call, keeping them"
rm -r "$SETS/other/see"
GH_TOKEN=inherited CLAUDE_CONFIG_DIR="$HOME/.claude.other" run "$CHECKOUT" prune
check "$RC:$ERR:$(entries "$SETS/other")" "5:$NO_LOGIN:a " \
  "no --as, CLAUDE_CONFIG_DIR names an account with no keychain: prune refuses a branch override's fetch alike"
check "$([ -e "$CACHES/other" ] && echo fetched)" "" "--as, no keychain: prune fetches nothing"
for sub in list clear; do
  run "$CHECKOUT" --as other "$sub"
  check "$RC:$SEC" "0:" "--as, no keychain: $sub needs no login"
done

# A named account with a keychain: its token, replacing an inherited one.
keychain other
fresh
GH_TOKEN=inherited run "$CHECKOUT" --as other add '#7'
check "$RC:$SEC" "0:find-generic-password -s cr-gh:github.com -a other -w $KEYCHAIN" \
  "--as, a keychain: add reads the token from the keychain named by its absolute path"
check "$GHT" "stored-token" "--as, a keychain: add's gh calls run with the stored token, replacing an inherited one"
GH_TOKEN=inherited run "$CHECKOUT" --as other prune
check "$RC:$GHT" "0:stored-token" "--as, a keychain: prune's gh calls run with the stored token"
GH_TOKEN=inherited CLAUDE_CONFIG_DIR="$HOME/.claude.other" run "$CHECKOUT" prune
check "$RC:$GHT" "0:stored-token" "no --as, CLAUDE_CONFIG_DIR names an account with a keychain: prune runs with its token"
for sub in list clear; do
  run "$CHECKOUT" --as other "$sub"
  check "$RC:$SEC" "0:" "--as, a keychain: $sub reads no token"
done
KEYCHAIN_REFUSAL="cr-plugin-override: no gh token for other in $KEYCHAIN; log that account in first with: cr-account-links gh-login other"
echo 44 >"$SANDBOX/security.rc"
run "$CHECKOUT" --as other add '#7'
check "$RC:$ERR:$GHT" "1:$KEYCHAIN_REFUSAL:" "--as, the keychain read fails: exit 1 with the refusal, no gh call"
rm "$SANDBOX/security.rc"
: >"$SANDBOX/security.token"
run "$CHECKOUT" add '#7'
mkdir -p "$SETS/other"
cp -R "$SETS/default/a" "$SETS/other/"
run "$CHECKOUT" --as other prune
check "$RC:$ERR:$GHT" "1:$KEYCHAIN_REFUSAL:" "--as, the keychain holds an empty token: exit 1 with the refusal"
rm -r "$HOME/.claude.other" "$SANDBOX/security.token"
fresh

# --- usage errors -------------------------------------------------------------
for args in "" "bogus" "add" "add --replace" "add --bogus #7" "list x" "prune x" "--as" "--as=x list"; do
  read -ra words <<<"$args"
  run "$CHECKOUT" ${words[@]+"${words[@]}"}
  check "$RC" "2" "arguments '$args': exit 2"
done

# --- add: the source forms ----------------------------------------------------
for src in 7 '#7' 'repo#7' 'owner/repo#7' 'github.com/owner/repo#7' https://github.com/owner/repo/pull/7; do
  fresh
  run "$CHECKOUT" add "$src"
  check "$RC:$(marker default a source):$(marker default a kind):$(marker default a repository):$(marker default a commit)" \
    "0:$src:pr:github.com/owner/repo:$A1" "add $src: a pull request"
done
for src in local-a:branch:refs/heads/local-a v1:tag:refs/tags/v1 "$LOCAL_A:commit:$LOCAL_A" \
  refs/heads/123:branch:refs/heads/123 origin/feat-b:branch:refs/remotes/origin/feat-b; do
  fresh
  name=${src%%:*}
  rest=${src#*:}
  run "$CHECKOUT" add "$name"
  plugin=a
  commit=$LOCAL_A
  if [ "$name" = origin/feat-b ]; then
    plugin=b
    commit=$B1
  fi
  check "$RC:$(marker default "$plugin" kind):$(marker default "$plugin" ref):$(marker default "$plugin" commit)" \
    "0:${rest%%:*}:${rest#*:}:$commit" "add $name: a ${rest%%:*}"
  check "$(marker default "$plugin" repository)" "github.com/owner/repo" "add $name: the origin's repository"
done
check "$(cat "$SETS/default/b/file")" "two" "add origin/feat-b: the plugin as the branch holds it"

# 123 reads as a pull request, not as the branch.
fresh
run "$CHECKOUT" add 123
check_contains "$RC:$ERR" "1:cr-plugin-override: \`123\`: github.com/owner/repo has no issue or pull request #123" \
  "add 123: taken as an item, not the branch"

fresh
run "$CHECKOUT" add https://github.com/owner/repo/pull/10
check "$RC:$(marker default a commit):$(cat "$SETS/default/a/file")" "0:$FORK:fork" \
  "add a fork's pull request: its head is fetched from the base repository"

# --- add: issues --------------------------------------------------------------
issue_json owner repo 20 owner:repo:7:OPEN owner:repo:30:CLOSED
issue_json owner repo 23 owner:repo:7:OPEN
issue_json owner repo 21 owner:repo:30:MERGED
issue_json owner repo 22 owner:repo:7:OPEN owner:repo:8:OPEN
issue_json owner repo 24
fresh
run "$CHECKOUT" add '#20'
check "$RC:$(marker default a source):$(marker default a ref)" "0:#20:refs/pull/7/head" \
  "add an issue: the one open pull request closing it"
fresh
run "$CHECKOUT" add https://github.com/owner/repo/issues/20
check "$RC:$(marker default a ref)" "0:refs/pull/7/head" "add an issue URL: resolved as the issue"
fresh
run "$CHECKOUT" add '#20' '#23'
check "$RC:$(marker default a source)" "0:#20" "add two issues one pull request closes: it is used once"
fresh
run "$CHECKOUT" add '#20' '#7'
check "$RC" "0" "add an issue and the pull request closing it: used once"
run "$CHECKOUT" add '#21'
check "$RC:$ERR" \
  "1:cr-plugin-override: \`#21\` is an issue with no open closing pull requests; closing pull requests found: owner/repo#30 (MERGED)" \
  "add an issue with no open closing pull request: refused, listing those found"
run "$CHECKOUT" add '#22'
check "$RC:$ERR" \
  "1:cr-plugin-override: \`#22\` is an issue with 2 open closing pull requests; closing pull requests found: owner/repo#7 (OPEN), owner/repo#8 (OPEN)" \
  "add an issue with two open closing pull requests: refused, listing both"
run "$CHECKOUT" add '#24'
check "$RC:$ERR" \
  "1:cr-plugin-override: \`#24\` is an issue with no open closing pull requests; closing pull requests found: none" \
  "add an issue no pull request closes: refused"

# --- add: refusals ------------------------------------------------------------
fresh
run "$CHECKOUT" add no-such-thing
check "$RC:$ERR" "1:cr-plugin-override: \`no-such-thing\` is not a PR reference, branch, tag or commit in this checkout" \
  "add an unknown text: refused"
run "$CHECKOUT" add 'bad--owner/repo#7'
check "$RC:$ERR" "1:cr-plugin-override: \`bad--owner/repo#7\` is not a valid reference: GitHub refuses its owner|bad--owner" \
  "add a part| reference: refused naming the source"
run "$SANDBOX" add '#7'
check "$RC:$ERR" \
  "1:cr-plugin-override: \`#7\` names no repository, and this checkout's origin does not resolve to one" \
  "add a short reference outside a checkout: refused naming the source"
run "$NOORIGIN" add main
check "$RC:$ERR" "1:cr-plugin-override: \`main\`: this checkout's origin does not resolve to a GitHub repository" \
  "add a branch in a checkout whose origin does not resolve: refused"
run "$CHECKOUT" add '#99'
check "$RC" "1" "add a pull request whose head cannot be fetched: exit 1"
check_contains "$ERR" "cr-plugin-override: cannot fetch pull request \`#99\`: " \
  "add a pull request whose head cannot be fetched: refused, naming it"
check_contains "$ERR" "refs/pull/99/head" "add a pull request whose head cannot be fetched: git's error is quoted"
run "$CHECKOUT" add '#12'
check "$RC:$ERR" "1:cr-plugin-override: \`#12\` touches no plugin" "add a source touching no plugin: refused"
check "$(ls -A "$SETS/default" 2>/dev/null)" "" "the refusals write nothing"

# --- add: the plugins it finds --------------------------------------------------
fresh
run "$CHECKOUT" add '#8'
check "$RC:$(ls "$SETS/default")" "0:b" "add: a changed file under no manifest is skipped"
fresh
run "$CHECKOUT" add '#13'
check "$RC:$(ls "$SETS/default")" "0:b" "add: a plugin the source deletes is skipped"
fresh
run "$CHECKOUT" add '#14'
check "$RC:$(ls "$SETS/default")" "0:see" "add: the plugin is named by its manifest's name"
fresh
run "$CHECKOUT" add '#11'
check "$RC:$(entries "$SETS/default")" "0:a b " "add: every plugin a source touches"
check "$(cat "$SETS/default/a/file"):$([ -x "$SETS/default/a/bin/tool" ] && echo x)" "four:x" \
  "add: the plugin's files as the source holds them, modes included"
check "$(entries "$SETS/default" all)" "a b " "add: no staging folder is left behind"
check "$(sed 's/: .*//' "$SETS/default/a/.cr-plugin-override.yml" | tr '\n' ' ')" "source kind repository ref commit " \
  "add: the marker holds source, kind, repository, ref and commit"

# --- add: the checkout is left alone ----------------------------------------------
fresh
before=$(checkout_state)
run "$CHECKOUT" add '#8' local-a '#14'
check "$RC:$(checkout_state)" "0:$before" "add: the checkout gains no objects or refs"

# --- add: conflicts -------------------------------------------------------------
fresh
run "$CHECKOUT" add '#7' '#9'
check "$RC:$ERR" "3:cr-plugin-override: a is touched by both \`#7\` and \`#9\`
cr-plugin-override: nothing was written" "add two sources touching one plugin: exit 3, naming both"
check "$(ls -A "$SETS/default" 2>/dev/null)" "" "exit 3: nothing written"

fresh
run "$CHECKOUT" add '#7'
before=$(cat "$SETS/default/a/file")
run "$CHECKOUT" add '#9' '#8'
check "$RC:$ERR" "4:cr-plugin-override: a is overridden from \`#7\`, and \`#9\` touches it too
cr-plugin-override: nothing was written; add --replace to replace those overrides" \
  "add over another source's override: exit 4, naming the plugin and both sources"
check "$(cat "$SETS/default/a/file"):$([ -d "$SETS/default/b" ] && echo b)" "$before:" "exit 4: nothing written"
echo stray >"$SETS/default/a/stray"
run "$CHECKOUT" add --replace '#9'
check "$RC:$(marker default a source):$(cat "$SETS/default/a/file")" "0:#9:three" "add --replace: replaces it"
check "$([ -e "$SETS/default/a/stray" ] && echo stray)" "" "add --replace: the old folder is replaced whole"

# The same source again picks up a new push without --replace.
git -C "$REMOTES/owner/repo.git" update-ref refs/pull/9/head "$AB"
run "$CHECKOUT" add 'owner/repo#9'
check "$RC:$(marker default a commit):$(marker default a source)" "0:$AB:owner/repo#9" \
  "add the same pull request again: replaced without --replace"
git -C "$REMOTES/owner/repo.git" update-ref refs/pull/9/head "$A2"

# --- add: a symlinked set -------------------------------------------------------
fresh
mkdir -p "$SETS" "$SANDBOX/shared"
ln -s "$SANDBOX/shared" "$SETS/default"
run "$CHECKOUT" add '#7'
check "$RC:$([ -L "$SETS/default" ] && echo link):$(ls "$SANDBOX/shared")" "0:link:a" \
  "add through a symlinked set: written through the link, which stays"
run "$CHECKOUT" add '#7'
check "$RC:$([ -L "$SETS/default" ] && echo link):$(ls -A "$SANDBOX/shared")" "0:link:a" \
  "add again through a symlinked set: the link stays"
rm -rf "$SANDBOX/shared"

# --- list and clear -------------------------------------------------------------
fresh
run "$CHECKOUT" add '#8' local-a
run "$CHECKOUT" list
check "$RC:$OUT" "0:$(printf 'a\tlocal-a\tbranch\tgithub.com/owner/repo\t%s\nb\t#8\tpr\tgithub.com/owner/repo\t%s' "$LOCAL_A" "$B1")" \
  "list: name, source, kind, repository and commit"
mkdir -p "$HOME/.claude/plugins/data/a-inline"
run "$CHECKOUT" clear a
check "$RC:$OUT:$(ls "$SETS/default")" "0:cleared a:b" "clear a: only a is removed"
run "$CHECKOUT" clear nothere
check "$RC:$(ls "$SETS/default")" "1:b" "clear a name not overridden: exit 1, nothing removed"
run "$CHECKOUT" add '#7'
run "$CHECKOUT" clear
check "$RC:$(ls -A "$SETS/default")" "0:" "clear: every override is removed"
check "$([ -d "$HOME/.claude/plugins/data/a-inline" ] && echo there)" "there" "clear: the data folder is left alone"
run "$CHECKOUT" list
check "$RC:$OUT" "0:" "list, no overrides: nothing"

# --- prune ----------------------------------------------------------------------
fresh
run "$CHECKOUT" add '#8' '#14'
pr_json owner repo 8 CLOSED main "$B1"
pr_json owner repo 14 OPEN main "$A2"
run "$CHECKOUT" prune
check "$RC:$OUT" "0:cleared b: pull request #8 was closed without merging" "prune: a closed pull request is cleared"
check "$(ls "$SETS/default")" "see" "prune: an open pull request is kept"
check_contains "$ERR" "see is stale: pull request #14 has moved past $SEE to $A2" "prune: a moved head is kept, with a warning"
pr_json owner repo 8 OPEN main "$B1"
pr_json owner repo 14 OPEN main "$SEE"
run "$CHECKOUT" prune
check "$RC:$OUT:$ERR:$(ls "$SETS/default")" "0:::see" "prune: an open pull request at its head is kept, without a warning"

fresh
run "$CHECKOUT" add '#7'
pr_json owner repo 7 MERGED main "$A1"
run "$CHECKOUT" prune
check "$RC:$OUT:$(ls -A "$SETS/default")" "0:cleared a: pull request #7 was merged:" "prune: a merged pull request is cleared"
pr_json owner repo 7 OPEN main "$A1"
run "$CHECKOUT" add '#7'
pr_json owner repo 7 MERGED release "$A1"
run "$CHECKOUT" prune
check "$RC:$(ls "$SETS/default")" "0:a" "prune: a pull request merged into another branch is kept"
pr_json owner repo 7 OPEN main "$A1"

# feat-c lands on main; the tag v1's commit does not.
fresh
MAIN=$(git -C "$WORK" rev-parse main)
run "$CHECKOUT" add origin/feat-c v1
git -C "$REMOTES/owner/repo.git" update-ref refs/heads/main "$SEE"
run "$CHECKOUT" prune
check "$RC:$OUT:$(ls "$SETS/default")" "0:cleared see: branch origin/feat-c is on the default branch of github.com/owner/repo:a" \
  "prune: a branch on the default branch is cleared, a tag off it is kept"
check "$(git -C "$CACHES/default/github.com/owner/repo.git" rev-parse refs/cr/default)" "$SEE" \
  "prune: the default branch is fetched into the cache"
git -C "$REMOTES/owner/repo.git" update-ref refs/heads/main "$MAIN"

fresh
run "$CHECKOUT" add '#8' v1
echo 1 >"$SANDBOX/gh.rc"
run "$CHECKOUT" prune
check "$RC:$OUT:$(entries "$SETS/default")" "0::a b " "prune, gh unreachable: exit 0, everything kept"
check_contains "$ERR" "every override was kept" "prune, gh unreachable: a warning"
rm "$SANDBOX/gh.rc"
run "$CHECKOUT" clear
run "$CHECKOUT" add v1
mv "$REMOTES/owner/repo.git" "$REMOTES/owner/gone.git"
run "$CHECKOUT" prune
check "$RC:$OUT:$(ls "$SETS/default")" "0::a" "prune, the remote unreachable: exit 0, everything kept"
check_contains "$ERR" "cannot fetch the default branch of github.com/owner/repo" "prune, the remote unreachable: a warning"
mv "$REMOTES/owner/gone.git" "$REMOTES/owner/repo.git"

echo
if [ "$FAILURES" -eq 0 ]; then
  echo "all passed"
else
  echo "$FAILURES failed"
  exit 1
fi
