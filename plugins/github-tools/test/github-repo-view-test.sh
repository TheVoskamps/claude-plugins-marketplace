#!/usr/bin/env bash
#
# github-repo-view-test.sh -- drive plugins/github-tools/bin/github-repo-view
# under the bash 3.2 macOS ships, with a stub gh and a stub ssh first on
# PATH and the real github-ref: the repository gh is asked about for each
# origin shape and each repository form, --json and --jq passed through,
# gh's stdout relayed as it is, and every exit status.
#
# Needs git on PATH. Reaches no network.
#
# Usage: github-repo-view-test.sh    (exit 0 when every case passes)

set -uo pipefail

TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BIN="$(cd "$TEST_DIR/../bin" && pwd)"
VIEW="$BIN/github-repo-view"
SANDBOX="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/github-repo-view-test.XXXXXX")" && pwd -P)"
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

export GIT_CEILING_DIRECTORIES="$SANDBOX"

# The stub gh appends its arguments, one line per call, to
# $SANDBOX/gh.calls. It answers github-ref's resolving call,
# `repo view <https-url> --json url --jq .url`, with the contents of
# $SANDBOX/gh.url, or when that file is absent with <https-url> without
# `.git`. Every other call prints $SANDBOX/gh.out as it is and exits with
# the status in $SANDBOX/gh.rc, 0 when absent, saying so on stderr when
# non-zero.
mkdir -p "$SANDBOX/bin"
cat >"$SANDBOX/bin/gh" <<EOF
#!/bin/sh
printf '%s\n' "\$*" >>"$SANDBOX/gh.calls"
case "\$3:\$5" in
  https://*:url)
    if [ -f "$SANDBOX/gh.url" ]; then cat "$SANDBOX/gh.url"; else echo "\${3%.git}"; fi
    exit 0
    ;;
esac
rc=\$(cat "$SANDBOX/gh.rc" 2>/dev/null || echo 0)
if [ "\$rc" -ne 0 ]; then echo "stub gh: refused" >&2; exit "\$rc"; fi
cat "$SANDBOX/gh.out"
EOF
# The stub ssh answers `-G -- <host>` as `ssh -G` does, naming github.com
# for the alias github-work and <host> itself otherwise, and failing for
# the alias broken-alias.
cat >"$SANDBOX/bin/ssh" <<EOF
#!/bin/sh
case "\$3" in
  github-work) h=github.com ;;
  broken-alias)
    echo 'stub ssh: bad configuration' >&2
    exit 255
    ;;
  *) h=\$3 ;;
esac
printf 'host %s\nuser git\nhostname %s\nport 22\n' "\$3" "\$h"
EOF
chmod +x "$SANDBOX/bin/gh" "$SANDBOX/bin/ssh"

REPO="$SANDBOX/repo"
git init -q "$REPO"
git -C "$REPO" remote add origin https://github.com/acme/widgets.git
NO_ORIGIN="$SANDBOX/no-origin"
git init -q "$NO_ORIGIN"

# view [--dir <dir>] [--path <PATH>] <arg>... -- run github-repo-view from
# <dir>, $REPO by default; leaves OUT, ERR, RC and VIEWS, the gh calls
# other than github-ref's resolving one.
view() {
  local dir=$REPO path="$SANDBOX/bin:$BIN:$PATH"
  while :; do
    case "${1-}" in
      --dir) dir=$2 ;;
      --path) path=$2 ;;
      *) break ;;
    esac
    shift 2
  done
  rm -f "$SANDBOX/gh.calls"
  # The x keeps gh's own trailing newlines in OUT.
  OUT=$(
    cd "$dir" && PATH="$path" /bin/bash "$VIEW" "$@" 2>"$SANDBOX/stderr"
    rc=$?
    printf x
    exit "$rc"
  )
  RC=$?
  OUT=${OUT%x}
  ERR=$(cat "$SANDBOX/stderr")
  VIEWS=$(grep -v -e ' --json url --jq .url$' "$SANDBOX/gh.calls" 2>/dev/null)
}

printf '{"name":"widgets"}\n' >"$SANDBOX/gh.out"

# --- the checkout's repository ----------------------------------------------
view --json name
check "$RC|$OUT|$ERR" '0|{"name":"widgets"}
|' "no repository: exit 0 with gh's stdout"
check "$VIEWS" "repo view github.com/acme/widgets --json name" "no repository: gh is asked about origin's repository"

git -C "$REPO" remote add upstream https://github.com/upstream/upstream-repo.git
git -C "$REPO" config remote.upstream.gh-resolved base
view --json name
check "$VIEWS" "repo view github.com/acme/widgets --json name" \
  "gh's default repository is upstream's: gh is asked about origin's repository"

for url in git@github-work:acme/widgets.git ssh://git@github-work:22/acme/widgets.git; do
  git -C "$REPO" remote set-url origin "$url"
  view --json name
  check "$RC|$VIEWS" "0|repo view github.com/acme/widgets --json name" \
    "ssh alias origin $url: gh is asked on the alias's real host"
done

git -C "$REPO" remote set-url origin git@broken-alias:acme/widgets.git
view --json name
check "$RC|$OUT|$ERR|$VIEWS" "1||stub ssh: bad configuration
github-ref: ssh -G broken-alias failed (exit 255)
github-repo-view: github-ref origin failed (exit 1)|" \
  "ssh -G failing for origin's host: exit 1 below ssh's and github-ref's errors, no gh repo view"

