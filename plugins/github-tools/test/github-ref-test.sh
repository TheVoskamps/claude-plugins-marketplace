#!/usr/bin/env bash
#
# github-ref-test.sh -- drive plugins/github-tools/bin/github-ref under the
# bash 3.2 macOS ships, with a stub gh, a stub ssh and a stub sleep first on
# PATH: every item and repository form, every part rule, --type, --in and
# --prefix, `name`, exit 1 for each prerequisite missing from PATH, exits 2
# and 3 with nothing on stderr, gh's retries and
# its last error on stderr when it keeps failing, the locale case, and
# `origin` for each URL shape, an ssh alias, a second remote and each exit.
#
# Needs git on PATH. Reaches no network.
#
# Usage: github-ref-test.sh    (exit 0 when every case passes)

set -uo pipefail

TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REF="$TEST_DIR/../bin/github-ref"
SANDBOX="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/github-ref-test.XXXXXX")" && pwd -P)"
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
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t

# The stub gh appends its arguments, one line per call, to
# $SANDBOX/gh.calls and prints the contents of $SANDBOX/gh.url, or when
# that file is absent the https:// URL `repo view` was given, without
# `.git`, or https://github.com/upstream/upstream-repo when it was given
# none, as a real gh can pick a fork's `upstream`; it exits with the status
# in $SANDBOX/gh.rc, 0 when absent, saying so on stderr when non-zero.
mkdir -p "$SANDBOX/bin"
cat >"$SANDBOX/bin/gh" <<EOF
#!/bin/sh
printf '%s\n' "\$*" >>"$SANDBOX/gh.calls"
rc=\$(cat "$SANDBOX/gh.rc" 2>/dev/null || echo 0)
if [ "\$rc" -ne 0 ]; then echo "stub gh: refused" >&2; exit "\$rc"; fi
case "\$3" in
  https://*) u=\${3%.git} ;;
  *) u=https://github.com/upstream/upstream-repo ;;
esac
if [ -f "$SANDBOX/gh.url" ]; then cat "$SANDBOX/gh.url"; else echo "\$u"; fi
EOF
# The stub ssh answers `-G -- <host>` as `ssh -G` does, naming github.com
# for the alias github-work, ssh.github.com for the alias github-443, and
# <host> itself otherwise; it logs each call to $SANDBOX/ssh.calls and exits
# with the status in $SANDBOX/ssh.rc, 0 when absent, writing an error to
# stderr when that file is present. With $SANDBOX/ssh.nohost present it
# prints no hostname line.
cat >"$SANDBOX/bin/ssh" <<EOF
#!/bin/sh
printf '%s\n' "\$*" >>"$SANDBOX/ssh.calls"
[ ! -e "$SANDBOX/ssh.rc" ] || echo 'stub ssh: refused' >&2
case "\$3" in
  github-work) h=github.com ;;
  github-443) h=ssh.github.com ;;
  *) h=\$3 ;;
esac
if [ -e "$SANDBOX/ssh.nohost" ]; then
  printf 'host %s\nuser git\nport 22\n' "\$3"
else
  printf 'host %s\nuser git\nhostname %s\nport 22\n' "\$3" "\$h"
fi
exit "\$(cat "$SANDBOX/ssh.rc" 2>/dev/null || echo 0)"
EOF
# The stub sleep appends its argument to $SANDBOX/sleeps, so the retry
# schedule costs nothing.
cat >"$SANDBOX/bin/sleep" <<EOF
#!/bin/sh
printf '%s\n' "\$1" >>"$SANDBOX/sleeps"
EOF
chmod +x "$SANDBOX/bin/gh" "$SANDBOX/bin/ssh" "$SANDBOX/bin/sleep"

REPO="$SANDBOX/repo"
git init -q "$REPO"
git -C "$REPO" remote add origin git@github.com:acme/widgets.git
NO_ORIGIN="$SANDBOX/no-origin"
git init -q "$NO_ORIGIN"
PLAIN="$SANDBOX/plain"
mkdir -p "$PLAIN"