git -C "$REPO" remote set-url origin https://tenant.ghe.com/mobilize/app.git
view --json name
check "$RC|$VIEWS" "0|repo view tenant.ghe.com/mobilize/app --json name" \
  "enterprise origin: gh is asked on origin's host"
git -C "$REPO" remote set-url origin https://github.com/acme/widgets.git

# --- a repository given -----------------------------------------------------
for form in 'gadgets|github.com/acme/gadgets' 'other/thing|github.com/other/thing' \
  'tenant.ghe.com/mobilize/app|tenant.ghe.com/mobilize/app' \
  'https://tenant.ghe.com/mobilize/app/|tenant.ghe.com/mobilize/app'; do
  view "${form%%|*}" --json name
  check "$RC|$VIEWS" "0|repo view ${form#*|} --json name" "repository ${form%%|*}: gh is asked about ${form#*|}"
done

view --dir "$NO_ORIGIN" tenant.ghe.com/mobilize/app --json name
check "$RC|$(cat "$SANDBOX/gh.calls")" "0|repo view tenant.ghe.com/mobilize/app --json name" \
  "a full repository outside a resolvable checkout: one gh call, no resolving"

view --json name -- github.com/acme/-dash
check "$RC|$VIEWS" "0|repo view github.com/acme/-dash --json name" "a repository after --"

# --- --json and --jq pass through ------------------------------------------
view --json 'owner,name' --jq '.owner.login + "/" + .name'
check "$VIEWS" 'repo view github.com/acme/widgets --json owner,name --jq .owner.login + "/" + .name' \
  "--json and --jq reach gh unchanged"
view --jq .name --json name github.com/acme/widgets
check "$VIEWS" "repo view github.com/acme/widgets --json name --jq .name" "options in any order around the repository"

printf 'first\n\n  second' >"$SANDBOX/gh.out"
view --json name
check "$RC|$OUT" "0|first

  second" "gh's stdout is relayed byte for byte"

# --- failures ---------------------------------------------------------------
echo 1 >"$SANDBOX/gh.rc"
view --json name
check "$RC|$OUT|$ERR" "1||stub gh: refused
github-repo-view: gh repo view github.com/acme/widgets failed (exit 1)" \
  "gh fails: exit 1, gh's stderr above the script's line"
rm -f "$SANDBOX/gh.rc"

for args in '' '--jq .name' '--json' '--json a --json b' '--json a --jq b --jq c' '--repo x --json a' \
  'a b --json n' 'a --json n -- b' '-x --json n'; do
  read -r -a argv <<<"$args"
  view ${argv[@]+"${argv[@]}"}
  check "$RC|$OUT|$([ -e "$SANDBOX/gh.calls" ] && echo gh)" "2||" "usage '$args': exit 2, no gh call"
done
view --jq .name
check "$ERR" "github-repo-view: \`--json\` is required. usage: github-repo-view [<repo>] --json <fields> [--jq <expr>]" \
  "usage: no --json is named"

for form in 'github.com/-acme/widgets|part|owner|-acme' 'bad_host/acme/widgets|part|host|bad_host' \
  'github.com/acme/..|part|repo|..' 'https://github.com/-acme/widgets|part|owner|-acme' 'a/b/c/d|shape' \
  '..|part|repo|..' 'acme/..|part|repo|..'; do
  target=${form%%|*}
  view "$target" --json name
  check "$RC|$OUT|$ERR|$VIEWS" "2||github-repo-view: github-ref refuses the repository $target: ${form#*|}|" \
    "repository '$target' refused: exit 2 naming it, no gh repo view"
done

view --dir "$NO_ORIGIN" --json name
check "$RC|$OUT|$ERR" "3||error: No such remote 'origin'
github-repo-view: no repository was given, and the checkout's repository did not resolve" \
  "no repository and no origin: exit 3 below git's error"
view --dir "$NO_ORIGIN" gadgets --json name
check "$RC|$OUT|$VIEWS" "3||" "a short form and no origin: exit 3, no gh repo view"

echo https://github.com/-acme/widgets >"$SANDBOX/gh.url"
view --json name
check "$RC|$OUT|$ERR|$VIEWS" \
  "2||github-repo-view: github-ref refuses the checkout's repository: https://github.com/-acme/widgets|-acme|" \
  "origin resolves to a refused repository: exit 2, no gh repo view"
for target in gadgets acme/gadgets; do
  view "$target" --json name
  check "$RC|$OUT|$ERR|$VIEWS" \
    "2||github-repo-view: github-ref refuses the checkout's repository, which $target resolves through: part|owner|-acme|" \
    "short form '$target' through a refused origin: exit 2 naming the checkout's repository, no gh repo view"
done
view .. --json name
check "$RC|$OUT|$ERR|$VIEWS" "2||github-repo-view: github-ref refuses the repository ..: part|repo|..|" \
  "a refused short form and a refused origin: exit 2 naming the short form"
view github.com/acme/gadgets --json name
check "$RC|$VIEWS" "0|repo view github.com/acme/gadgets --json name" "a full form ignores a refused origin"
rm -f "$SANDBOX/gh.url"

mkdir -p "$SANDBOX/noref"
ln -s "$SANDBOX/bin/gh" "$SANDBOX/noref/gh"
view --path "$SANDBOX/noref:/usr/bin:/bin" --json name
check "$RC|$OUT|$ERR" "1||github-repo-view: github-ref is not on PATH; enable the github-tools plugin" \
  "no github-ref on PATH: exit 1 naming github-ref"

if [ "$FAILURES" -ne 0 ]; then
  echo "$FAILURES failure(s)"
  exit 1
fi
echo "all passed"