# ref [--dir <dir>] <arg>... -- run github-ref from <dir>, $REPO by
# default; leaves OUT, ERR, RC and GH (gh's calls).
ref() {
  local dir=$REPO
  if [ "${1-}" = --dir ]; then
    dir=$2
    shift 2
  fi
  rm -f "$SANDBOX/gh.calls" "$SANDBOX/ssh.calls" "$SANDBOX/sleeps"
  OUT=$(cd "$dir" && PATH="$SANDBOX/bin:$PATH" /bin/bash "$REF" "$@" 2>"$SANDBOX/stderr")
  RC=$?
  ERR=$(cat "$SANDBOX/stderr")
  GH=$(cat "$SANDBOX/gh.calls" 2>/dev/null)
  SLEEPS=$(cat "$SANDBOX/sleeps" 2>/dev/null | tr '\n' ' ')
}

# gh_fails <label> <arg>... -- with gh failing on every call: exit 3,
# nothing on stdout, gh's error on stderr, after three gh calls ten
# seconds apart.
gh_fails() {
  local label=$1
  shift
  ref "$@"
  check "$RC|$OUT|$ERR" "3||stub gh: refused" "$label: exit 3 with gh's error"
  check "$(printf '%s\n' "$GH" | grep -c '^repo view ')|$SLEEPS" "3|10 10 " \
    "$label: gh tried three times, ten seconds apart"
}

# accepts <expected line> <arg>... -- exit 0 with exactly that one line,
# nothing on stderr.
accepts() {
  local want=$1
  shift
  ref "$@"
  check "$RC|$OUT|$ERR" "0|$want|" "accepts $*"
}

# refuses <status> <arg>... -- that status and nothing on stderr. Stdout is
# the reason line `shape` for `item` and `repo` refused with 2, and empty
# otherwise.
refuses() {
  local want=$1 sub=${2-} why=
  shift
  [ "$sub" != --dir ] || sub=${3-}
  case "$want:$sub" in 2:item | 2:repo) why=shape ;; esac
  ref "$@"
  check "$RC|$OUT|$ERR" "$want|$why|" "refuses $* with $want"
}

# git_fails <dir> <arg>... -- run from <dir>, where git cannot read the
# origin: exit 3, nothing on stdout, git's error on stderr.
NO_REMOTE_ERR="error: No such remote 'origin'"
NO_REPO_ERR="fatal: not a git repository (or any of the parent directories): .git"
git_fails() {
  local dir=$1 want=$NO_REMOTE_ERR
  shift
  [ "$dir" != "$PLAIN" ] || want=$NO_REPO_ERR
  ref --dir "$dir" "$@"
  check "$RC|$OUT|$ERR" "3||$want" "refuses $* from ${dir##*/} with 3 and git's error"
}

# refuses_part <kind>|<value> <arg>... -- exit 2 with the one stdout line
# part|<kind>|<value> and nothing on stderr.
refuses_part() {
  local want=$1
  shift
  ref "$@"
  check "$RC|$OUT|$ERR" "2|part|$want|" "refuses $* naming part $want"
}

IN=(--in ghe.example.com/corp/tools)

check "$([ -x "$REF" ] && echo yes)" "yes" "bin/github-ref is executable"

# --- item: every form, under --in -----------------------------------------
accepts "ghe.example.com|corp|tools|7|issue" item --type issue "${IN[@]}" 7
accepts "ghe.example.com|corp|tools|7|issue" item --type issue "${IN[@]}" '#7'
accepts "ghe.example.com|corp|tools|7|pr" item --type pr "${IN[@]}" '#7'
accepts "ghe.example.com|corp|tools|007|issue" item --type issue "${IN[@]}" 007
accepts "ghe.example.com|corp|other|7|issue" item --type issue "${IN[@]}" other#7
accepts "ghe.example.com|octo|lib|7|issue" item --type issue "${IN[@]}" octo/lib#7
accepts "h.example|o|r|7|issue" item --type issue "${IN[@]}" h.example/o/r#7
accepts "h.example|o|r|7|issue" item --type issue "${IN[@]}" h.example/o/r/#7
accepts "ghe.example.com|corp|other|7|issue" item --type issue "${IN[@]}" other/#7
accepts "ghe.example.com|octo|lib|7|issue" item --type issue "${IN[@]}" octo/lib/#7
accepts "h.example|o|r|7|issue" item --type issue "${IN[@]}" https://h.example/o/r#7
accepts "h.example|o|r|7|issue" item --type issue "${IN[@]}" https://h.example/o/r/#7
accepts "h.example|o|r|7|pr" item --type pr "${IN[@]}" https://h.example/o/r#7
# At most one / stands between a repository and its #, the URL form's own
# trailing / counting as that one.
for bad in https://h.example/o/r//#7 h.example/o/r//#7 octo/lib//#7 other//#7; do
  refuses 2 item --type issue "${IN[@]}" "$bad"
done
accepts "h.example|o|r|7|issue" item --type issue "${IN[@]}" https://h.example/o/r/issues/7
accepts "h.example|o|r|7|issue" item --type issue "${IN[@]}" https://h.example/o/r/issues/7/
accepts "h.example|o|r|7|pr" item --type pr "${IN[@]}" https://h.example/o/r/pull/7
accepts "h.example|o|r|7|pr" item --type pr "${IN[@]}" https://h.example/o/r/pull/7/
accepts "ghe.example.com|corp|-b|7|issue" item --type issue "${IN[@]}" -b#7
accepts "ghe.example.com|corp|tools|7|issue" item --type issue "${IN[@]}" -- 7
accepts "ghe.example.com|corp|.b_|7|issue" item "${IN[@]}" --type issue -- .b_#7
check "$GH" "" "item: a reference resolved under --in makes no gh call"

# --prefix: <P>N only under that P, and N and #N still.
accepts "ghe.example.com|corp|tools|7|issue" item --type issue "${IN[@]}" --prefix GH- GH-7
accepts "ghe.example.com|corp|tools|7|issue" item --type issue "${IN[@]}" --prefix GH- 7
accepts "ghe.example.com|corp|tools|7|issue" item --type issue "${IN[@]}" --prefix GH- '#7'
accepts "ghe.example.com|corp|tools|7|issue" item --type issue "${IN[@]}" --prefix '' 7
accepts "ghe.example.com|corp|other|7|issue" item --type issue "${IN[@]}" --prefix other other#7
accepts "ghe.example.com|corp|tools|77|issue" item --type issue "${IN[@]}" --prefix 7 77
refuses 2 item --type issue "${IN[@]}" GH-7
refuses 2 item --type issue "${IN[@]}" --prefix XY- GH-7
accepts "ghe.example.com|corp|GH-|7|issue" item --type issue "${IN[@]}" --prefix GH- GH-#7

# --type.
refuses 2 item "${IN[@]}" 7
refuses 2 item --type commit "${IN[@]}" 7
refuses 2 item --type issue "${IN[@]}" https://h.example/o/r/pull/7
refuses 2 item --type pr "${IN[@]}" https://h.example/o/r/issues/7
refuses 2 item --type pr --in h.example/o/r https://h.example/o/r/commits/7

# Malformed items, none reaching gh.
for bad in '' x 7x -7 '#' '#x' other# other#x other#-7 a//b#7 /a/b#7 a/b/c/d#7 \
  /#7 //#7 other//#7 octo/lib//#7 h.example/o/r//#7 https://h.example/o#7 https://h.example/o/r/x#7 \
  https://h.example/o/r//#7 https://github.com/octo/lib/issues/x https://github.com/octo/issues/7 \
  https://github.com/a/b/c/issues/7 http://github.com/octo/lib/issues/7 https://github.com//lib/issues/7 \
  https://github.com/octo/lib/issues/7// https://github.com/a/b/c#7 'https://github.com/octo/lib/issues/7#x'; do
  refuses 2 item --type issue "$bad"
  check "$GH" "" "item \`$bad\`: no gh call"
done
# A form's shape with a part the part rules refuse names the part.
for case in '##7|repo|#' 'a#b#7|repo|a#b' 'a b#7|repo|a b' 'o/r+s#7|repo|r+s' '-o/r#7|owner|-o' \
  'h_x.example/o/r#7|host|h_x.example' 'h.example/o/r+s/#7|repo|r+s' 'https://h.example/o/../#7|repo|..' \
  'https://h_x.example/o/r/issues/7|host|h_x.example' 'https://h.example/o--p/r/pull/7/|owner|o--p'; do
  type=issue
  case "$case" in */pull/*) type='pr' ;; esac
  refuses_part "${case#*|}" item --type "$type" "${case%%|*}"
  check "$GH" "" "item \`${case%%|*}\`: no gh call"
done
# A part holding a newline matches no form, so the reason line stays one line.
for bad in $'h.example/o\np/r#7' $'h\n.example/o/r#7' $'h.example/o/r\ns#7' $'https://h\n.example/o/r/issues/7'; do
  refuses 2 item --type issue "${IN[@]}" "$bad"
done

# --- repo: every form ------------------------------------------------------
accepts "ghe.example.com|corp|r" repo "${IN[@]}" r
accepts "ghe.example.com|o|r" repo "${IN[@]}" o/r
accepts "h.example|o|r" repo "${IN[@]}" h.example/o/r
accepts "h.example|o|r" repo "${IN[@]}" https://h.example/o/r
accepts "h.example|o|r" repo "${IN[@]}" https://h.example/o/r/
accepts "h.example|o|r" repo h.example/o/r
check "$GH" "" "repo: a reference naming every part makes no gh call"
# One trailing / is ignored on the URL form only.
for bad in '' / o//r /r a/b/c/d http://h.example/o/r https://h.example/o https://h.example/o/r/x \
  h.example//r r/ o/r/ h.example/o/r/ https://h.example/o/r// https://h.example//r https:// https:///; do
  refuses 2 repo "${IN[@]}" "$bad"
done
refuses_part 'repo|r#7' repo "${IN[@]}" 'o/r#7'
refuses_part 'repo|r+s' repo "${IN[@]}" https://h.example/o/r+s/
refuses_part 'owner|-o' repo "${IN[@]}" -o/r
refuses 2 repo --type issue "${IN[@]}" r
refuses 2 repo --prefix '#' "${IN[@]}" r
refuses 2 repo "${IN[@]}" a b
for bad in $'o\np/r' $'h\n.example/o/r' $'https://h.example/o/r\ns'; do
  refuses 2 repo "${IN[@]}" "$bad"
done

# --- no other subcommand ---------------------------------------------------
refuses 2 find --type pr
refuses 2 bogus
refuses 2

# --- name -------------------------------------------------------------------
accepts "" name my_repo.js
accepts "" name -- -b
refuses 2 name .
refuses 2 name 'a/b'
refuses 2 name "${IN[@]}" r
refuses 2 name

# --- the part rules -------------------------------------------------------
O39=ooooooooooooooooooooooooooooooooooooooo
R100=rrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrr
L63=hhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhh
for owner in a a-b-c My-Org mona-cat_octo a_1 "$O39" "${O39%oo}_x"; do
  accepts "h.example|$owner|r" repo "h.example/$owner/r"
done
for owner in -a a- a--b a_ _a a_b_c a_b-c a-_b a.b 'a+b' "${O39}o" "${O39%o}_xx"; do
  refuses_part "owner|$owner" repo "h.example/$owner/r"
done
for name in r -r .r r. a_b.c-d "$R100"; do
  accepts "h.example|o|$name" repo "h.example/o/$name"
done
for name in . .. "${R100}r" 'a+b' 'a@b'; do
  refuses_part "repo|$name" repo "h.example/o/$name"
done
LONG_HOST="$L63.$L63.$L63.${L63%hhhhhhhhhhhhh}x.com"
for host in h h-1.example.com "$L63.example.com" "$LONG_HOST"; do
  accepts "$host|o|r" repo "$host/o/r"
done
for host in -h.example h-.example h..example h.example. .h.example h_x.example "${L63}h.example" "a$LONG_HOST"; do
  refuses_part "host|$host" repo "$host/o/r"
done

# A non-ASCII letter is refused under a UTF-8 locale as under C, in every
# part.
for locale in C en_US.UTF-8; do
  for case in "h.example/caf"$'\xc3\xa9'"/r|owner|caf"$'\xc3\xa9' "h.example/o/caf"$'\xc3\xa9'"|repo|caf"$'\xc3\xa9' \
    "caf"$'\xc3\xa9'".example/o/r|host|caf"$'\xc3\xa9'".example"; do
    bad=${case%%|*}
    OUT=$(cd "$REPO" && LC_ALL=$locale PATH="$SANDBOX/bin:$PATH" /bin/bash "$REF" repo "$bad" 2>"$SANDBOX/stderr")
    check "$?|$OUT|$(cat "$SANDBOX/stderr")" "2|part|${case#*|}|" "LC_ALL=$locale: repo $bad is refused"
  done
  OUT=$(cd "$REPO" && LC_ALL=$locale PATH="$SANDBOX/bin:$PATH" /bin/bash "$REF" name caf$'\xc3\xa9' 2>&1)
  check "$?|$OUT" "2|" "LC_ALL=$locale: name café is refused"
  OUT=$(cd "$REPO" && LC_ALL=$locale PATH="$SANDBOX/bin:$PATH" /bin/bash "$REF" repo h.example/cafe/r 2>&1)
  check "$?|$OUT" "0|h.example|cafe|r" "LC_ALL=$locale: the ASCII spelling is accepted"
done

# --in must name a whole, valid repository.
for bad in o/r h.example/o/r/ https://h.example/o/r h.example/-o/r h.example/o/..; do
  refuses 2 item --type issue --in "$bad" 7
done
refuses 2 item --type issue --in '' 7
refuses 2 item --type issue --in

# --- the checkout's repository, without --in --------------------------------
accepts "github.com|acme|widgets|7|issue" item --type issue 7
check "$GH" "repo view https://github.com/acme/widgets.git --json url --jq .url" \
  "short form: the context comes from gh repo view of origin's URL"
accepts "github.com|acme|other|7|issue" item --type issue other#7
accepts "github.com|octo|lib|7|pr" item --type pr octo/lib#7
accepts "github.com|acme|other" repo other
accepts "github.com|octo|lib" repo octo/lib
accepts "h.example|o|r|7|issue" item --type issue h.example/o/r#7
check "$GH" "" "a reference naming every part makes no gh call"
refuses 2 item --type issue 'other#x'
check "$GH" "" "a malformed short form is refused before any gh call"

git_fails "$NO_ORIGIN" item --type issue 7
git_fails "$PLAIN" item --type issue other#7
check "$GH" "" "outside a work tree: no gh call"
accepts "h.example|o|r|7|issue" --dir "$PLAIN" item --type issue h.example/o/r#7
echo 1 >"$SANDBOX/gh.rc"
gh_fails "short item, gh failing" item --type issue 7
gh_fails "short repo, gh failing" repo r
rm "$SANDBOX/gh.rc"
# A short form resolved through an origin whose repository has a refused
# part names that part, or `shape` when gh's URL is no repository URL.
echo https://github.com/acme/.. >"$SANDBOX/gh.url"
refuses_part 'repo|..' item --type issue 7
refuses_part 'repo|..' repo other/r
echo https://github.com/ac_me_x/widgets >"$SANDBOX/gh.url"
refuses_part 'owner|ac_me_x' repo r
echo https://github.com/acme >"$SANDBOX/gh.url"
refuses 2 item --type issue 7
printf 'https://github.com/acme/wid\ngets\n' >"$SANDBOX/gh.url"
refuses 2 item --type issue 7
refuses 2 repo r
rm "$SANDBOX/gh.url"

# --- origin -----------------------------------------------------------------
accepts "github.com|acme|widgets" origin
check "$GH" "repo view https://github.com/acme/widgets.git --json url --jq .url" "origin: gh is given origin's URL"

for form in git@github.com:acme/widgets.git org-1@github.com:acme/widgets.git github.com:acme/widgets.git \
  ssh://git@github.com/acme/widgets.git ssh://git@github.com:22/acme/widgets.git \
  git+ssh://git@github.com/acme/widgets.git ssh+git://git@github.com/acme/widgets.git \
  https://user@github.com/acme/widgets.git https://github.com/acme/widgets; do
  git -C "$REPO" remote set-url origin "$form"
  ref origin
  check "$RC|$OUT" "0|github.com|acme|widgets" "origin $form: resolves"
  check "$GH" "repo view https://github.com/acme/widgets${form##*widgets} --json url --jq .url" \
    "origin $form: gh is given its https:// form"
done

for form in git@github-work:acme/widgets.git ssh://git@github-work:22/acme/widgets.git \
  git+ssh://git@github-work/acme/widgets.git ssh+git://git@github-work/acme/widgets.git \
  git@github-443:acme/widgets.git; do
  git -C "$REPO" remote set-url origin "$form"
  ref origin
  check "$RC|$OUT" "0|github.com|acme|widgets" "ssh alias origin $form: the alias's real host"
done
check "$(cat "$SANDBOX/ssh.calls")" "-G -- github-443" "ssh alias origin: ssh -G is asked about the origin's host alone"

git -C "$REPO" remote set-url origin https://github-work/acme/widgets.git
ref origin
check "$RC|$OUT|$([ -e "$SANDBOX/ssh.calls" ] && echo ssh)" "0|github-work|acme|widgets|" \
  "https origin: no ssh call, its host as written"

git -C "$REPO" remote set-url origin git@github-work:acme/widgets.git
echo 255 >"$SANDBOX/ssh.rc"
ref origin
check "$RC|$OUT|$ERR|$GH" "1||stub ssh: refused
github-ref: ssh -G github-work failed (exit 255)|" \
  "ssh -G fails: exit 1 below ssh's error, and no gh call"
rm "$SANDBOX/ssh.rc"
touch "$SANDBOX/ssh.nohost"
ref origin
check "$RC|$OUT|$ERR|$GH" "1||github-ref: ssh -G github-work reported no hostname|" \
  "ssh -G reports no hostname: exit 1 saying so, and no gh call"
ref item --type pr 7
check "$RC|$OUT|$ERR" "1||github-ref: ssh -G github-work reported no hostname" \
  "a short form through an ssh origin whose host ssh reports no hostname for: exit 1"
rm "$SANDBOX/ssh.nohost"
git -C "$REPO" remote set-url origin git@github.com:acme/widgets.git

# Each prerequisite missing from PATH: exit 1 naming it, before any
# argument is read, whichever subcommand, and nothing on stdout. PATH holds
# only links to the tools the case keeps.
mkdir -p "$SANDBOX/prereq"
for missing in git gh ssh "git gh ssh"; do
  rm -f "$SANDBOX/prereq/"*
  want=
  for tool in git gh ssh; do
    case " $missing " in
      *" $tool "*) want="${want:+$want
}github-ref: $tool is not on PATH" ;;
      *) ln -s "$(PATH="$SANDBOX/bin:$PATH" command -v "$tool")" "$SANDBOX/prereq/$tool" ;;
    esac
  done
  for args in "name widgets" "origin" "bogus"; do
    # shellcheck disable=SC2086
    OUT=$(cd "$REPO" && PATH="$SANDBOX/prereq" /bin/bash "$REF" $args 2>"$SANDBOX/stderr")
    RC=$?
    check "$RC|$OUT|$(cat "$SANDBOX/stderr")" "1||$want" "$missing not on PATH, $args: exit 1 naming it"
  done
done

# A second remote: gh asked with no URL would pick `upstream`.
git -C "$REPO" remote add upstream git@github.com:upstream/upstream-repo.git
accepts "github.com|acme|widgets" origin
accepts "github.com|acme|widgets|7|issue" item --type issue 7
git -C "$REPO" remote remove upstream

echo https://github.com/acme/widgets/ >"$SANDBOX/gh.url"
accepts "github.com|acme|widgets" origin
rm "$SANDBOX/gh.url"

git_fails "$NO_ORIGIN" origin
git_fails "$PLAIN" origin
check "$GH" "" "origin outside a work tree: no gh call"
echo 1 >"$SANDBOX/gh.rc"
gh_fails "origin, gh failing" origin
rm "$SANDBOX/gh.rc"
# gh failing twice, then answering: resolved, nothing on stderr.
cat >"$SANDBOX/bin/gh-flaky" <<EOF
#!/bin/sh
n=\$(cat "$SANDBOX/gh.flaky" 2>/dev/null || echo 0)
echo \$((n + 1)) >"$SANDBOX/gh.flaky"
if [ "\$n" -lt 2 ]; then echo "stub gh: transient" >&2; exit 1; fi
exec "$SANDBOX/bin/gh-real" "\$@"
EOF
chmod +x "$SANDBOX/bin/gh-flaky"
mv "$SANDBOX/bin/gh" "$SANDBOX/bin/gh-real"
mv "$SANDBOX/bin/gh-flaky" "$SANDBOX/bin/gh"
ref origin
check "$RC|$OUT|$ERR|$SLEEPS" "0|github.com|acme|widgets||10 10 " "origin, gh failing twice then answering: resolved"
mv "$SANDBOX/bin/gh-real" "$SANDBOX/bin/gh"
rm "$SANDBOX/gh.flaky"
# gh answering with nothing: exit 3, saying so.
: >"$SANDBOX/gh.url"
ref origin
check "$RC|$OUT|$ERR" "3||github-ref: gh repo view https://github.com/acme/widgets.git returned no URL" \
  "origin, gh answering with nothing: exit 3, saying so"
rm "$SANDBOX/gh.url"
refuses 2 origin x
refuses 2 origin --in h.example/o/r

# A refused part: one stdout line, the URL and the part, nothing on stderr.
for case in "https://github.com/acme/..|.." "https://github.com/ac%20me/widgets|ac%20me" \
  "https://github.com/acme/widgets/extra|widgets/extra" "https://-h.example/acme/widgets|-h.example" \
  "https://github.com/acme|https://github.com/acme" "https://github.com/acme/|https://github.com/acme/" \
  "https://github.com/acme/widgets//|widgets/" \
  "http://github.com/acme/widgets|http://github.com/acme/widgets"; do
  echo "${case%|*}" >"$SANDBOX/gh.url"
  ref origin
  check "$RC|$OUT|$ERR" "2|$case|" "origin returning ${case%|*}: exit 2 naming the part"
done
rm "$SANDBOX/gh.url"

# --- usage ------------------------------------------------------------------
refuses 2
refuses 2 nope 7
refuses 2 item --type
refuses 2 item --type issue "${IN[@]}" 7 8

echo
if [ "$FAILURES" -eq 0 ]; then
  echo "all passed"
else
  echo "$FAILURES failed"
  exit 1
fi
