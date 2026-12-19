#!/usr/bin/env bash
#
# cr-test.sh -- drive plugins/cc-tools/bin/cr, hooks/cr-resolver and
# hooks/cr-deploy.sh under the bash 3.2 macOS ships, with HOME,
# XDG_CONFIG_HOME and XDG_STATE_HOME pointed at scratch directories and a
# stub claude, a stub gh, a stub ssh, a stub security and a stub sleep
# first on PATH -- and, for the config cases, a yq spy that records its
# calls and runs the real yq, or one of two fake yqs that are not mikefarah
# v4+, ahead of them -- and the stub claude's plugin list naming this
# checkout's github-tools and cc-tools, and for the override cases a stub
# cc-tools whose cr-plugin-override records its calls: cr's argument
# handling, repo detection, the .git it creates and removes outside a repo,
# on a signal too, repository identity, ssh host aliases included, settings
# layers and their merge, its refusals, a missing or disabled github-tools
# among them, GIT_CONFIG_GLOBAL, --as and the config directory, the refusal of
# an inherited CLAUDE_CONFIG_DIR, --as and the account's gh token, the config
# and its refusals, --design, the issue flags, their naming run and their
# prompts, the plugin overrides -- prune, the listing, the confirmation,
# --plugin-dir, the flags and the tools taken from the set -- and exit
# status; the resolver's exec of the enabled cc-tools or of the set's, its
# --as and override flags, behind --design and --name-prefix too, its
# refusals and its failed execs; and the deploy hook's missing,
# differing, current and unwritable targets and its unset or empty HOME.
#
# Needs git, jq and mikefarah yq v4+ on PATH, and
# plugins/github-tools/bin/github-ref in the same checkout. Reaches no
# network.
#
# Usage: cr-test.sh    (exit 0 when every case passes)

set -uo pipefail

TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CR="$TEST_DIR/../bin/cr"
RESOLVER="$TEST_DIR/../hooks/cr-resolver"
DEPLOY="$TEST_DIR/../hooks/cr-deploy.sh"
HOOKS_JSON="$TEST_DIR/../hooks/hooks.json"
# Resolved with pwd -P because the stub claude reports its directory that
# way, and the pwd= checks compare the two; TMPDIR can sit under a symlink.
SANDBOX="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/cr-test.XXXXXX")" && pwd -P)"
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

# check_lacks <actual> <substring> <label>: the negation of
# check_contains.
check_lacks() {
  case "$1" in
    *"$2"*)
      echo "FAIL  $3"
      echo "      expected not to contain: $2"
      echo "      actual:                  $1"
      FAILURES=$((FAILURES + 1))
      ;;
    *) echo "PASS  $3" ;;
  esac
}

export HOME="$SANDBOX/home"
export XDG_CONFIG_HOME="$SANDBOX/config"
export XDG_STATE_HOME="$SANDBOX/state"
mkdir -p "$HOME"
unset GIT_CONFIG_GLOBAL CLAUDE_CONFIG_DIR GH_TOKEN
# Keeps git from finding a repo above the sandbox, which would turn the
# outside-a-repo cases into inside-a-repo ones.
export GIT_CEILING_DIRECTORIES="$SANDBOX"
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
JQ="$(command -v jq)"

# The stub claude answers `plugin list --json` with $SANDBOX/plugins.json
# and the status in $SANDBOX/list.rc, 0 when absent, saying the list broke
# on stderr when that status is not 0, and writing
# CLAUDE_CONFIG_DIR to $SANDBOX/list.ccd. A call whose first argument is
# -p is the naming run: it writes its arguments one per line to
# $SANDBOX/naming.args, its directory, CLAUDE_CONFIG_DIR and GH_TOKEN to
# $SANDBOX/naming.env, prints $SANDBOX/naming.out, or when absent a result
# of `Fix the thing` and each issue its prompt names as #N, followed by
# whitespace, as /sdlc:orchestrate-slug ends its line, prints
# $SANDBOX/naming.err on stderr, and exits with the status in
# $SANDBOX/naming.rc, 0 when absent. Any other call is a launch: it
# writes its arguments one per line to $SANDBOX/claude.args, the file each
# --settings names to $SANDBOX/claude.settings, its directory,
# GIT_CONFIG_GLOBAL, CLAUDE_CONFIG_DIR, `unset` when it is, whether
# ./.git exists, and GH_TOKEN, `unset` when it is, to $SANDBOX/claude.env,
# sends the signal named in $SANDBOX/claude.signal to its parent when that
# file exists, and then to itself -- or, when
# $SANDBOX/claude.survive exists, instead survives it, waits a second and
# appends to claude.env whether ./.git and the --settings file are still
# there -- and exits with the status in $SANDBOX/claude.rc, 0 when absent.
# It names every command by absolute path so it runs on the restricted
# PATHs below.
mkdir -p "$SANDBOX/bin"
cat >"$SANDBOX/bin/claude" <<EOF
#!/bin/sh
if [ "\$*" = "plugin list --json" ]; then
  echo "\${CLAUDE_CONFIG_DIR-unset}" >"$SANDBOX/list.ccd"
  [ ! -f "$SANDBOX/plugins.json" ] || /bin/cat "$SANDBOX/plugins.json"
  rc=\$(/bin/cat "$SANDBOX/list.rc" 2>/dev/null || echo 0)
  [ "\$rc" -eq 0 ] || echo "claude: the plugin list broke" >&2
  exit "\$rc"
fi
if [ "\$1" = -p ]; then
  : >"$SANDBOX/naming.args"
  for a in "\$@"; do printf '%s\n' "\$a" >>"$SANDBOX/naming.args"; done
  {
    echo "pwd=\$(/bin/pwd -P)"
    echo "ccd=\${CLAUDE_CONFIG_DIR-unset}"
    echo "ght=\${GH_TOKEN-unset}"
  } >"$SANDBOX/naming.env"
  if [ -f "$SANDBOX/naming.out" ]; then
    /bin/cat "$SANDBOX/naming.out"
  else
    refs=
    for w in \${2#/sdlc:orchestrate-slug }; do refs="\$refs #\${w#\#}"; done
    printf '{"type": "result", "result": "Fix the thing%s' "\$refs"
    printf '%s\n' ' \\t\\n"}'
  fi
  [ ! -f "$SANDBOX/naming.err" ] || /bin/cat "$SANDBOX/naming.err" >&2
  exit "\$(/bin/cat "$SANDBOX/naming.rc" 2>/dev/null || echo 0)"
fi
: >"$SANDBOX/claude.args"
prev=
settings=
for a in "\$@"; do
  printf '%s\n' "\$a" >>"$SANDBOX/claude.args"
  if [ "\$prev" = --settings ]; then
    /bin/cat "\$a" >>"$SANDBOX/claude.settings"
    settings=\$a
  fi
  prev=\$a
done
{
  echo "pwd=\$(/bin/pwd -P)"
  echo "gcg=\${GIT_CONFIG_GLOBAL-}"
  echo "ccd=\${CLAUDE_CONFIG_DIR-unset}"
  if [ -d .git ]; then echo "git=yes"; else echo "git=no"; fi
  echo "ght=\${GH_TOKEN-unset}"
} >"$SANDBOX/claude.env"
if [ -f "$SANDBOX/claude.signal" ]; then
  sig=\$(/bin/cat "$SANDBOX/claude.signal")
  kill -"\$sig" "\$PPID"
  if [ -f "$SANDBOX/claude.survive" ]; then
    /bin/sleep 1
    {
      if [ -d .git ]; then echo "after-git=yes"; else echo "after-git=no"; fi
      if [ -f "\$settings" ]; then echo "after-settings=yes"; else echo "after-settings=no"; fi
    } >>"$SANDBOX/claude.env"
  else
    kill -"\$sig" \$\$
  fi
fi
exit "\$(/bin/cat "$SANDBOX/claude.rc" 2>/dev/null || echo 0)"
EOF
chmod +x "$SANDBOX/bin/claude"

# The stub gh appends its arguments, one line per call, to
# $SANDBOX/gh.calls, and GH_TOKEN, `unset` when it is, to
# $SANDBOX/gh.token, prints the contents of $SANDBOX/gh.url, or when that
# file is absent the https:// URL `repo view` was given, without `.git`,
# or https://github.com/upstream/upstream-repo when it was given none, as
# a real gh can pick a fork's `upstream`, and $SANDBOX/gh.err on stderr;
# it exits with the status in $SANDBOX/gh.rc, 0 when absent. An `api` call
# with $SANDBOX/gh.api present prints that file and exits 0 instead.
cat >"$SANDBOX/bin/gh" <<EOF
#!/bin/sh
printf '%s\n' "\$*" >>"$SANDBOX/gh.calls"
echo "\${GH_TOKEN-unset}" >>"$SANDBOX/gh.token"
if [ "\$1" = api ] && [ -f "$SANDBOX/gh.api" ]; then
  /bin/cat "$SANDBOX/gh.api"
  exit 0
fi
case "\$3" in
  https://*) u=\${3%.git} ;;
  *) u=https://github.com/upstream/upstream-repo ;;
esac
if [ -f "$SANDBOX/gh.url" ]; then /bin/cat "$SANDBOX/gh.url"; else echo "\$u"; fi
[ ! -f "$SANDBOX/gh.err" ] || /bin/cat "$SANDBOX/gh.err" >&2
exit "\$(/bin/cat "$SANDBOX/gh.rc" 2>/dev/null || echo 0)"
EOF
chmod +x "$SANDBOX/bin/gh"

# The stub sleep appends its argument to $SANDBOX/sleeps, so a retry
# schedule costs nothing.
cat >"$SANDBOX/bin/sleep" <<EOF
#!/bin/sh
printf '%s\n' "\$1" >>"$SANDBOX/sleeps"
EOF
chmod +x "$SANDBOX/bin/sleep"

# The stub ssh stands in for the machine's ssh configuration: it appends
# its arguments, one line per call, to $SANDBOX/ssh.calls and answers
# `-G -- <host>` as `ssh -G` does, with the `hostname` line among others,
# naming github.com for the alias github-work, ssh.github.com for the
# alias github-443, and <host> itself otherwise; it exits with the status
# in $SANDBOX/ssh.rc, 0 when absent.
cat >"$SANDBOX/bin/ssh" <<EOF
#!/bin/sh
printf '%s\n' "\$*" >>"$SANDBOX/ssh.calls"
case "\$3" in
  github-work) h=github.com ;;
  github-443) h=ssh.github.com ;;
  *) h=\$3 ;;
esac
printf 'host %s\nuser git\nhostname %s\nport 22\n' "\$3" "\$h"
exit "\$(/bin/cat "$SANDBOX/ssh.rc" 2>/dev/null || echo 0)"
EOF
chmod +x "$SANDBOX/bin/ssh"

# The stub security stands in for the keychain: it appends its arguments,
# one line per call, to $SANDBOX/security.calls, prints the contents of
# $SANDBOX/security.token, and $SANDBOX/security.err on stderr, and exits
# with the status in $SANDBOX/security.rc, 0 when absent.
cat >"$SANDBOX/bin/security" <<EOF
#!/bin/sh
printf '%s\n' "\$*" >>"$SANDBOX/security.calls"
/bin/cat "$SANDBOX/security.token" 2>/dev/null
[ ! -f "$SANDBOX/security.err" ] || /bin/cat "$SANDBOX/security.err" >&2
exit "\$(/bin/cat "$SANDBOX/security.rc" 2>/dev/null || echo 0)"
EOF
chmod +x "$SANDBOX/bin/security"

# reset -- forget the previous launch.
reset() {
  rm -f "$SANDBOX/claude.args" "$SANDBOX/claude.env" "$SANDBOX/claude.rc" "$SANDBOX/claude.signal" \
    "$SANDBOX/claude.survive" "$SANDBOX/claude.settings" "$SANDBOX/gh.calls" "$SANDBOX/gh.token" \
    "$SANDBOX/ssh.calls" "$SANDBOX/security.calls" "$SANDBOX/list.ccd" "$SANDBOX/naming.args" \
    "$SANDBOX/naming.env" "$SANDBOX/yq.calls" "$SANDBOX/sleeps"
}

# entry <id> <enabled> <path> -- one `claude plugin list --json` element.
entry() {
  printf '{"id": "%s", "enabled": %s, "installPath": "%s"}' "$1" "$2" "$3"
}

# The plugin list bin/cr reads: this checkout's github-tools, enabled,
# after a disabled install of it, and this checkout's cc-tools, enabled.
GITHUB_TOOLS="$(cd "$TEST_DIR/../../github-tools" && pwd)"
CC_TOOLS="$(cd "$TEST_DIR/.." && pwd)"
PLUGINS_WITH_GITHUB_TOOLS="[$(entry github-tools@thevoskamps false /nowhere), \
$(entry github-tools@thevoskamps true "$GITHUB_TOOLS"), $(entry cc-tools@thevoskamps true "$CC_TOOLS")]"
echo "$PLUGINS_WITH_GITHUB_TOOLS" >"$SANDBOX/plugins.json"

# run_cr <dir> [<arg>…] -- run bin/cr from <dir> with the stub claude,
# gh, ssh and security first on PATH; leaves ARGS (claude's arguments, one per
# line), SETTINGS (the content of each --settings file at launch), ENV,
# GH (gh's calls), GHT (GH_TOKEN at each gh call), SSH (ssh's calls), SEC
# (security's calls), ERR and RC.
run_cr() {
  local dir=$1
  shift
  reset
  (cd "$dir" && PATH="$SANDBOX/bin:$PATH" /bin/bash "$CR" "$@") >/dev/null 2>"$SANDBOX/stderr"
  RC=$?
  ERR=$(cat "$SANDBOX/stderr")
  ARGS=$(cat "$SANDBOX/claude.args" 2>/dev/null)
  SETTINGS=$(cat "$SANDBOX/claude.settings" 2>/dev/null)
  ENV=$(cat "$SANDBOX/claude.env" 2>/dev/null)
  GH=$(cat "$SANDBOX/gh.calls" 2>/dev/null)
  GHT=$(cat "$SANDBOX/gh.token" 2>/dev/null)
  SSH=$(cat "$SANDBOX/ssh.calls" 2>/dev/null)
  SEC=$(cat "$SANDBOX/security.calls" 2>/dev/null)
}

# settings_arg -- the argument after --settings in claude.args.
settings_arg() {
  sed -n '/^--settings$/{n;p;}' "$SANDBOX/claude.args"
}

# state_files -- every file under XDG_STATE_HOME, one per line.
state_files() {
  find "$XDG_STATE_HOME" -type f 2>/dev/null
}

# lines <word>… -- the words, one per line, as claude.args holds them.
lines() {
  printf '%s\n' "$@"
}

check "$([ -x "$CR" ] && echo yes)" "yes" "bin/cr is executable"
check "$([ -x "$RESOLVER" ] && echo yes)" "yes" "hooks/cr-resolver is executable"
check "$([ -x "$DEPLOY" ] && echo yes)" "yes" "hooks/cr-deploy.sh is executable"
check "$("$JQ" -r '.hooks.SessionStart[].hooks[].command' "$HOOKS_JSON")" \
  "\${CLAUDE_PLUGIN_ROOT}/hooks/cr-deploy.sh" "hooks.json registers cr-deploy.sh on SessionStart"

# --- bin/cr: inside a repo with an origin -----------------------------------
REPO="$SANDBOX/myrepo"
git init -q "$REPO"
git -C "$REPO" remote add origin git@github.com:owner/my-repo.git
mkdir -p "$REPO/sub"
# A repo with no origin.
LOCAL="$SANDBOX/local"
git init -q "$LOCAL"

run_cr "$REPO/sub" fix the bug --model opus "two words"
check "$RC" "0" "repo: exit 0"
check "$ARGS" "$(lines --name "fix the bug my-repo" --remote-control \
  --debug-file "$HOME/.claude/logs/fix the bug my-repo" --allowedTools Grep Glob --model opus "two words")" \
  "repo: name words before the first flag, the rest passed unchanged, no --settings without a settings layer"
check_contains "$ENV" "pwd=$REPO
" "repo: claude runs from the repo root"
check_contains "$ERR" "cr: detected existing git repo; cd to repo root $REPO" "repo: stderr names the root"
check_contains "$ENV" "git=yes" "repo: the repo's own .git is there"
check "$([ -d "$REPO/.git" ] && echo kept)" "kept" "repo: the existing .git is left alone"

# With no settings layer, the arguments cr adds itself fill the first
# eight lines of claude.args, so line 9 onward is what passed through.
run_cr "$REPO" --model opus fix
check "$(sed -n '9,$p' "$SANDBOX/claude.args")" "$(lines --model opus fix)" \
  "first flag first: no name words, and a word after a flag passes to claude"

run_cr "$REPO"
NAME=$(sed -n 2p "$SANDBOX/claude.args")
case "$NAME" in
  [A-Z][a-z][a-z][0-3][0-9]-[0-2][0-9]:[0-5][0-9]\ my-repo) STAMP=ok ;;
  *) STAMP="$NAME" ;;
esac
check "$STAMP" "ok" "no name words: a %b%d-%H:%M date stamp names the session"
check "$(sed -n '9,$p' "$SANDBOX/claude.args")" "" "no arguments: nothing passed through"

git -C "$REPO" remote set-url origin https://example.com/owner/plain
run_cr "$REPO" x
check "$(sed -n 2p "$SANDBOX/claude.args")" "x plain" "origin with no .git suffix: its last component names the repo"
git -C "$REPO" remote set-url origin git@github.com:owner/my-repo.git

run_cr "$REPO" x
check "$GH" "repo view https://github.com/owner/my-repo.git --json url --jq .url" \
  "repo: the identity comes from gh repo view of origin's URL in its https:// form"
check "$(state_files)" "" "no layer: no merged file is written"

# Each form an origin can take reaches gh as the same https:// URL.
for form in git@github.com:owner/my-repo.git org-1@github.com:owner/my-repo.git github.com:owner/my-repo.git \
  ssh://git@github.com/owner/my-repo.git ssh://git@github.com:22/owner/my-repo.git \
  git+ssh://git@github.com/owner/my-repo.git ssh+git://git@github.com/owner/my-repo.git \
  https://user@github.com/owner/my-repo.git; do
  git -C "$REPO" remote set-url origin "$form"
  run_cr "$REPO" x
  check "$GH" "repo view https://github.com/owner/my-repo.git --json url --jq .url" "origin $form: gh is given its https:// form"
done

# An ssh origin's host is the one ssh resolves: an alias names its real
# host, and ssh.github.com names github.com.
for form in git@github-work:owner/my-repo.git ssh://git@github-work:22/owner/my-repo.git \
  git+ssh://git@github-work/owner/my-repo.git ssh+git://git@github-work/owner/my-repo.git \
  git@github-443:owner/my-repo.git; do
  git -C "$REPO" remote set-url origin "$form"
  run_cr "$REPO" x
  check "$GH" "repo view https://github.com/owner/my-repo.git --json url --jq .url" \
    "ssh alias origin $form: gh is given the real host's https:// URL"
done
check "$SSH" "-G -- github-443" "ssh alias origin: ssh -G is asked about the origin's host alone"

git -C "$REPO" remote set-url origin https://github-work/owner/my-repo.git
run_cr "$REPO" x
check "$SSH:$GH" ":repo view https://github-work/owner/my-repo.git --json url --jq .url" \
  "https origin: no ssh call, and its host is left as it is"

git -C "$REPO" remote set-url origin git@github-work:owner/my-repo.git
echo 255 >"$SANDBOX/ssh.rc"
run_cr "$REPO" x
check "$RC|$GH|$ARGS" "1||" "ssh -G fails: exit 1, no gh call and no launch"
case "$ERR" in
  *"github-ref: ssh -G github-work failed (exit 255)"*"cr: $GITHUB_TOOLS/bin/github-ref origin failed (exit 1)"*)
    check ok ok "ssh -G fails: github-ref's error, then cr's line naming it"
    ;;
  *) check "$ERR" "...github-ref: ssh -G github-work failed (exit 255)...cr: .../github-ref origin failed (exit 1)" \
    "ssh -G fails: github-ref's error, then cr's line naming it" ;;
esac
rm "$SANDBOX/ssh.rc"
git -C "$REPO" remote set-url origin git@github.com:owner/my-repo.git

# --- bin/cr: the settings layers --------------------------------------------
CFG="$XDG_CONFIG_HOME/cc-tools/cr-settings"
HOST_L="$CFG/host.json"
OWNER_L="$CFG/github.com/owner.json"
MACHINE_L="$CFG/github.com/owner/my-repo.json"
COMMITTED_L="$REPO/.cc-tools/cr-settings.json"
mkdir -p "$CFG/github.com/owner" "$REPO/.cc-tools"

# write_layers -- one file per layer but the account's. Each appends its name to `order`
# and sets `model`; the `permissions.allow` entries repeat across layers,
# and `env` gets a key from each of two layers.
write_layers() {
  echo '{"order": ["host"], "model": "host", "permissions": {"allow": ["a", "shared"]}, "env": {"A": "1"}}' >"$HOST_L"
  echo '{"order": ["owner"], "model": "owner", "permissions": {"allow": ["owner", "shared"]}, "env": {"B": "2"}}' >"$OWNER_L"
  echo '{"order": ["machine"], "model": "machine", "permissions": {"allow": ["machine"]}}' >"$MACHINE_L"
  echo '{"order": ["committed"], "model": "committed", "permissions": {"allow": ["committed", "a"]}}' >"$COMMITTED_L"
}

# merged <jq-filter> -- the filter applied to what claude's --settings
# file held at launch, compact.
merged() {
  printf '%s' "$SETTINGS" | "$JQ" -c "$1"
}

write_layers
run_cr "$REPO/sub" x --model opus
MERGED=$(settings_arg)
check "$RC" "0" "layers: exit 0"
check "$(merged .order)" '["host","owner","machine","committed"]' \
  "layers: applied in the order host, owner, repo per machine, repo committed"
check "$(merged .permissions.allow)" '["a","shared","owner","machine","committed"]' \
  "layers: a list concatenates in layer order, and an entry equal to an earlier one is dropped"
check "$(merged .env)" '{"A":"1","B":"2"}' "layers: an object merges key by key"
check "$(merged .model)" '"committed"' "layers: a later scalar overrides an earlier one"
check "$(grep -c '^--settings$' "$SANDBOX/claude.args")" "1" "layers: claude receives exactly one --settings"
check "$ARGS" "$(lines --name "x my-repo" --remote-control --debug-file "$HOME/.claude/logs/x my-repo" \
  --settings "$MERGED" --allowedTools Grep Glob --model opus)" \
  "layers: cr's --settings precedes the pass-through arguments"
MERGED_DIR="$XDG_STATE_HOME/cc-tools/github.com/owner/my-repo"
case "$MERGED" in
  "$MERGED_DIR"/cr-settings-[0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9]T[0-9][0-9][0-9][0-9][0-9][0-9]-[0-9]*.json) AT=ok ;;
  *) AT="$MERGED" ;;
esac
check "$AT" "ok" "layers: the merged file is <state>/cc-tools/<host>/<owner>/<repo>/cr-settings-<stamp>-<pid>.json"
check "$([ -e "$MERGED" ] && echo left)" "" "layers: the merged file is removed on exit"

# A fork: gh asked with no repository would resolve `upstream`, so these
# pass only when cr names origin's URL.
git -C "$REPO" remote add upstream git@github.com:upstream/upstream-repo.git
run_cr "$REPO" x
check "$RC:$(merged .order)" '0:["host","owner","machine","committed"]' \
  "fork with an upstream remote: origin's owner and repo layers apply"
check "$(dirname "$(settings_arg)")" "$MERGED_DIR" "fork with an upstream remote: the merged file is under origin's owner and repo"
git -C "$REPO" remote remove upstream

# An ssh config alias: the layers are its real host's, not the local ones.
git -C "$REPO" remote set-url origin git@github-work:owner/my-repo.git
run_cr "$REPO" x
check "$RC:$(merged .order)" '0:["host","owner","machine","committed"]' \
  "ssh alias origin: the real host's owner and repo layers apply"
check "$(dirname "$(settings_arg)")" "$MERGED_DIR" "ssh alias origin: the merged file is under the real host's owner and repo"
git -C "$REPO" remote set-url origin git@github.com:owner/my-repo.git

# Negative control: the same launch with the layers moved aside must lose
# them, so the checks above are measuring the layers.
mv "$CFG" "$CFG.aside"
rm "$COMMITTED_L"
run_cr "$REPO" x
check_lacks "$ARGS" "--settings" "negative control: with no layer present, claude receives no --settings"
check "$SETTINGS" "" "negative control: nothing reaches claude's settings"
mv "$CFG.aside" "$CFG"
write_layers

mkdir -p "$REPO/sub/.cc-tools"
mv "$COMMITTED_L" "$REPO/sub/.cc-tools/cr-settings.json"
run_cr "$REPO/sub" x
check "$(merged .order)" '["host","owner","machine"]' "committed layer below the root only: ignored"
mv "$REPO/sub/.cc-tools/cr-settings.json" "$COMMITTED_L"
rm -r "$REPO/sub/.cc-tools"

# gh repo view fails on every try: cr refuses the launch, gh's error above
# its own line, and writes no merged file.
echo 1 >"$SANDBOX/gh.rc"
echo "gh: could not resolve to a Repository" >"$SANDBOX/gh.err"
run_cr "$REPO" x
check "$RC:$([ -f "$SANDBOX/claude.args" ] && echo ran)" "1:" \
  "gh repo view fails: exit 1, claude does not run"
check_contains "$ERR" "gh: could not resolve to a Repository
cr: github-ref could not resolve 'origin' (git@github.com:owner/my-repo.git) to its GitHub repository; launching nothing" \
  "gh repo view fails: gh's error, then cr's refusal naming the origin"
check "$(printf '%s\n' "$GH" | grep -c '^repo view ')|$(state_files)" "3|" \
  "gh repo view fails: gh tried three times, no merged file"
rm "$SANDBOX/gh.rc" "$SANDBOX/gh.err"

# --- bin/cr: refusals -------------------------------------------------------
# no_claude -- empty when claude did not run.
no_claude() {
  [ ! -f "$SANDBOX/claude.args" ] || echo ran
}

echo '{"order": [' >"$OWNER_L"
run_cr "$REPO" x
check "$RC:$(no_claude)" "1:" "a layer that is not valid JSON: exit 1, claude does not run"
check_contains "$ERR" "cr: $OWNER_L is not valid JSON" "a layer that is not valid JSON: stderr names the file"
check_contains "$ERR" "$("$JQ" -se 'length == 1' "$OWNER_L" 2>&1 >/dev/null)
cr: $OWNER_L is not valid JSON" "a layer that is not valid JSON: jq's own error comes above cr's line"
write_layers

echo '{"permissions": {"allow": {"x": 1}}}' >"$MACHINE_L"
run_cr "$REPO" x
check "$RC:$(no_claude)" "1:" "a key's type differs between layers: exit 1, claude does not run"
check_contains "$ERR" "cr: permissions.allow differs in type between layers: list in $HOST_L, list in $OWNER_L, object in $MACHINE_L, list in $COMMITTED_L" \
  "a key's type differs between layers: stderr names the key and the layers"
check "$(state_files)" "" "a refusal writes no merged file"
write_layers

# Each bad URL with the segment cr refuses in it, after a `|`.
for case in "https://github.com/owner/..|.." "https://github.com/own%20er/my-repo|own%20er" \
  "https://github.com/owner/my-repo/extra|my-repo/extra"; do
  bad=${case%|*}
  segment=${case#*|}
  echo "$bad" >"$SANDBOX/gh.url"
  run_cr "$REPO" x
  check "$RC:$(no_claude)" "1:" "segment check ($bad): exit 1, claude does not run"
  check_contains "$ERR" "cr: '$segment' in $bad is not a valid host, owner or repo name" \
    "segment check ($bad): stderr names the segment"
done
rm "$SANDBOX/gh.url"

# PATHs holding every tool cr runs but one; the stubs stand in for claude,
# gh, security and ssh. Each tool is a prerequisite of every launch, so each
# refusal comes with no flag that would use the tool, and before the
# plugin list is read.
for tool in claude git gh jq security ssh yq; do
  d="$SANDBOX/no-$tool"
  mkdir -p "$d"
  for t in claude gh security ssh; do ln -s "$SANDBOX/bin/$t" "$d/$t"; done
  for t in git jq yq date mkdir rm; do ln -s "$(command -v "$t")" "$d/$t"; done
  mv "$d/$tool" "$SANDBOX/aside-$tool"
  message="cr: $tool is not on PATH"
  if [ "$tool" = yq ]; then message="$message; it needs mikefarah yq v4 or higher"; fi
  for flags in x "--no-plugin-overrides x"; do
    read -ra words <<<"$flags"
    reset
    (cd "$REPO" && PATH="$d" /bin/bash "$CR" "${words[@]}") >/dev/null 2>"$SANDBOX/stderr"
    check "$?:$(no_claude)$([ -e "$SANDBOX/list.ccd" ] && echo asked)" "1:" \
      "$tool not on PATH, $flags: exit 1, neither claude nor its plugin list runs"
    check "$(cat "$SANDBOX/stderr")" "$message" "$tool not on PATH, $flags: stderr names it"
  done
  mv "$SANDBOX/aside-$tool" "$d/$tool"
done
# The same PATH with the tool put back launches claude, so the refusals
# above are the missing tool's and not the restricted PATH's.
reset
(cd "$REPO" && PATH="$SANDBOX/no-jq" /bin/bash "$CR" x) >/dev/null 2>&1
check "$?:$(no_claude)" "0:ran" "every tool on a restricted PATH: claude runs"
# Every missing prerequisite is named, together, in one refusal.
mv "$SANDBOX/no-jq/gh" "$SANDBOX/no-jq/yq" "$SANDBOX"
ERR=$(cd "$REPO" && env -u HOME PATH="$SANDBOX/no-jq" /bin/bash "$CR" x 2>&1)
check "$?:$ERR" "1:$(lines "cr: HOME is not set" "cr: gh is not on PATH" \
  "cr: yq is not on PATH; it needs mikefarah yq v4 or higher")" \
  "HOME unset, gh and yq missing: exit 1 naming all three"
mv "$SANDBOX/gh" "$SANDBOX/yq" "$SANDBOX/no-jq"

# github-tools missing or disabled, the list failing, or the list unreadable:
# cr refuses on every launch, before it resolves anything, writing no merged
# file even with a layer present -- inside a repo with an origin, one with
# none, and outside any git repo, which it leaves without a .git. A failed
# list and an unreadable one are refused with claude's or jq's own error,
# never as a missing github-tools.
GITHUB_TOOLS_MSG="cr: cc-tools needs the github-tools plugin installed and enabled; install or enable github-tools@thevoskamps to use cr"
for plugins in "[]" "[$(entry other@thevoskamps true "$GITHUB_TOOLS")]" \
  "[$(entry github-tools@thevoskamps false "$GITHUB_TOOLS")]" "list fails" "not json"; do
  want="$GITHUB_TOOLS_MSG"
  case "$plugins" in
    "list fails")
      echo 1 >"$SANDBOX/list.rc"
      want="claude: the plugin list broke
cr: \`claude plugin list --json\` failed; launching nothing"
      ;;
    "not json")
      echo "not json" >"$SANDBOX/plugins.json"
      want="cr: cannot read the output of \`claude plugin list --json\`; launching nothing"
      ;;
    *) echo "$plugins" >"$SANDBOX/plugins.json" ;;
  esac
  for dir in "$REPO" "$LOCAL" "$SANDBOX/outside"; do
    mkdir -p "$dir"
    run_cr "$dir" x
    if [ "$plugins" = "not json" ]; then
      check "$RC:$(no_claude)" "1:" "github-tools $plugins, in ${dir##*/}: exit 1"
      check_contains "$ERR" "jq: " "github-tools $plugins, in ${dir##*/}: jq's error shown"
      check_contains "$ERR" "$want" "github-tools $plugins, in ${dir##*/}: cr says it cannot read the list"
      check_lacks "$ERR" "$GITHUB_TOOLS_MSG" "github-tools $plugins, in ${dir##*/}: not reported as a missing github-tools"
    else
      check "$RC:$ERR:$(no_claude)" "1:$want:" "github-tools $plugins, in ${dir##*/}: exit 1 with its own message"
    fi
    check "$GH:$(state_files)" ":" "github-tools $plugins, in ${dir##*/}: no gh call, no merged file"
  done
  check "$([ -e "$SANDBOX/outside/.git" ] && echo git)" "" "github-tools $plugins, outside a repo: no git init"
  rm -f "$SANDBOX/list.rc"
done
echo "$PLUGINS_WITH_GITHUB_TOOLS" >"$SANDBOX/plugins.json"
run_cr "$REPO" x
check "$RC:$(no_claude)" "0:ran" "github-tools listed again: claude runs"

rm -r "$CFG" "$REPO/.cc-tools"

# --- bin/cr: GIT_CONFIG_GLOBAL ----------------------------------------------
run_cr "$REPO" x
check_contains "$ENV" "gcg=
" "no .gitconfig-claude: GIT_CONFIG_GLOBAL stays unset"

echo "[user]" >"$HOME/.gitconfig-claude"
run_cr "$REPO" x
check_contains "$ENV" "gcg=$HOME/.gitconfig-claude" "a readable .gitconfig-claude: GIT_CONFIG_GLOBAL exported"

reset
(cd "$REPO" && GIT_CONFIG_GLOBAL=/elsewhere PATH="$SANDBOX/bin:$PATH" /bin/bash "$CR" x) >/dev/null 2>&1
check_contains "$(cat "$SANDBOX/claude.env")" "gcg=/elsewhere" "GIT_CONFIG_GLOBAL already set: left as it is"

reset
(cd "$REPO" && GIT_CONFIG_GLOBAL='' PATH="$SANDBOX/bin:$PATH" /bin/bash "$CR" x) >/dev/null 2>&1
check_contains "$(cat "$SANDBOX/claude.env")" "gcg=$HOME/.gitconfig-claude" \
  "GIT_CONFIG_GLOBAL empty, a readable .gitconfig-claude: exported as when unset"
rm "$HOME/.gitconfig-claude"

reset
(cd "$REPO" && GIT_CONFIG_GLOBAL='' PATH="$SANDBOX/bin:$PATH" /bin/bash "$CR" x) >/dev/null 2>&1
check_contains "$(cat "$SANDBOX/claude.env")" "gcg=
" "GIT_CONFIG_GLOBAL empty, no .gitconfig-claude: stays empty"

# --- bin/cr: --as and the config directory ----------------------------------
ACCOUNT="$HOME/.claude.work_1-a"
mkdir "$ACCOUNT" "$HOME/elsewhere" "$HOME/.claude.backup" "$HOME/.claude.a.b"
ln -s "$HOME/elsewhere" "$HOME/.claude.linked"
ln -s "$HOME/nowhere" "$HOME/.claude.dangling"
echo '{}' >"$HOME/.claude.json"
# --as needs the account's gh keychain, so each account the launches below
# run under has one, holding account-token.
# keychain <name> -- create the gh keychain of the account <name>.
keychain() {
  mkdir -p "$HOME/.claude.$1/gh"
  : >"$HOME/.claude.$1/gh/$1.keychain-db"
}
keychain work_1-a
keychain linked
echo account-token >"$SANDBOX/security.token"

rm -rf "$HOME/.claude"
run_cr "$REPO" x
check_contains "$ENV" "ccd=unset
" "no --as: CLAUDE_CONFIG_DIR stays unset"
check "$([ -d "$HOME/.claude/logs" ] && echo there)" "there" "no --as: ~/.claude/logs is created"

for flags in "--as work_1-a" "--as work_1-a --cr-strict" "--cr-strict --as work_1-a"; do
  read -ra words <<<"$flags"
  run_cr "$REPO" "${words[@]}" fix it --model opus
  check "$RC:$ARGS" "0:$(lines --name "fix it my-repo" --remote-control \
    --debug-file "$ACCOUNT/logs/fix it my-repo" --allowedTools Grep Glob --model opus)" \
    "$flags: the name words follow it, and the debug log is the account's"
  check_contains "$ENV" "ccd=$ACCOUNT
" "$flags: claude runs with CLAUDE_CONFIG_DIR set to the account's directory"
done
check "$([ -d "$ACCOUNT/logs" ] && echo there)" "there" "--as: the account's logs directory is created"

run_cr "$LOCAL" --cr-strict --as work_1-a x
check "$RC:$ERR" "1:cr: --cr-strict: this git repo has no 'origin' remote" "--cr-strict --as: both apply"
run_cr "$LOCAL" --as work_1-a --cr-strict x
check "$RC:$ERR" "1:cr: --cr-strict: this git repo has no 'origin' remote" "--as --cr-strict: both apply"

run_cr "$REPO" --as linked x
check_contains "$RC:$ENV" "ccd=$HOME/.claude.linked
" "--as, a symlink to a directory: accepted as the account directory"

run_cr "$REPO" foo --as x
check "$RC:$(sed -n '9,$p' "$SANDBOX/claude.args")" "0:$(lines --as x)" "--as after a name word: passed to claude"
check_contains "$ENV" "ccd=unset
" "--as after a name word: CLAUDE_CONFIG_DIR stays unset"
run_cr "$REPO" foo --as=x
check "$(sed -n '9,$p' "$SANDBOX/claude.args")" "--as=x" "--as=<name> after a name word: passed to claude"

# ccd_refusal <value> -- the refusal of an inherited CLAUDE_CONFIG_DIR.
ccd_refusal() {
  echo "cr: CLAUDE_CONFIG_DIR is set to '$1'; cr sets it itself from --as, so unset it and give --as <name> to run under an account"
}
for ccd in "$HOME/inherited" "$ACCOUNT" ""; do
  for flags in "" "--as work_1-a"; do
    read -ra words <<<"$flags"
    CLAUDE_CONFIG_DIR="$ccd" run_cr "$REPO" ${words[@]+"${words[@]}"} x
    check "$RC:$ERR:$(no_claude):$GH" "1:$(ccd_refusal "$ccd")::" \
      "inherited CLAUDE_CONFIG_DIR '$ccd', ${flags:-no --as}: exit 1 naming the variable, nothing runs"
  done
done

mkdir "$HOME/.claude.nologs"
keychain nologs
echo "a file" >"$HOME/.claude.nologs/logs"
run_cr "$REPO" --as nologs x
check "$RC:$(no_claude)" "1:" "logs/ cannot be created: exit 1, claude does not run"
check_contains "$ERR" "cr: cannot create $HOME/.claude.nologs/logs" "logs/ cannot be created: stderr names it"

# bad_as <label> <message> <run> <arg>… -- <run>, the function that runs cr
# or the resolver, refuses the arguments with exit 1 and the message, and
# neither claude, its plugin list nor the enabled install's bin/cr runs.
bad_as() {
  local label=$1 message=$2
  shift 2
  "$@"
  check "$RC:$ERR:$(no_claude)$([ -e "$SANDBOX/list.ccd" ] && echo asked)$([ -e "$SANDBOX/enabled.args" ] && echo ran)" \
    "1:cr: $message:" "$label: exit 1 with a message, nothing runs"
}

# bad_as_cases <label> <run> <arg> -- every refusal of --as but the one for
# an unset HOME, by the function <run> given <arg> first.
bad_as_cases() {
  local label=$1 run=$2 arg=$3 bad
  bad_as "$label, no name" "--as needs an account name" "$run" "$arg" --as
  for bad in "" backup default a.b "a/b" "a b" "é" backup.20260101_000000; do
    bad_as "$label, invalid name '$bad'" "--as: '$bad' is not a valid account name" "$run" "$arg" --as "$bad" x
  done
  for bad in none json dangling --model; do
    bad_as "$label, no directory for '$bad'" "--as: no account directory $HOME/.claude.$bad" "$run" "$arg" --as "$bad" x
  done
  bad_as "$label, twice" "--as is given twice" "$run" "$arg" --as work_1-a --cr-strict --as linked x
  bad_as "$label, =<name>" "spell the account as '--as <name>', not '--as=work_1-a'" "$run" "$arg" --as=work_1-a x
  bad_as "$label, =<name> after --cr-strict" "spell the account as '--as <name>', not '--as=work_1-a'" \
    "$run" "$arg" --cr-strict --as=work_1-a x
}
bad_as_cases "cr --as" run_cr "$REPO"
# --as needs the account's gh keychain, refused while the arguments are read.
mkdir "$HOME/.claude.nokey"
for flags in "--as nokey x" "--as nokey --no-plugin-overrides x" "--cr-strict --as nokey x"; do
  read -ra words <<<"$flags"
  GH_TOKEN=inherited bad_as "cr $flags, no gh keychain" \
    "--as: no gh keychain for nokey at $HOME/.claude.nokey/gh/nokey.keychain-db; log in with: cr-account-links gh-login nokey" \
    run_cr "$REPO" "${words[@]}"
  check "$SEC:$GH" ":" "cr $flags, no gh keychain: no security or gh call"
done
rmdir "$HOME/.claude.nokey"

# HOME is a prerequisite of every launch, checked before the arguments.
for flags in "--as work_1-a x" "x" "--no-plugin-overrides x" "--as bad.name x"; do
  read -ra words <<<"$flags"
  reset
  ERR=$(cd "$REPO" && env -u HOME PATH="$SANDBOX/bin:$PATH" /bin/bash "$CR" "${words[@]}" 2>&1)
  check "$?:$ERR:$(no_claude)$([ -e "$SANDBOX/list.ccd" ] && echo asked)" "1:cr: HOME is not set:" \
    "cr $flags, HOME unset: exit 1 naming HOME, nothing runs"
done

# The account layer sits between the host and owner layers.
mkdir -p "$CFG/accounts" "$CFG/github.com/owner" "$REPO/.cc-tools"
write_layers
echo '{"order": ["account"], "model": "account", "fromAccount": "account"}' >"$CFG/accounts/work_1-a.json"
echo '{"order": ["other"]}' >"$CFG/accounts/linked.json"
run_cr "$REPO" --as work_1-a x
check "$(merged .order)" '["host","account","owner","machine","committed"]' \
  "--as: the account layer comes after the host layer and before the owner layer"
check "$(merged .fromAccount)" '"account"' "--as: the account layer reaches claude"
rm "$OWNER_L" "$MACHINE_L" "$COMMITTED_L"
run_cr "$REPO" --as work_1-a x
check "$(merged .model)" '"account"' "--as: the account layer overrides the host layer"
echo '{"model": "owner"}' >"$OWNER_L"
run_cr "$REPO" --as work_1-a x
check "$(merged .model)" '"owner"' "--as: the owner layer overrides the account layer"
run_cr "$REPO" x
check "$(merged .order)" '["host"]' "no --as: no account layer"
run_cr "$LOCAL" --as work_1-a x
check "$(merged .order)" '["host","account"]' "--as, no origin: the account layer applies"
rm -r "$CFG" "$REPO/.cc-tools"

# --- bin/cr: --as and the account's gh token --------------------------------
KEYCHAIN="$ACCOUNT/gh/work_1-a.keychain-db"
DETECTED="cr: detected existing git repo; cd to repo root $REPO"

# The keychain holds the token.
echo stored-token >"$SANDBOX/security.token"
run_cr "$REPO" --as work_1-a x
check "$RC:$SEC" "0:find-generic-password -s cr-gh:github.com -a work_1-a -w $KEYCHAIN" \
  "--as, a keychain: the token is read from the keychain named by its absolute path"
check_contains "$ENV" "ght=stored-token" "--as, a keychain: claude runs with GH_TOKEN set to the stored token"
check "$GHT" "stored-token" "--as, a keychain: github-ref's gh runs with the stored token"
GH_TOKEN=inherited run_cr "$REPO" --as work_1-a x
check_contains "$ENV" "ght=stored-token" "--as, a keychain, inherited GH_TOKEN: replaced by the stored token"
check "$GHT" "stored-token" "--as, a keychain, inherited GH_TOKEN: github-ref's gh runs with the stored token"

# Without --as, a keychain on disk changes nothing.
run_cr "$REPO" x
check "$RC:$SEC" "0:" "no --as, an account has a keychain: no security call"
check_contains "$ENV" "ght=unset" "no --as: GH_TOKEN stays unset"

# Without --as, an inherited GH_TOKEN, empty included, refuses the launch.
GH_TOKEN_REFUSAL="cr: GH_TOKEN is set; cr hands the session only the token --as reads from the account's gh keychain, so unset it, or give --as <name> to run under an account"
for flags in "x" "--no-plugin-overrides x" "--cr-strict --design x" "--issues 5"; do
  read -ra words <<<"$flags"
  for ght in inherited ""; do
    GH_TOKEN="$ght" run_cr "$REPO" "${words[@]}"
    check "$RC:$ERR:$(no_claude)$([ -e "$SANDBOX/list.ccd" ] && echo asked):$GH:$SEC" "1:$GH_TOKEN_REFUSAL:::" \
      "cr $flags, inherited GH_TOKEN '$ght': exit 1 naming the variable, nothing runs"
  done
done

# The read fails, with security's own error above cr's line, or finds an
# empty token.
REFUSAL="cr: --as: no gh token for work_1-a in $KEYCHAIN; log in with: cr-account-links gh-login work_1-a"
echo 44 >"$SANDBOX/security.rc"
echo "security: SecKeychainSearchCopyNext: The specified item could not be found in the keychain." >"$SANDBOX/security.err"
GH_TOKEN=inherited run_cr "$REPO" --as work_1-a x
check "$RC:$ERR:$(no_claude):$GH" \
  "1:$(cat "$SANDBOX/security.err")
$REFUSAL::" "--as, the keychain read fails: exit 1 with security's error and the refusal, claude does not run"
rm "$SANDBOX/security.rc" "$SANDBOX/security.err"
: >"$SANDBOX/security.token"
run_cr "$REPO" --as work_1-a x
check "$RC:$ERR:$(no_claude)" "1:$REFUSAL:" "--as, the keychain holds an empty token: exit 1 with the refusal"
echo account-token >"$SANDBOX/security.token"

# --- bin/cr: exit status ----------------------------------------------------
reset
echo 7 >"$SANDBOX/claude.rc"
(cd "$REPO" && PATH="$SANDBOX/bin:$PATH" /bin/bash "$CR" x) >/dev/null 2>&1
check "$?" "7" "claude's exit status is cr's"

# --- bin/cr: --design -------------------------------------------------------
CC_CONFIG="$XDG_CONFIG_HOME/cc-tools/config.yml"
DESIGN_DEFAULT='{"autoCompactEnabled":false,"idleCompaction":false}'
mkdir -p "$XDG_CONFIG_HOME/cc-tools"

# A yq that records each call in $SANDBOX/yq.calls and runs the real one,
# and two that are not mikefarah yq v4+.
YQ="$(command -v yq)"
mkdir -p "$SANDBOX/yq-spy" "$SANDBOX/yq-python" "$SANDBOX/yq-v3"
cat >"$SANDBOX/yq-spy/yq" <<EOF
#!/bin/sh
printf '%s\n' "\$*" >>"$SANDBOX/yq.calls"
exec "$YQ" "\$@"
EOF
printf '#!/bin/sh\necho "yq 3.2.3"\n' >"$SANDBOX/yq-python/yq"
printf '#!/bin/sh\necho "yq (https://github.com/mikefarah/yq/) version 3.4.1"\n' >"$SANDBOX/yq-v3/yq"
chmod +x "$SANDBOX/yq-spy/yq" "$SANDBOX/yq-python/yq" "$SANDBOX/yq-v3/yq"

# design_config <yaml-line>… -- write the cc-tools config: schema-version 1
# and the lines given.
design_config() {
  {
    echo "schema-version: 1"
    printf '%s\n' "$@"
  } >"$CC_CONFIG"
}

run_cr "$REPO" --design x --model opus
DMERGED=$(settings_arg)
check "$RC:$ARGS" "0:$(lines --name "x my-repo" --remote-control --allowedTools Grep Glob \
  --debug-file "$HOME/.claude/logs/x my-repo" --settings "$DMERGED" --effort medium --model opus)" \
  "--design, no config: --effort medium after cr's own arguments and before the passed-through ones"
check "$(merged .)" "$DESIGN_DEFAULT" "--design, no config: the default settings are merged"
check "$([ -e "$CC_CONFIG" ] && echo created)" "" "--design, no config: cr does not create the config"

mkdir -p "$REPO/.cc-tools"
echo '{"autoCompactEnabled": true, "model": "committed"}' >"$COMMITTED_L"
run_cr "$REPO" --design x
check "$(merged .)" '{"autoCompactEnabled":false,"model":"committed","idleCompaction":false}' \
  "--design: the design settings are the last layer, after the committed one"
check "$(grep -c '^--settings$' "$SANDBOX/claude.args")" "1" "--design with another layer: claude receives exactly one --settings"
echo '{"autoCompactEnabled": {"a": 1}}' >"$COMMITTED_L"
run_cr "$REPO" --design x
check "$RC:$(no_claude)" "1:" "--design, a key differs in type from another layer: exit 1, claude does not run"
check_contains "$ERR" "cr: autoCompactEnabled differs in type between layers: object in $COMMITTED_L, scalar in the inline --settings value in the default cr-design-args" \
  "--design, a key differs in type: stderr names the key and the layers"
rm -r "$REPO/.cc-tools"

cat >"$CC_CONFIG" <<'EOF'
schema-version: 1
topics:
  - name: kept
cr-design-args: "--effort high --add-dir 'a b' --settings '{\"x\": [1]}' --verbose"
EOF
cp "$CC_CONFIG" "$SANDBOX/config.before"
run_cr "$REPO" --design x --model opus
DMERGED=$(settings_arg)
check "$RC:$ARGS" "0:$(lines --name "x my-repo" --remote-control --allowedTools Grep Glob \
  --debug-file "$HOME/.claude/logs/x my-repo" --settings "$DMERGED" --effort high --add-dir "a b" --verbose --model opus)" \
  "--design, cr-design-args set: every argument but --settings passes to claude, before the passed-through ones"
check "$(merged .)" '{"x":[1]}' "--design, cr-design-args set: its inline --settings object is the merged file"
check "$(cmp -s "$CC_CONFIG" "$SANDBOX/config.before" && echo same)" "same" "--design: cr does not write the config"

# A bare first design argument is not taken into --allowedTools's list.
design_config "cr-design-args: \"--settings '{}' Bash\""
run_cr "$REPO" --design x --model opus
DMERGED=$(settings_arg)
check "$RC:$ARGS" "0:$(lines --name "x my-repo" --remote-control --allowedTools Grep Glob \
  --debug-file "$HOME/.claude/logs/x my-repo" --settings "$DMERGED" Bash --model opus)" \
  "--design, a bare first design argument: it reaches claude as written, after an option rather than --allowedTools's list"

echo '{"fromFile": true}' >"$SANDBOX/design-settings.json"
design_config "cr-design-args: \"--settings $SANDBOX/design-settings.json\""
run_cr "$REPO" --design x
check "$RC:$(merged .):$(sed -n '11,$p' "$SANDBOX/claude.args")" '0:{"fromFile":true}:' \
  "--design, a --settings path: the file's object is merged, and the path is not passed to claude"
design_config "cr-design-args: \"--settings=$SANDBOX/design-settings.json\""
run_cr "$REPO" --design x
check "$RC:$(merged .)" '0:{"fromFile":true}' "--design, --settings=<path>: the file's object is merged"

design_config 'cr-design-args: ""'
run_cr "$REPO" --design x --model opus
check "$RC:$ARGS" "0:$(lines --name "x my-repo" --remote-control --debug-file "$HOME/.claude/logs/x my-repo" \
  --allowedTools Grep Glob --model opus)" "--design, an empty cr-design-args: no argument added, no --settings"

# Nothing in the string is expanded or run: a variable, a tilde, a glob, a
# command substitution and backquotes all reach claude as written.
cat >"$CC_CONFIG" <<'EOF'
schema-version: 1
cr-design-args: '--x $HOME ~ * $(touch PWNED) `touch PWNED2` "a\"b $HOME" c\ d '''''
EOF
run_cr "$REPO" --design x
check "$RC:$(sed -n '9,$p' "$SANDBOX/claude.args")" "0:$(lines --x "\$HOME" '~' '*' "\$(touch" 'PWNED)' "\`touch" "PWNED2\`" \
  "a\"b \$HOME" 'c d' '')" "--design: the string is split by shell quoting rules with nothing expanded"
check "$([ -e "$REPO/PWNED" ] || [ -e "$REPO/PWNED2" ] && echo ran)" "" "--design: nothing in the string is run"

# design_refusal <label> <message> [<arg>…] -- cr --design refuses with
# exit 1 and the message, after whatever $AFTER_ROOT holds on stderr, and
# claude does not run.
design_refusal() {
  local label=$1 message=$2
  shift 2
  run_cr "$REPO" --design "$@" x
  check "$RC:$ERR:$(no_claude)" "1:${AFTER_ROOT-}cr: --design: $message:" \
    "--design, $label: exit 1 with a message, claude does not run"
}
# A design --settings value is read at the repo root, after cr has said it
# moved there.
ROOT_LINE="$DETECTED
"

design_config "cr-design-args: \"--effort 'high\""
design_refusal "an unbalanced quote" "cr-design-args in $CC_CONFIG has an unbalanced quote"
design_config 'cr-design-args: "--effort \"high"'
design_refusal "an unbalanced double quote" "cr-design-args in $CC_CONFIG has an unbalanced quote"
design_config 'cr-design-args: [a]'
design_refusal "cr-design-args a list" "cr-design-args in $CC_CONFIG is not a string"
design_config 'cr-design-args: 5'
design_refusal "cr-design-args a number" "cr-design-args in $CC_CONFIG is not a string"
design_config 'cr-design-args:'
design_refusal "cr-design-args null" "cr-design-args in $CC_CONFIG is not a string"
design_config 'cr-design-args: "--effort high --settings"'
design_refusal "--settings with no value" "--settings in cr-design-args in $CC_CONFIG has no value"
design_config 'cr-design-args: "--settings="'
design_refusal "--settings= with no value" "--settings in cr-design-args in $CC_CONFIG has no value"
# A value that is neither: jq's error from reading it inline, when it has
# one, comes above cr's line.
AFTER_ROOT="$ROOT_LINE$(printf '%s' "$SANDBOX/nothere.json" | "$JQ" -se . 2>&1 >/dev/null)
"
check_contains "$AFTER_ROOT" "jq: parse error" "--settings naming no file: jq has an error of its own to show"
design_config "cr-design-args: \"--settings $SANDBOX/nothere.json\""
design_refusal "--settings naming no file" \
  "the --settings value '$SANDBOX/nothere.json' in cr-design-args in $CC_CONFIG is neither a JSON object nor a readable file holding one"
AFTER_ROOT=$ROOT_LINE
design_config "cr-design-args: \"--settings '[1]'\""
design_refusal "--settings an inline list" \
  "the --settings value '[1]' in cr-design-args in $CC_CONFIG is neither a JSON object nor a readable file holding one"
echo '[1]' >"$SANDBOX/list-settings.json"
design_config "cr-design-args: \"--settings $SANDBOX/list-settings.json\""
design_refusal "--settings a file holding a list" \
  "the --settings value '$SANDBOX/list-settings.json' in cr-design-args in $CC_CONFIG is neither a JSON object nor a readable file holding one"
echo '{"a": ' >"$SANDBOX/broken-settings.json"
AFTER_ROOT="$ROOT_LINE$("$JQ" -se . "$SANDBOX/broken-settings.json" 2>&1 >/dev/null)
"
design_config "cr-design-args: \"--settings $SANDBOX/broken-settings.json\""
design_refusal "--settings a file holding broken JSON, jq's error from reading the file first" \
  "the --settings value '$SANDBOX/broken-settings.json' in cr-design-args in $CC_CONFIG is neither a JSON object nor a readable file holding one"
AFTER_ROOT=$ROOT_LINE
AFTER_ROOT=
check "$(state_files)" "" "--design refusals write no merged file"

# config_refusal <label> <message> -- cr refuses with exit 1 and the
# message, with --design and without it, and claude does not run.
config_refusal() {
  local label=$1 message=$2 flags
  for flags in --design --cr-strict; do
    run_cr "$REPO" "$flags" x
    check "$RC:$ERR:$(no_claude)" "1:cr: $message:" "config, $label, $flags: exit 1 with a message, claude does not run"
  done
}

printf 'topics: []\ncr-design-args: ""\n' >"$CC_CONFIG"
config_refusal "no schema-version" "$CC_CONFIG has no integer schema-version"
printf 'schema-version: 0\ncr-design-args: ""\n' >"$CC_CONFIG"
config_refusal "schema-version 0" "$CC_CONFIG has schema-version 0, lower than 1"
printf 'schema-version: 1\n---\nschema-version: 1\n' >"$CC_CONFIG"
config_refusal "two YAML documents" "$CC_CONFIG is malformed: it is not a single YAML mapping"
for key in cr-plugin-overrides cr-plugin-overrides-confirm; do
  for value in '"yes"' 1 '[true]' "''"; do
    design_config "$key: $value"
    config_refusal "$key: $value" "$key in $CC_CONFIG is not a boolean"
  done
done
printf 'schema-version: 1\ntopics: [a\n' >"$CC_CONFIG"
for flags in --design --cr-strict; do
  run_cr "$REPO" "$flags" x
  check "$RC:$(no_claude)" "1:" "config, malformed YAML, $flags: exit 1, claude does not run"
  check_contains "$ERR" "cr: $CC_CONFIG is malformed: " "config, malformed YAML, $flags: stderr names the file"
done

# A jq that fails on the config check -- any jq run whose program reads
# schema-version -- and runs every other jq call as jq does: cr refuses
# with jq's own error, never calling the config malformed.
mkdir -p "$SANDBOX/jq-broken"
cat >"$SANDBOX/jq-broken/jq" <<EOF
#!/bin/sh
case "\$*" in
  *schema-version*)
    echo "jq: error: the config check broke" >&2
    exit 5
    ;;
esac
exec "$JQ" "\$@"
EOF
chmod +x "$SANDBOX/jq-broken/jq"
design_config 'cr-design-args: ""'
for flags in --design --cr-strict; do
  PATH="$SANDBOX/jq-broken:$PATH" run_cr "$REPO" "$flags" x
  check "$RC:$ERR:$(no_claude)" "1:jq: error: the config check broke
cr: jq failed checking $CC_CONFIG:" "config, jq failing on the check, $flags: jq's error, then cr's refusal"
done

design_config 'cr-design-args: ""'
chmod 000 "$CC_CONFIG"
config_refusal "an unreadable config" "cannot read $CC_CONFIG"
chmod 644 "$CC_CONFIG"

# yq missing, or not mikefarah v4+, is refused on every launch, with a
# config or without one, with --design or without it. The no-yq PATH holds
# every tool cr runs but yq.
for config in yes no; do
  if [ "$config" = no ]; then rm "$CC_CONFIG"; fi
  for flags in --design --cr-strict; do
    mv "$SANDBOX/no-yq/yq" "$SANDBOX/aside-yq"
    reset
    (cd "$REPO" && PATH="$SANDBOX/no-yq" /bin/bash "$CR" "$flags" x) >/dev/null 2>"$SANDBOX/stderr"
    check "$?:$(cat "$SANDBOX/stderr"):$(no_claude)" "1:cr: yq is not on PATH; it needs mikefarah yq v4 or higher:" \
      "config $config, no yq, $flags: exit 1 naming yq, claude does not run"
    mv "$SANDBOX/aside-yq" "$SANDBOX/no-yq/yq"
    for fake in "yq-python|yq 3.2.3" "yq-v3|yq (https://github.com/mikefarah/yq/) version 3.4.1"; do
      PATH="$SANDBOX/${fake%%|*}:$PATH" run_cr "$REPO" "$flags" x
      check "$RC:$ERR:$(no_claude)" "1:cr: yq is not mikefarah yq v4 or higher: ${fake#*|}:" \
        "config $config, ${fake%%|*}, $flags: exit 1 naming the yq, claude does not run"
    done
  done
done

# Without the config, cr runs yq only for its version; with it, cr reads
# the config with yq on every launch.
PATH="$SANDBOX/yq-spy:$PATH" run_cr "$REPO" x --model opus
check "$RC:$(cat "$SANDBOX/yq.calls" 2>/dev/null)" "0:--version" "no config, no --design: yq runs only for its version"
check "$(sed -n '9,$p' "$SANDBOX/claude.args")" "$(lines --model opus)" "no --design: no design argument"
PATH="$SANDBOX/yq-spy:$PATH" run_cr "$REPO" --design x
check "$RC:$(cat "$SANDBOX/yq.calls" 2>/dev/null)" "0:--version" "no config, --design: yq runs only for its version"
design_config 'cr-design-args: "--effort high"'
PATH="$SANDBOX/yq-spy:$PATH" run_cr "$REPO" x --model opus
check "$RC:$([ -s "$SANDBOX/yq.calls" ] && echo called):$(sed -n '9,$p' "$SANDBOX/claude.args")" \
  "0:called:$(lines --model opus)" "a config, no --design: cr reads it with yq, and adds no design argument"
rm "$CC_CONFIG"

# --- bin/cr: the issue flags ------------------------------------------------
NAMING_TOOLS="$(lines --allowedTools 'Skill(sdlc:reference-resolution)' 'Skill(issues:issue-view)' \
  'Bash(github-ref item *)' 'Bash(issue-view *)')"

# naming_args <prompt> <name> -- the naming run's expected arguments.
naming_args() {
  lines -p "$1" --name "$2" --output-format json
  printf '%s\n' "$NAMING_TOOLS"
}

# no_naming -- empty when the naming run did not run.
no_naming() {
  [ ! -f "$SANDBOX/naming.args" ] || echo named
}

run_cr "$REPO/sub" --issues 7 '#8' --model opus
check "$RC" "0" "--issues: exit 0"
check "$(cat "$SANDBOX/naming.args")" "$(naming_args "/sdlc:orchestrate-slug 7 #8" "cr naming #7 #8 my-repo")" \
  "--issues: the naming run is named after the issues and the repo, and gets only the allowed tools"
check_contains "$(cat "$SANDBOX/naming.env")" "pwd=$REPO
" "--issues: the naming run runs at the repo root"
check "$ARGS" "$(lines --name "Fix the thing #7 #8 my-repo" --remote-control \
  --debug-file "$HOME/.claude/logs/Fix the thing #7 #8 my-repo" --allowedTools Grep Glob --model opus)" \
  "--issues: the session and its debug log take the slug line, trailing whitespace removed, then the repo; no prompt"

run_cr "$REPO" --orchestrate 7 '#8' --allowedTools Bash
check "$RC:$ARGS" "0:$(lines --name "Fix the thing #7 #8 my-repo" --remote-control \
  --debug-file "$HOME/.claude/logs/Fix the thing #7 #8 my-repo" "/sdlc:orchestrate 7 #8" --allowedTools Grep Glob \
  --allowedTools Bash)" "--orchestrate: the prompt follows --debug-file's value, ahead of every option taking several values"
run_cr "$REPO" --orchestrate-ready '#7'
check "$RC:$(sed -n 6p "$SANDBOX/claude.args"):$(grep -c orchestrate "$SANDBOX/claude.args")" "0:/sdlc:orchestrate-ready #7:1" \
  "--orchestrate-ready: the prompt is /sdlc:orchestrate-ready with the issues as given"
check "$(sed -n 2p "$SANDBOX/naming.args")" "/sdlc:orchestrate-slug #7" "--orchestrate-ready: the naming run gets the issues as given"

run_cr "$REPO" --name-prefix "WIP x" --issues 7
check "$RC:$(sed -n 2p "$SANDBOX/claude.args")" "0:WIP x: Fix the thing #7 my-repo" "--name-prefix: the session is <text>: <slug-line> <repo>"
check "$(sed -n 5p "$SANDBOX/claude.args")" "$HOME/.claude/logs/WIP x: Fix the thing #7 my-repo" "--name-prefix: the debug log takes the name"

echo '{"is_error": false, "result": "anything at all #8."}' >"$SANDBOX/naming.out"
run_cr "$REPO" --issues 7 8
check "$RC:$(sed -n 2p "$SANDBOX/claude.args")" "0:anything at all #8. my-repo" \
  "--issues: any non-empty result is the slug line, whatever its content"
rm "$SANDBOX/naming.out"

# --design with every issue flag, and every leading option in any order.
for flag in --issues --orchestrate --orchestrate-ready; do
  run_cr "$REPO" --name-prefix p --design --cr-strict "$flag" 7 --model opus
  check "$RC:$(sed -n 2p "$SANDBOX/claude.args")" "0:p: Fix the thing #7 my-repo" "--design $flag: the slug-derived name"
  check "$(sed -n '/^--effort$/,$p' "$SANDBOX/claude.args")" "$(lines --effort medium --model opus)" \
    "--design $flag: the design arguments reach the session"
  check "$(cat "$SANDBOX/naming.args")" "$(naming_args "/sdlc:orchestrate-slug 7" "cr naming #7 my-repo")" \
    "--design $flag: the naming run gets no design argument and no --settings"
done

# The scratch files for the naming run's stderr and the inline design
# settings are made under TMPDIR, and removed on exit.
mkdir -p "$SANDBOX/tmp"
TMPDIR="$SANDBOX/tmp" run_cr "$REPO" --design --orchestrate 7
check "$RC:$(merged .):$(ls -A "$SANDBOX/tmp")" "0:$DESIGN_DEFAULT:" \
  "--design --orchestrate: the scratch files under TMPDIR are removed on exit"

# The naming run runs as the --as account and its GitHub user.
run_cr "$REPO" --design --as work_1-a --name-prefix p --orchestrate 7
check "$RC:$(cat "$SANDBOX/naming.env")" "0:$(lines "pwd=$REPO" "ccd=$ACCOUNT" ght=account-token)" \
  "--as before the issue flag: the naming run has the account's CLAUDE_CONFIG_DIR and GH_TOKEN"
check "$(sed -n '/^--debug-file$/{n;p;}' "$SANDBOX/claude.args")" "$ACCOUNT/logs/p: Fix the thing #7 my-repo" \
  "--as with an issue flag: the debug log is the account's"

# The naming run fails, prints what cr cannot read, returns nothing, or
# reports an error.
NAMING_FAILED="cr: the session-naming skill failed: /sdlc:orchestrate-slug"
echo "boom" >"$SANDBOX/naming.err"
echo 3 >"$SANDBOX/naming.rc"
run_cr "$REPO" --orchestrate 7
check "$RC:$ERR:$(no_claude)" "1:${ROOT_LINE}$NAMING_FAILED 7: the naming run exited 3; launching nothing
cr: the naming run's stderr: boom
cr: the naming run's result: Fix the thing #7:" \
  "the naming run exits non-zero: exit 1 naming the step and quoting the run's stderr and result, the session does not launch"
rm "$SANDBOX/naming.rc"
# jq's own error, when it has one, comes above cr's lines: output that is
# not JSON fails the is_error read, and JSON with no string result fails
# the result read with no error of jq's.
for out in "not json" '{"result": 5}' '{"other": "x"}'; do
  echo "$out" >"$SANDBOX/naming.out"
  jq_err=$(printf '%s' "$out" | "$JQ" -r 'objects | .is_error == true' 2>&1 >/dev/null)
  run_cr "$REPO" --issues 7
  check "$RC:$ERR:$(no_claude)" "1:${ROOT_LINE}${jq_err:+$jq_err
}$NAMING_FAILED 7: cr cannot read the naming run's output; launching nothing
cr: the naming run's stderr: boom:" \
    "the naming run prints '$out': exit 1 with jq's error, if any, quoting its stderr, the session does not launch"
done
check_contains "$(printf '%s' "not json" | "$JQ" -r 'objects | .is_error == true' 2>&1 >/dev/null)" "jq: parse error" \
  "the naming run prints 'not json': jq has an error of its own to show"
printf '%s\n' '{"result": " \n\t"}' >"$SANDBOX/naming.out"
run_cr "$REPO" --issues 7
check "$RC:$ERR:$(no_claude)" "1:${ROOT_LINE}$NAMING_FAILED 7: the naming run returned an empty result; launching nothing
cr: the naming run's stderr: boom:" \
  "the naming run returns only whitespace: exit 1 quoting its stderr, the session does not launch"
printf '%s\n' '{"is_error": true, "result": "API Error: 500\n"}' >"$SANDBOX/naming.out"
run_cr "$REPO" --orchestrate 7 8
check "$RC:$ERR:$(no_claude)" "1:${ROOT_LINE}$NAMING_FAILED 7 8: the naming run reported an error; launching nothing
cr: the naming run's stderr: boom
cr: the naming run's result: API Error: 500:" \
  "the naming run reports an error: exit 1 naming the step and quoting the run's stderr and result, the session does not launch"
printf '%s\n' '{"is_error": true}' >"$SANDBOX/naming.out"
run_cr "$REPO" --issues 7
check "$RC:$ERR:$(no_claude)" "1:${ROOT_LINE}$NAMING_FAILED 7: the naming run reported an error; launching nothing
cr: the naming run's stderr: boom:" \
  "the naming run reports an error with no result: exit 1 quoting its stderr, the session does not launch"
rm "$SANDBOX/naming.err" "$SANDBOX/naming.out"

# bad_flags <label> <message> <arg>… -- cr refuses the arguments with exit 1
# and the message, running neither the naming run nor the session.
bad_flags() {
  local label=$1 message=$2
  shift 2
  run_cr "$REPO" "$@"
  check "$RC:$ERR:$(no_claude)$(no_naming)" "1:cr: $message:" "$label: exit 1 with a message, nothing runs"
}
bad_flags "--design twice" "--design is given twice" --design --cr-strict --design x
bad_flags "--name-prefix twice" "--name-prefix is given twice" --name-prefix a --name-prefix b --issues 7
bad_flags "two issue flags" "give at most one of --issues, --orchestrate and --orchestrate-ready" --issues 7 --orchestrate 8
bad_flags "two issue flags, no issue between" "--issues needs at least one issue, as N or #N" --issues --orchestrate 8
bad_flags "--name-prefix=<text>" "spell the prefix as '--name-prefix <text>', not '--name-prefix=x'" --name-prefix=x --issues 7
bad_flags "--name-prefix empty" "--name-prefix needs non-empty text" --name-prefix "" --issues 7
bad_flags "--name-prefix with no text" "--name-prefix needs non-empty text" --name-prefix
bad_flags "--name-prefix without an issue flag" \
  "--name-prefix needs one of --issues, --orchestrate and --orchestrate-ready" --name-prefix x foo
for flag in --issues --orchestrate --orchestrate-ready; do
  bad_flags "$flag with no issue" "$flag needs at least one issue, as N or #N" "$flag"
  bad_flags "$flag then a flag" "$flag needs at least one issue, as N or #N" "$flag" --model opus
  for bad in 7x '#' '' '##7' owner/repo#7; do
    bad_flags "$flag '$bad'" "$flag: '$bad' is not an issue; give each as N or #N" "$flag" 7 "$bad"
  done
done

# --- bin/cr: plugin overrides -----------------------------------------------
SET_DEFAULT="$XDG_STATE_HOME/cc-tools/plugin-overrides/default"
SET_ACCOUNT="$XDG_STATE_HOME/cc-tools/plugin-overrides/work_1-a"
OVERRIDE_SHA=0123456789abcdef0123456789abcdef01234567

# make_cpo <dir> <label> -- a cc-tools at <dir> whose cr-plugin-override
# appends `<label> <arguments> ccd=<CLAUDE_CONFIG_DIR>` to $SANDBOX/cpo.calls;
# its prune prints a line and, with $SANDBOX/cpo.selfclear present, removes
# the default set's cc-tools, as clearing a merged cc-tools override does;
# its list prints $SANDBOX/cpo.list. It exits with the status in
# $SANDBOX/cpo.<subcommand>.rc, 0 when absent.
make_cpo() {
  mkdir -p "$1/bin"
  cat >"$1/bin/cr-plugin-override" <<EOF
#!/bin/sh
echo "$2 \$* ccd=\${CLAUDE_CONFIG_DIR-unset}" >>"$SANDBOX/cpo.calls"
case "\$1" in
  prune)
    echo "cleared something"
    [ ! -f "$SANDBOX/cpo.selfclear" ] || /bin/rm -rf "$SET_DEFAULT/cc-tools"
    ;;
  list) /bin/cat "$SANDBOX/cpo.list" 2>/dev/null ;;
esac
exit "\$(/bin/cat "$SANDBOX/cpo.\$1.rc" 2>/dev/null || echo 0)"
EOF
}
make_cpo "$SANDBOX/cc-installed" installed
echo "[$(entry github-tools@thevoskamps true "$GITHUB_TOOLS")," \
  "$(entry cc-tools@thevoskamps true "$SANDBOX/cc-installed")]" >"$SANDBOX/plugins.json"

# run_ovr <arg>… -- run_cr in the repo, forgetting the previous
# cr-plugin-override calls; leaves CPO too.
run_ovr() {
  rm -f "$SANDBOX/cpo.calls"
  run_cr "$REPO" "$@"
  CPO=$(cat "$SANDBOX/cpo.calls" 2>/dev/null)
}

# The launch's arguments without and with the set.
PLAIN_ARGS=$(lines --name "x my-repo" --remote-control --debug-file "$HOME/.claude/logs/x my-repo" --allowedTools Grep Glob)
SET_ARGS=$(lines --name "x my-repo" --remote-control --plugin-dir "$SET_DEFAULT" \
  --debug-file "$HOME/.claude/logs/x my-repo" --allowedTools Grep Glob)

run_ovr x
check "$RC:$ARGS" "0:$PLAIN_ARGS" "overrides on, an empty set: the claude command line without the feature"
check "$CPO" "$(lines "installed prune ccd=unset" "installed list ccd=unset")" \
  "overrides on: the installed cr-plugin-override prunes, then lists, with CLAUDE_CONFIG_DIR unset"

printf 'alpha\t#5\tpr\tgithub.com/o/r\t%s\nbeta\tmain\tbranch\tgithub.com/o/r\t%s\n' "$OVERRIDE_SHA" "$OVERRIDE_SHA" \
  >"$SANDBOX/cpo.list"
run_ovr x
check "$RC:$ARGS" "0:$SET_ARGS" "overrides on, a set holding plugins: --plugin-dir names the default set"
check_contains "$ERR" "cleared something
cr: plugin override: alpha from #5 at $OVERRIDE_SHA
cr: plugin override: beta from main at $OVERRIDE_SHA
" "overrides on: prune's output, then each remaining override, on stderr"
check_lacks "$ERR" "press Enter" "cr-plugin-overrides-confirm absent: no prompt"

run_ovr --as work_1-a x
check "$RC:$(sed -n 5p "$SANDBOX/claude.args")" "0:$SET_ACCOUNT" "--as: --plugin-dir names the account's set"
check "$CPO" "$(lines "installed prune ccd=$ACCOUNT" "installed list ccd=$ACCOUNT")" \
  "--as: cr-plugin-override runs with CLAUDE_CONFIG_DIR set to the account's directory"

for flags in "--no-plugin-overrides" "--cr-strict --no-plugin-overrides --design"; do
  read -ra words <<<"$flags"
  run_ovr "${words[@]}" x
  check "$RC:$CPO:$(grep -c '^--plugin-dir$' "$SANDBOX/claude.args")" "0::0" \
    "$flags: no prune, no list, no --plugin-dir"
done
design_config "cr-plugin-overrides: false"
run_ovr x
check "$RC:$CPO:$ARGS" "0::$PLAIN_ARGS" "cr-plugin-overrides false: no prune, no --plugin-dir"
run_ovr --plugin-overrides x
check "$RC:$ARGS:$(printf '%s' "$CPO" | grep -c prune)" "0:$SET_ARGS:1" \
  "cr-plugin-overrides false, --plugin-overrides: loaded for this launch"
design_config "cr-plugin-overrides: true"
run_ovr x
check "$RC:$ARGS" "0:$SET_ARGS" "cr-plugin-overrides true: loaded"
rm "$CC_CONFIG"
bad_flags "both override flags" "give at most one of --plugin-overrides and --no-plugin-overrides" \
  --plugin-overrides --as work_1-a --no-plugin-overrides x
bad_flags "--no-plugin-overrides twice" "--no-plugin-overrides is given twice" --no-plugin-overrides --no-plugin-overrides x

# The set's cc-tools and github-tools run in place of the installed ones.
make_cpo "$SET_DEFAULT/cc-tools" override
mkdir -p "$SET_DEFAULT/github-tools/bin"
cat >"$SET_DEFAULT/github-tools/bin/github-ref" <<EOF
#!/bin/sh
echo "\$*" >>"$SANDBOX/ghref.calls"
echo "github.com|owner|my-repo"
EOF
rm -f "$SANDBOX/ghref.calls"
run_ovr x
check "$RC:$CPO" "0:$(lines "override prune ccd=unset" "override list ccd=unset")" \
  "cc-tools in the set: its cr-plugin-override prunes and lists"
check "$(cat "$SANDBOX/ghref.calls" 2>/dev/null)" "origin" "github-tools in the set: its github-ref resolves the origin"
: >"$SANDBOX/cpo.selfclear"
run_ovr x
check "$RC:$CPO" "0:$(lines "override prune ccd=unset" "installed list ccd=unset")" \
  "prune clears the set's cc-tools, cr not run from it: the installed cr-plugin-override lists"

# cr run from the set's cc-tools, as the resolver runs it: when prune
# clears that override, cr refuses the launch, whatever cc-tools is
# installed -- one with cr-plugin-override, one predating it, or none.
SELF_REFUSAL="cr: cr-plugin-override prune cleared the cc-tools override this cr runs from, so it launches nothing; run cr again to launch the installed cc-tools, or add another cc-tools override and run cr again"
mkdir -p "$SANDBOX/cc-old/bin"
for installed in cc-installed cc-old none; do
  make_cpo "$SET_DEFAULT/cc-tools" override
  cp "$CR" "$SET_DEFAULT/cc-tools/bin/cr"
  if [ "$installed" = none ]; then
    echo "[$(entry github-tools@thevoskamps true "$GITHUB_TOOLS")]" >"$SANDBOX/plugins.json"
  else
    echo "[$(entry github-tools@thevoskamps true "$GITHUB_TOOLS")," \
      "$(entry cc-tools@thevoskamps true "$SANDBOX/$installed")]" >"$SANDBOX/plugins.json"
  fi
  rm -f "$SANDBOX/cpo.calls"
  reset
  (cd "$REPO" && PATH="$SANDBOX/bin:$PATH" /bin/bash "$SET_DEFAULT/cc-tools/bin/cr" x) >/dev/null 2>"$SANDBOX/stderr"
  RC=$?
  check "$RC:$(no_claude):$(cat "$SANDBOX/cpo.calls")" "1::override prune ccd=unset" \
    "prune clears the cc-tools override cr runs from, installed $installed: exit 1, nothing listed, claude does not run"
  check "$(sed '$!d' "$SANDBOX/stderr")" "$SELF_REFUSAL" \
    "prune clears the cc-tools override cr runs from, installed $installed: stderr says so and names both ways on"
done
# With the override kept, cr run from it launches.
rm "$SANDBOX/cpo.selfclear"
make_cpo "$SET_DEFAULT/cc-tools" override
cp "$CR" "$SET_DEFAULT/cc-tools/bin/cr"
reset
(cd "$REPO" && PATH="$SANDBOX/bin:$PATH" /bin/bash "$SET_DEFAULT/cc-tools/bin/cr" x) >/dev/null 2>"$SANDBOX/stderr"
check "$?:$(no_claude)" "0:ran" "cr run from the set's cc-tools, prune keeps it: claude runs"
echo "[$(entry github-tools@thevoskamps true "$GITHUB_TOOLS")," \
  "$(entry cc-tools@thevoskamps true "$SANDBOX/cc-installed")]" >"$SANDBOX/plugins.json"
rm -r "$SET_DEFAULT"
rm -f "$SANDBOX/ghref.calls"
run_ovr x
check "$(cat "$SANDBOX/ghref.calls" 2>/dev/null)" "" "github-tools not in the set: the installed github-ref"

echo 3 >"$SANDBOX/cpo.prune.rc"
run_ovr x
check "$RC:$(no_claude)" "1:" "prune fails: exit 1, claude does not run"
check_contains "$ERR" "cr: cr-plugin-override prune failed; give --no-plugin-overrides to launch without the overrides" \
  "prune fails: stderr says so and names the way out"
run_ovr --no-plugin-overrides x
check "$RC:$(no_claude)" "0:ran" "prune fails, --no-plugin-overrides: claude runs"
rm "$SANDBOX/cpo.prune.rc"

# The naming run loads the set too.
run_ovr --issues 7
check "$RC:$(cat "$SANDBOX/naming.args")" "0:$(lines -p "/sdlc:orchestrate-slug 7" --name "cr naming #7 my-repo" \
  --plugin-dir "$SET_DEFAULT" --output-format json)
$NAMING_TOOLS" "an issue flag: the naming run gets --plugin-dir too"

# cr-plugin-overrides-confirm: cr waits for Enter after printing the
# overrides, and only then launches.
design_config "cr-plugin-overrides-confirm: true"
mkfifo "$SANDBOX/enter"
reset
(cd "$REPO" && PATH="$SANDBOX/bin:$PATH" /bin/bash "$CR" x) <"$SANDBOX/enter" >/dev/null 2>"$SANDBOX/stderr" &
CR_PID=$!
exec 7>"$SANDBOX/enter"
sleep 2
WAITING=$(no_claude)
echo >&7
exec 7>&-
wait "$CR_PID"
RC=$?
check "$WAITING:$RC:$(no_claude)" ":0:ran" "cr-plugin-overrides-confirm true: no launch until Enter, then claude runs"
check_contains "$(cat "$SANDBOX/stderr")" "cr: plugin override: beta from main at $OVERRIDE_SHA
cr: press Enter to launch with these overrides" "cr-plugin-overrides-confirm true: the prompt follows the overrides"
# stdin ending before Enter, at once or after a partial line: refused.
for input in /dev/null "$SANDBOX/partial-line"; do
  printf 'y' >"$SANDBOX/partial-line"
  run_ovr x <"$input"
  check "$RC:$(no_claude)" "1:" "cr-plugin-overrides-confirm true, stdin ${input##*/}: exit 1, claude does not run"
  check "$(sed '$!d' "$SANDBOX/stderr")" \
    "cr: stdin ended before Enter was pressed, so the overrides are not confirmed; launching nothing" \
    "cr-plugin-overrides-confirm true, stdin ${input##*/}: stderr says the overrides are not confirmed"
done
rm "$SANDBOX/cpo.list"
run_ovr x </dev/null
check "$RC:$ARGS" "0:$PLAIN_ARGS" "cr-plugin-overrides-confirm true, an empty set: no --plugin-dir"
check_lacks "$ERR" "press Enter" "cr-plugin-overrides-confirm true, an empty set: no prompt"
rm "$CC_CONFIG"
echo "$PLUGINS_WITH_GITHUB_TOOLS" >"$SANDBOX/plugins.json"

# No enabled cc-tools listed and none in the set, or a cc-tools with no
# cr-plugin-override: cr refuses, naming what is missing, before it reads
# anything else, whatever the flags.
for flags in x "--no-plugin-overrides x"; do
  read -ra words <<<"$flags"
  echo "[$(entry github-tools@thevoskamps true "$GITHUB_TOOLS"), $(entry cc-tools@thevoskamps false "$CC_TOOLS")]" \
    >"$SANDBOX/plugins.json"
  run_cr "$REPO" "${words[@]}"
  check "$RC:$ERR:$(no_claude):$GH" \
    "1:cr: no enabled cc-tools@thevoskamps is installed and the plugin override set $SET_DEFAULT holds no cc-tools; install or enable cc-tools@thevoskamps to use cr::" \
    "$flags, no cc-tools installed or in the set: exit 1 naming cc-tools, nothing runs"
  echo "[$(entry github-tools@thevoskamps true "$GITHUB_TOOLS"), $(entry cc-tools@thevoskamps true "$SANDBOX/cc-old")]" \
    >"$SANDBOX/plugins.json"
  run_cr "$REPO" "${words[@]}"
  check "$RC:$ERR:$(no_claude):$GH" \
    "1:cr: cc-tools has no cr-plugin-override at $SANDBOX/cc-old/bin/cr-plugin-override; update cc-tools@thevoskamps to use cr::" \
    "$flags, the installed cc-tools has no cr-plugin-override: exit 1 naming it, nothing runs"
done
echo "$PLUGINS_WITH_GITHUB_TOOLS" >"$SANDBOX/plugins.json"

# This checkout's cr-plugin-override, as the installed one: with gh
# unreachable its prune fails and cr launches nothing; an override its
# prune keeps, the pull request open at the same head, is loaded; and after
# its clear the next launch loads nothing.
mkdir -p "$SET_DEFAULT/alpha/.claude-plugin"
printf 'source: "#5"\nkind: "pr"\nrepository: "github.com/o/r"\ncommit: "%s"\nref: "refs/pull/5/head"\n' \
  "$OVERRIDE_SHA" >"$SET_DEFAULT/alpha/.cr-plugin-override.yml"
echo 1 >"$SANDBOX/gh.rc"
run_cr "$REPO" x
check "$RC:$(no_claude)" "1:" "the real cr-plugin-override, gh unreachable: exit 1, claude does not run"
check_contains "$ERR" "cr-plugin-override: cannot look up pull request 5 in github.com/o/r for alpha: " \
  "the real cr-plugin-override, gh unreachable: stderr names what prune could not reach"
check_contains "$ERR" "cr: cr-plugin-override prune failed" \
  "the real cr-plugin-override, gh unreachable: stderr says prune failed"
check "$([ -f "$SET_DEFAULT/alpha/.cr-plugin-override.yml" ] && echo kept)" "kept" \
  "the real cr-plugin-override, gh unreachable: the override is left in place"
rm "$SANDBOX/gh.rc"
printf '{"state": "open", "merged_at": null, "head": {"sha": "%s"}, "base": {"ref": "main"}}\n' "$OVERRIDE_SHA" \
  >"$SANDBOX/gh.api"
run_cr "$REPO" x
check "$RC:$ARGS" "0:$SET_ARGS" "the real cr-plugin-override, an override kept: --plugin-dir names the set"
check_contains "$ERR" "cr: plugin override: alpha from #5 at $OVERRIDE_SHA" \
  "the real cr-plugin-override, an override kept: printed on stderr"
(cd "$REPO" && PATH="$SANDBOX/bin:$GITHUB_TOOLS/bin:$PATH" /bin/bash "$TEST_DIR/../bin/cr-plugin-override" clear) >/dev/null
run_cr "$REPO" x
check "$RC:$ARGS" "0:$PLAIN_ARGS" "the real cr-plugin-override, after clear: no --plugin-dir"
rm "$SANDBOX/gh.api"
rm -r "$XDG_STATE_HOME/cc-tools/plugin-overrides"

# --- bin/cr: a repo with no origin ------------------------------------------
run_cr "$LOCAL" x
check "$(sed -n 2p "$SANDBOX/claude.args")" "x (local)" "no origin: the repo is named (local)"

# local_layers <dir> -- one file per layer but the account's, the committed
# one in <dir>. Of these, only host and committed may reach claude under
# the local identity.
local_layers() {
  mkdir -p "$CFG/github.com/owner" "$1/.cc-tools"
  echo '{"order": ["host"]}' >"$HOST_L"
  echo '{"order": ["owner"]}' >"$OWNER_L"
  echo '{"order": ["machine"]}' >"$MACHINE_L"
  echo '{"order": ["committed"]}' >"$1/.cc-tools/cr-settings.json"
}

local_layers "$LOCAL"
run_cr "$LOCAL" x
check "$RC:$(merged .order)" '0:["host","committed"]' "no origin: only the host and committed layers apply"
check "$GH" "" "no origin: no gh call"
check "$(dirname "$(settings_arg)")" "$XDG_STATE_HOME/cc-tools/local" "no origin: the merged file is under local/"
rm -r "$CFG" "$LOCAL/.cc-tools"

run_cr "$LOCAL" --cr-strict x
check "$RC" "1" "--cr-strict, no origin: exit 1"
check "$ERR" "cr: --cr-strict: this git repo has no 'origin' remote" "--cr-strict, no origin: stderr says why"
check "$ARGS" "" "--cr-strict, no origin: claude does not run"

run_cr "$REPO" --cr-strict x
check "$RC:$(sed -n 2p "$SANDBOX/claude.args")" "0:x my-repo" "--cr-strict with an origin: claude runs"

run_cr "$REPO" x --cr-strict
check "$(sed -n '9,$p' "$SANDBOX/claude.args")" "--cr-strict" "--cr-strict not first: passed to claude"

# --- bin/cr: outside a git repo ---------------------------------------------
PLAIN="$SANDBOX/plain"
mkdir -p "$PLAIN"
run_cr "$PLAIN" --cr-strict x
check "$RC" "1" "--cr-strict outside a repo: exit 1"
check "$ERR" "fatal: not a git repository (or any of the parent directories): .git
cr: --cr-strict: not inside a git repo" "--cr-strict outside a repo: stderr says why, below git's error"
check "$ARGS:$([ -e "$PLAIN/.git" ] && echo git)" ":" "--cr-strict outside a repo: no claude, no git init"

run_cr "$PLAIN" x
check "$RC:$(sed -n 2p "$SANDBOX/claude.args")" "0:x (local)" "outside a repo: the repo is named (local)"
check_contains "$ENV" "git=yes" "outside a repo: claude runs inside a fresh git init"
check_contains "$ENV" "pwd=$PLAIN
" "outside a repo: claude runs from the current directory"
check "$([ -e "$PLAIN/.git" ] && echo left)" "" "outside a repo: the .git is removed on exit"
check "$(grep -c 'not a git repository' "$SANDBOX/stderr")" "0" "outside a repo: git's 'not a git repository' is not shown"

# Any other failure of the repo check refuses the launch, below git's error.
mkdir -p "$SANDBOX/badgit"
cat >"$SANDBOX/badgit/git" <<'EOF'
#!/bin/sh
echo "fatal: detected dubious ownership in repository at '/x'" >&2
exit 128
EOF
chmod +x "$SANDBOX/badgit/git"
reset
(cd "$PLAIN" && PATH="$SANDBOX/badgit:$SANDBOX/bin:$PATH" /bin/bash "$CR" x) >/dev/null 2>"$SANDBOX/stderr"
RC=$?
check "$RC:$(cat "$SANDBOX/stderr")" "1:fatal: detected dubious ownership in repository at '/x'
cr: cannot tell whether $PLAIN is inside a git repo" "repo check fails otherwise: refused below git's error"
check "$(cat "$SANDBOX/claude.args" 2>/dev/null):$([ -e "$PLAIN/.git" ] && echo git)" ":" \
  "repo check fails otherwise: no claude, no git init"

# A .git git cannot use refuses the launch and is left as it was: a
# directory that holds no repo, a file and a symlink that name nothing, and
# an empty directory in a parent directory.
DAMAGED="$SANDBOX/damaged"
mkdir -p "$DAMAGED/dir/.git" "$DAMAGED/file" "$DAMAGED/link" "$DAMAGED/parent/.git" "$DAMAGED/parent/sub"
echo keep >"$DAMAGED/dir/.git/keep"
echo "gitdir: /nowhere" >"$DAMAGED/file/.git"
ln -s /nowhere "$DAMAGED/link/.git"
# Git names the path at fault for all but the file, whose path some versions
# print as (null).
for c in "dir:'$DAMAGED/dir/.git'" "file:" "link:'$DAMAGED/link/.git'" "parent/sub:'$DAMAGED/parent/.git'"; do
  d="$DAMAGED/${c%%:*}"
  run_cr "$d" x
  check_contains "$ERR" "fatal: not a git repository: ${c#*:}" "unusable .git, ${c%%:*}: git's own error is shown"
  check "$RC:$ARGS:$(tail -n 1 "$SANDBOX/stderr")" "1::cr: cannot tell whether $d is inside a git repo" \
    "unusable .git, ${c%%:*}: refused, no claude"
done
check "$(ls -A "$DAMAGED/dir/.git"):$(cat "$DAMAGED/file/.git"):$(readlink "$DAMAGED/link/.git")" \
  "keep:gitdir: /nowhere:/nowhere" "unusable .git: left as it was"
check "$([ -d "$DAMAGED/parent/.git" ] && echo kept):$(ls -A "$DAMAGED/parent/.git")$(ls -A "$DAMAGED/parent/sub")" "kept:" \
  "unusable .git in a parent: left as it was, and no git init"

# A GIT_DIR that names no repo refuses the launch, an empty one included.
for gd in /nowhere .git ""; do
  GIT_DIR=$gd run_cr "$PLAIN" x
  check "$RC:$ARGS:$ERR" "1::fatal: not a git repository: '$gd'
cr: cannot tell whether $PLAIN is inside a git repo" "GIT_DIR='$gd' naming no repo: refused below git's error"
  check "$([ -e "$PLAIN/.git" ] && echo git)" "" "GIT_DIR='$gd' naming no repo: no git init"
done

# A usable repo above a ceiling is one git was told not to look for, so the
# directory below it is outside a repo.
git init -q "$SANDBOX/ceiling"
mkdir -p "$SANDBOX/ceiling/sub"
GIT_CEILING_DIRECTORIES="$SANDBOX/ceiling" run_cr "$SANDBOX/ceiling/sub" x
check "$RC:$(sed -n 2p "$SANDBOX/claude.args")" "0:x (local)" "a usable repo above the ceiling: outside a repo"
check "$([ -d "$SANDBOX/ceiling/.git" ] && echo kept):$([ -e "$SANDBOX/ceiling/sub/.git" ] && echo left)" "kept:" \
  "a usable repo above the ceiling: kept, and cr's own .git removed"

# A git whose `init` fails leaves a partial .git, which cr removes; a .git
# another program creates after the repo check is not cr's to remove.
# run_init_cr <name> -- run bin/cr from the empty $SANDBOX/<name>-dir with the
# git on stdin first on PATH; leaves RC, and stderr in $SANDBOX/stderr.
run_init_cr() {
  mkdir -p "$SANDBOX/$1" "$SANDBOX/$1-dir"
  cat >"$SANDBOX/$1/git"
  chmod +x "$SANDBOX/$1/git"
  reset
  (cd "$SANDBOX/$1-dir" && PATH="$SANDBOX/$1:$SANDBOX/bin:$PATH" /bin/bash "$CR" x) >/dev/null 2>"$SANDBOX/stderr"
  RC=$?
}
REAL_GIT=$(command -v git)
run_init_cr init-fails <<EOF
#!/bin/sh
if [ "\$1" = init ]; then "$REAL_GIT" -c init.defaultBranch=bad..name "\$@"; exit; fi
exec "$REAL_GIT" "\$@"
EOF
check "$RC:$(tail -n 1 "$SANDBOX/stderr"):$(ls -A "$SANDBOX/init-fails-dir")" "1:cr: git init failed:" \
  "git init fails: refused, and the partial .git is removed"
run_init_cr init-raced <<EOF
#!/bin/sh
"$REAL_GIT" "\$@"
rc=\$?
[ "\$1" != rev-parse ] || "$REAL_GIT" init -q
exit "\$rc"
EOF
check "$RC:$(cat "$SANDBOX/stderr")" \
  "1:cr: $SANDBOX/init-raced-dir/.git was created while cr was starting; launching nothing" \
  "a .git created after the repo check: refused"
check "$([ -f "$SANDBOX/init-raced-dir/.git/HEAD" ] && echo kept)" "kept" "a .git created after the repo check: left alone"

# run_tool_cr <name> <tool> -- run bin/cr from the empty $SANDBOX/<name>-dir
# with the <tool> on stdin first on PATH; leaves RC, and stderr in
# $SANDBOX/stderr.
run_tool_cr() {
  mkdir -p "$SANDBOX/$1" "$SANDBOX/$1-dir"
  cat >"$SANDBOX/$1/$2"
  chmod +x "$SANDBOX/$1/$2"
  (cd "$SANDBOX/$1-dir" && PATH="$SANDBOX/$1:$SANDBOX/bin:$PATH" /bin/bash "$CR" x) >/dev/null 2>"$SANDBOX/stderr"
  RC=$?
}

# Another program's .git of each kind, put at ./.git in each interval between
# cr's steps, from before cr creates its own to after it has removed it. A
# tool cr runs at the interval puts it there, in place of cr's own when that
# exists, and $SANDBOX/put-ran records that it did.
# put_git <kind> -- write $SANDBOX/put, the command the stub tools run.
put_git() {
  cat >"$SANDBOX/put" <<EOF
#!/bin/sh
: >"$SANDBOX/put-ran"
/bin/rm -f .git
case "$1" in
  dir) /bin/mkdir .git; echo mine >.git/mine ;;
  empty) /bin/mkdir .git ;;
  file) echo mine >.git ;;
  link) /bin/ln -s /nowhere .git ;;
esac
EOF
  chmod +x "$SANDBOX/put"
  rm -f "$SANDBOX/put-ran"
}
# put_state <path> -- the .git at <path> as one line, for comparison with
# what put_git <kind> makes, which put_want <kind> prints.
put_state() {
  if [ -L "$1" ]; then
    echo "link $(readlink "$1")"
  elif [ -d "$1" ]; then
    echo "dir $(ls -A "$1")"
  elif [ -f "$1" ]; then
    echo "file $(cat "$1")"
  else
    echo none
  fi
}
put_want() {
  case "$1" in
    dir) echo "dir mine" ;;
    empty) echo "dir " ;;
    file) echo "file mine" ;;
    link) echo "link /nowhere" ;;
  esac
}
launched() { [ ! -e "$SANDBOX/claude.args" ] || echo claude; }

for kind in dir empty file link; do
  put_git "$kind"
  want=$(put_want "$kind")

  # Before cr's .git exists: as cr creates its store, as it creates the repo
  # in it, as `git init` fills that, and as the symlink is created.
  for c in "mktemp:-d .cr-git.*:" "mkdir:.cr-git.*/.git:" "git:init*:" "ln:-s .cr-git.*:" "ln:-s .cr-git.*:after"; do
    tool=${c%%:*}
    when=${c##*:}
    pattern=${c#*:}
    pattern=$(printf '%s' "${pattern%:*}" | sed 's/ /\\ /g')
    n="put-$tool-$when-$kind"
    d="$SANDBOX/$n-dir"
    reset
    rm -f "$SANDBOX/put-ran"
    if [ -z "$when" ]; then
      run_tool_cr "$n" "$tool" <<EOF
#!/bin/sh
case "\$*" in $pattern) "$SANDBOX/put" ;; esac
exec "$(command -v "$tool")" "\$@"
EOF
    else
      run_tool_cr "$n" "$tool" <<EOF
#!/bin/sh
"$(command -v "$tool")" "\$@"
rc=\$?
case "\$*" in $pattern) "$SANDBOX/put" ;; esac
exit "\$rc"
EOF
    fi
    check "$([ -e "$SANDBOX/put-ran" ] && echo put):$RC:$(cat "$SANDBOX/stderr"):$(launched)" \
      "put:1:cr: $d/.git was created while cr was starting; launching nothing:" "a $kind .git put there ${when:-before} $tool: refused"
    check "$(put_state "$d/.git"):$(ls -A "$d")" "$want:.git" "a $kind .git put there ${when:-before} $tool: left as it was, and alone"
  done

  # The mark cannot be written, or `git init` fails, with another .git there.
  n="put-nomark-$kind"
  reset
  run_tool_cr "$n" mkdir <<EOF
#!/bin/sh
case "\$*" in .cr-git.*/.git) "$SANDBOX/put"; exec /bin/mkdir -m 555 "\$@" ;; esac
exec /bin/mkdir "\$@"
EOF
  check "$RC:$(tail -n 1 "$SANDBOX/stderr" | sed 's/cr-git\.[A-Za-z0-9]*/cr-git.X/'):$(launched)" \
    "1:cr: cannot write $SANDBOX/$n-dir/.cr-git.X/.git:" "the mark cannot be written, a $kind .git there: refused"
  check "$(put_state "$SANDBOX/$n-dir/.git"):$(ls -A "$SANDBOX/$n-dir")" "$want:.git" \
    "the mark cannot be written, a $kind .git there: left as it was, and alone"
  n="put-initfails-$kind"
  run_init_cr "$n" <<EOF
#!/bin/sh
if [ "\$1" = init ]; then "$SANDBOX/put"; exit 1; fi
exec "$REAL_GIT" "\$@"
EOF
  check "$RC:$(cat "$SANDBOX/stderr"):$(put_state "$SANDBOX/$n-dir/.git"):$(ls -A "$SANDBOX/$n-dir")" "1:cr: git init failed:$want:.git" \
    "git init fails with a $kind .git there: refused, and it is left as it was, and alone"

  # During the cleanup: between the check of ./.git and its renaming, and
  # once cr's own is renamed, before the store is removed.
  for c in "mv:-f .git *" "rm:-rf -- .cr-git.*"; do
    tool=${c%%:*}
    pattern=$(printf '%s' "${c#*:}" | sed 's/ /\\ /g')
    n="put-exit-$tool-$kind"
    d="$SANDBOX/$n-dir"
    reset
    rm -f "$SANDBOX/put-ran"
    run_tool_cr "$n" "$tool" <<EOF
#!/bin/sh
case "\$*" in $pattern) "$SANDBOX/put" ;; esac
exec "/bin/$tool" "\$@"
EOF
    said=$(cat "$SANDBOX/stderr")
    # The last instant a .git can appear is after cr has looked for one.
    if [ "$tool" = mv ]; then told="cr: leaving $d/.git in place: it is not the one cr created"; else told=; fi
    check "$([ -e "$SANDBOX/put-ran" ] && echo put):$RC:$said:$(launched)" "put:0:$told:claude" \
      "a $kind .git put there before the exit's $tool: cr says what it leaves"
    check "$(put_state "$d/.git"):$(ls -A "$d")" "$want:.git" "a $kind .git put there before the exit's $tool: left as it was, and alone"
  done
done

# A .git put in place of cr's own as cr renames it, and another put there
# before cr can put that one back: both are kept, and cr says where.
put_git file
reset
run_tool_cr put-twice mv <<EOF
#!/bin/sh
case "\$*" in
  -f\ .git\ *)
    "$SANDBOX/put"
    /bin/mv "\$@"
    /bin/mkdir .git
    exit 0
    ;;
esac
exec /bin/mv "\$@"
EOF
d="$SANDBOX/put-twice-dir"
kept=$(cd "$d" && echo .cr-git.*/taken/.git)
check "$RC:$(put_state "$d/.git"):$(put_state "$d/$kept")" "0:dir :file mine" "a .git that cannot be put back: kept, and so is the one in its place"
check "$(tail -n 1 "$SANDBOX/stderr")" \
  "cr: $d/.git was replaced while cr was removing its own; the replacement is kept at $d/$kept" \
  "a .git that cannot be put back: cr says where it is"

reset
run_tool_cr claim-fails ln <<'EOF'
#!/bin/sh
echo "ln: ./.git: Permission denied" >&2
exit 1
EOF
check "$RC:$(cat "$SANDBOX/stderr"):$(ls -A "$SANDBOX/claim-fails-dir")" "1:ln: ./.git: Permission denied
cr: cannot create $SANDBOX/claim-fails-dir/.git:" "a .git that cannot be created: refused below ln's error"

# A signal that reaches cr and the tool creating cr's store or its .git once
# that is there, before cr has the tool's status, still removes both. The
# tool runs in a subshell of cr, so cr is its grandparent.
for c in HUP:129 INT:130 TERM:143; do
  sig=${c%%:*}
  for tool in mktemp ln; do
    reset
    run_tool_cr "claim-$tool-$sig" "$tool" <<EOF
#!/bin/sh
"$(command -v "$tool")" "\$@" || exit
for p in \$PPID \$(/bin/ps -o ppid= -p \$PPID); do
  case "\$(/bin/ps -o command= -p \$p)" in *"$CR"*) kill -$sig \$p ;; esac
done
kill -$sig \$\$
exit 0
EOF
    check "$RC:$(ls -A "$SANDBOX/claim-$tool-$sig-dir"):$(launched)" "${c#*:}::" \
      "$sig as cr runs $tool: cr stops and leaves nothing"
  done

  # A signal during the cleanup that runs once claude is gone, whether a
  # first signal ended claude or it returned on its own.
  for first in signal return; do
    reset
    if [ "$first" = signal ]; then echo "$sig" >"$SANDBOX/claude.signal"; fi
    run_tool_cr "cleanup-$sig-$first" rm <<EOF
#!/bin/sh
case "\$*" in
  *.cr-git.*) kill -$sig \$PPID; kill -$sig \$\$ ;;
esac
exec /bin/rm "\$@"
EOF
    check "$(grep -c git=yes "$SANDBOX/claude.env"):$(ls -A "$SANDBOX/cleanup-$sig-$first-dir")" "1:" \
      "$sig during the cleanup after claude's $first: the .git is removed"
  done
done

# The session can replace the .git, or move the directory and put another in
# its place; cr removes only the .git it made.
# run_session_cr <name> -- run_tool_cr with a claude that runs the stub claude
# and then, at launch, the commands on stdin.
run_session_cr() {
  local act
  act=$(cat)
  reset
  run_tool_cr "$1" claude <<EOF
#!/bin/sh
"$SANDBOX/bin/claude" "\$@"
rc=\$?
[ "\$1" != --name ] || { $act
}
exit "\$rc"
EOF
}
run_session_cr replaced <<'EOF'
/bin/rm -rf .git; git init -q; echo mine >.git/mine
EOF
check "$RC:$(cat "$SANDBOX/replaced-dir/.git/mine" 2>/dev/null):$(ls -A "$SANDBOX/replaced-dir")" "0:mine:.git" \
  "a .git that replaced cr's own: left alone"
check "$(cat "$SANDBOX/stderr")" "cr: leaving $SANDBOX/replaced-dir/.git in place: it is not the one cr created" \
  "a .git that replaced cr's own: cr says so"
# `rm -rf .git/` deletes the repo behind cr's symlink and leaves the symlink,
# so `git init` then builds the session's repo in cr's store.
run_session_cr rebuilt <<'EOF'
/bin/rm -rf .git/; git init -q; echo mine >.git/mine
EOF
check "$RC:$(cat "$SANDBOX/rebuilt-dir/.git/mine" 2>/dev/null)" "0:mine" "a repo rebuilt behind cr's symlink: left alone"
check "$(sed 's/cr-git\.[A-Za-z0-9]*/cr-git.X/' "$SANDBOX/stderr")" \
  "cr: leaving $SANDBOX/rebuilt-dir/.cr-git.X in place: its repo is not the one cr created" \
  "a repo rebuilt behind cr's symlink: cr says so"
# The same repo put there as cr renames its own.
reset
run_tool_cr rebuilt-late mv <<EOF
#!/bin/sh
case "\$*" in *old/) /bin/rm -rf .git/; "$REAL_GIT" init -q; echo mine >.git/mine ;; esac
exec /bin/mv "\$@"
EOF
check "$RC:$(cat "$SANDBOX/rebuilt-late-dir/.git/mine" 2>/dev/null)" "0:mine" \
  "a repo rebuilt behind cr's symlink as cr removes its own: left alone"
run_session_cr used <<'EOF'
echo a >a; git add -A; git commit -qm a; { git ls-files; git status --porcelain; } >../used.out
EOF
check "$RC:$(cat "$SANDBOX/used.out"):$(ls -A "$SANDBOX/used-dir")" "0:a:a" \
  "the session commits to cr's repo: cr's store is neither tracked nor reported"
run_session_cr moved <<'EOF'
/bin/mv ../moved-dir ../moved-away; /bin/mkdir ../moved-dir; git init -q ../moved-dir
EOF
check "$RC:$([ -f "$SANDBOX/moved-dir/.git/HEAD" ] && echo kept):$(ls -A "$SANDBOX/moved-away")" "0:kept:" \
  "the directory renamed: cr's own .git is removed, and the one at the old path is left alone"

local_layers "$PLAIN"
run_cr "$PLAIN" x
check "$RC:$(merged .order)" '0:["host","committed"]' "git init directory: only the host and committed layers apply"
check "$GH" "" "git init directory: no gh call"
check "$(dirname "$(settings_arg)")" "$XDG_STATE_HOME/cc-tools/local" "git init directory: the merged file is under local/"

for sig in HUP INT TERM; do
  reset
  echo "$sig" >"$SANDBOX/claude.signal"
  (cd "$PLAIN" && PATH="$SANDBOX/bin:$PATH" /bin/bash "$CR" x) >/dev/null 2>&1
  RC=$?
  check "$(grep -c git=yes "$SANDBOX/claude.env"):$([ -e "$PLAIN/.git" ] && echo left)" "1:" \
    "outside a repo, $sig: the .git is removed"
  SIG_MERGED=$(settings_arg)
  check "$(dirname "$SIG_MERGED"):$([ -e "$SIG_MERGED" ] && echo left)" "$XDG_STATE_HOME/cc-tools/local:" \
    "outside a repo, $sig: the merged file claude received is removed"
  check "$([ "$RC" -ne 0 ] && echo nonzero)" "nonzero" "outside a repo, $sig: cr exits non-zero"
done

# A signal claude survives: cr leaves the files in place until claude
# returns, then removes them and exits with claude's status.
for sig in HUP INT TERM; do
  reset
  echo "$sig" >"$SANDBOX/claude.signal"
  : >"$SANDBOX/claude.survive"
  echo 7 >"$SANDBOX/claude.rc"
  (cd "$PLAIN" && PATH="$SANDBOX/bin:$PATH" /bin/bash "$CR" x) >/dev/null 2>&1
  RC=$?
  check "$RC" "7" "$sig that claude survives: cr exits with claude's status"
  check_contains "$(cat "$SANDBOX/claude.env")" "after-git=yes
after-settings=yes" "$sig that claude survives: the .git and the merged file stay while claude runs"
  SIG_MERGED=$(settings_arg)
  check "$([ -e "$PLAIN/.git" ] && echo git):$([ -e "$SIG_MERGED" ] && echo settings)" ":" \
    "$sig that claude survives: the .git and the merged file are removed once claude returns"
done
rm -r "$CFG" "$PLAIN/.cc-tools"

# --- hooks/cr-resolver ------------------------------------------------------
# Two fake installs: the enabled one and a disabled one listed first. Each
# fake bin/cr records its arguments in a file of its own, and
# CLAUDE_CONFIG_DIR, `unset` when it is, in another.
for v in enabled disabled; do
  mkdir -p "$SANDBOX/install/$v/bin"
  cat >"$SANDBOX/install/$v/bin/cr" <<EOF
#!/bin/sh
: >"$SANDBOX/$v.args"
echo "\${CLAUDE_CONFIG_DIR-unset}" >"$SANDBOX/$v.ccd"
for a in "\$@"; do printf '%s\n' "\$a" >>"$SANDBOX/$v.args"; done
exit 5
EOF
  chmod +x "$SANDBOX/install/$v/bin/cr"
done

# PATHs for the resolver: withjq holds the stub claude, gh, security and
# ssh, git, jq and yq, every tool the resolver checks for; no<tool> lacks
# the one it names.
RESOLVER_TOOLS=(claude git gh jq security ssh yq)
# tool_source <tool> -- the file the resolver PATHs link <tool> to.
tool_source() {
  case "$1" in
    claude | gh | security | ssh) echo "$SANDBOX/bin/$1" ;;
    *) command -v "$1" ;;
  esac
}
for d in withjq "${RESOLVER_TOOLS[@]/#/no}"; do
  mkdir -p "$SANDBOX/$d"
  for t in "${RESOLVER_TOOLS[@]}"; do
    [ "$d" = "no$t" ] || ln -s "$(tool_source "$t")" "$SANDBOX/$d/$t"
  done
done

# run_resolver <path> [<arg>…] -- run the resolver with PATH=<path>;
# leaves ERR and RC.
run_resolver() {
  local path=$1
  shift
  reset
  rm -f "$SANDBOX/enabled.args" "$SANDBOX/enabled.ccd" "$SANDBOX/disabled.args" "$SANDBOX/list.ccd" \
    "$SANDBOX/override.args" "$SANDBOX/override.which"
  PATH="$path" /bin/bash "$RESOLVER" "$@" >/dev/null 2>"$SANDBOX/stderr"
  RC=$?
  ERR=$(cat "$SANDBOX/stderr")
}

echo "[$(entry other@thevoskamps true /nowhere), \
$(entry cc-tools@thevoskamps false "$SANDBOX/install/disabled"), \
$(entry cc-tools@thevoskamps true "$SANDBOX/install/enabled")]" >"$SANDBOX/plugins.json"

run_resolver "$SANDBOX/withjq" a "b c" --model opus
check "$RC" "5" "resolver: execs the enabled install's bin/cr, whose status is its own"
check "$(cat "$SANDBOX/enabled.args" 2>/dev/null)" "$(lines a "b c" --model opus)" \
  "resolver: the arguments reach bin/cr unchanged"
check "$([ -f "$SANDBOX/disabled.args" ] && echo ran)" "" "resolver: a disabled install's bin/cr does not run"
check "$ERR" "" "resolver: nothing on stderr"
check "$(cat "$SANDBOX/list.ccd"):$(cat "$SANDBOX/enabled.ccd")" "unset:unset" "resolver, no --as: CLAUDE_CONFIG_DIR stays unset"

run_resolver "$SANDBOX/withjq" --cr-strict --as work_1-a "b c" --model opus
check "$(cat "$SANDBOX/list.ccd"):$(cat "$SANDBOX/enabled.ccd")" "$ACCOUNT:unset" \
  "resolver --as: the plugin list runs with CLAUDE_CONFIG_DIR set to the account's directory, bin/cr with it unset"
check "$(cat "$SANDBOX/enabled.args")" "$(lines --cr-strict --as work_1-a "b c" --model opus)" \
  "resolver --as: the arguments reach bin/cr unchanged, --as included"

run_resolver "$SANDBOX/withjq" --as linked --cr-strict x
check "$(cat "$SANDBOX/list.ccd"):$(lines "$(cat "$SANDBOX/enabled.args")")" \
  "$HOME/.claude.linked:$(lines --as linked --cr-strict x)" "resolver --as, a symlink to a directory: accepted"

run_resolver "$SANDBOX/withjq" foo --as x
check "$(cat "$SANDBOX/list.ccd"):$(cat "$SANDBOX/enabled.args")" "unset:$(lines foo --as x)" \
  "resolver, --as after a name word: passed on, CLAUDE_CONFIG_DIR stays unset"

# --as behind --design and --name-prefix <text>, in any order.
for flags in "--design --as work_1-a" "--name-prefix x --as work_1-a" \
  "--cr-strict --name-prefix --design --design --as work_1-a"; do
  read -ra words <<<"$flags"
  run_resolver "$SANDBOX/withjq" "${words[@]}" --orchestrate 7 --model opus
  check "$RC:$(cat "$SANDBOX/list.ccd"):$(cat "$SANDBOX/enabled.ccd")" "5:$ACCOUNT:unset" \
    "resolver $flags: the plugin list runs as the account, bin/cr with CLAUDE_CONFIG_DIR unset"
  check "$(cat "$SANDBOX/enabled.args")" "$(lines "${words[@]}" --orchestrate 7 --model opus)" \
    "resolver $flags: the arguments reach bin/cr unchanged"
done
run_resolver "$SANDBOX/withjq" --issues 7 --as work_1-a
check "$(cat "$SANDBOX/list.ccd"):$(cat "$SANDBOX/enabled.args")" "unset:$(lines --issues 7 --as work_1-a)" \
  "resolver, --as after an issue flag: passed on, CLAUDE_CONFIG_DIR stays unset"
run_resolver "$SANDBOX/withjq" --design --name-prefix
check "$RC:$(cat "$SANDBOX/enabled.args")" "5:$(lines --design --name-prefix)" \
  "resolver, --name-prefix with no text: passed on for bin/cr to refuse"

for ccd in "$HOME/inherited" ""; do
  for flags in "" "--as work_1-a"; do
    read -ra words <<<"$flags"
    CLAUDE_CONFIG_DIR="$ccd" run_resolver "$SANDBOX/withjq" ${words[@]+"${words[@]}"} x
    check "$RC:$ERR:$([ -e "$SANDBOX/list.ccd" ] && echo asked)$([ -e "$SANDBOX/enabled.args" ] && echo ran)" \
      "1:$(ccd_refusal "$ccd"):" "resolver, inherited CLAUDE_CONFIG_DIR '$ccd', ${flags:-no --as}: exit 1 naming it, nothing runs"
  done
done

# The override flags: stepped over to find --as, passed on, both refused.
for flags in "--plugin-overrides --as work_1-a" "--as work_1-a --no-plugin-overrides" \
  "--design --no-plugin-overrides --name-prefix x --as work_1-a"; do
  read -ra words <<<"$flags"
  run_resolver "$SANDBOX/withjq" "${words[@]}" x
  check "$RC:$(cat "$SANDBOX/list.ccd"):$(cat "$SANDBOX/enabled.args")" "5:$ACCOUNT:$(lines "${words[@]}" x)" \
    "resolver $flags: --as found, the arguments reach bin/cr unchanged"
done
for flags in "--plugin-overrides --no-plugin-overrides" "--no-plugin-overrides --as work_1-a --plugin-overrides"; do
  read -ra words <<<"$flags"
  bad_as "resolver $flags" "give at most one of --plugin-overrides and --no-plugin-overrides" run_resolver \
    "$SANDBOX/withjq" "${words[@]}" x
done
bad_as "resolver, --plugin-overrides twice" "--plugin-overrides is given twice" run_resolver "$SANDBOX/withjq" \
  --plugin-overrides --plugin-overrides x

# A cc-tools override in the default set and in the account's: its bin/cr
# records its arguments and which set it is in, and exits 6.
OVR_DEFAULT="$XDG_STATE_HOME/cc-tools/plugin-overrides/default/cc-tools"
OVR_ACCOUNT="$XDG_STATE_HOME/cc-tools/plugin-overrides/work_1-a/cc-tools"
for d in "$OVR_DEFAULT" "$OVR_ACCOUNT"; do
  mkdir -p "$d/bin"
  cat >"$d/bin/cr" <<EOF
#!/bin/sh
: >"$SANDBOX/override.args"
for a in "\$@"; do printf '%s\n' "\$a" >>"$SANDBOX/override.args"; done
echo "$d \${CLAUDE_CONFIG_DIR-unset}" >"$SANDBOX/override.which"
exit 6
EOF
  chmod +x "$d/bin/cr"
done
mkdir -p "$SANDBOX/withyq"
for t in "${RESOLVER_TOOLS[@]}"; do ln -s "$(tool_source "$t")" "$SANDBOX/withyq/$t"; done

# ran_what -- which bin/cr the last resolver run reached, and whether it
# asked for the plugin list.
ran_what() {
  printf '%s|%s|%s' "$(cat "$SANDBOX/override.which" 2>/dev/null)" \
    "$([ -e "$SANDBOX/list.ccd" ] && echo asked)" "$([ -e "$SANDBOX/enabled.args" ] && echo installed)"
}

run_resolver "$SANDBOX/withjq" a --model opus
check "$RC:$(ran_what):$(cat "$SANDBOX/override.args")" "6:$OVR_DEFAULT unset||:$(lines a --model opus)" \
  "resolver, cc-tools in the default set: its bin/cr runs with the arguments, and nothing else"
run_resolver "$SANDBOX/withjq" --as work_1-a a
check "$RC:$(ran_what):$(cat "$SANDBOX/override.args")" "6:$OVR_ACCOUNT unset||:$(lines --as work_1-a a)" \
  "resolver --as, cc-tools in the account's set: that set's bin/cr runs, with CLAUDE_CONFIG_DIR unset"
run_resolver "$SANDBOX/withjq" --cr-strict --no-plugin-overrides a
check "$RC:$(ran_what)" "5:|asked|installed" "resolver --no-plugin-overrides, cc-tools in the set: the installed bin/cr runs"
design_config "cr-plugin-overrides: false"
run_resolver "$SANDBOX/withyq" a
check "$RC:$(ran_what)" "5:|asked|installed" "resolver, cr-plugin-overrides false: the installed bin/cr runs"
run_resolver "$SANDBOX/withyq" --plugin-overrides a
check "$RC:$(ran_what)" "6:$OVR_DEFAULT unset||" "resolver, cr-plugin-overrides false, --plugin-overrides: the override runs"
run_resolver "$SANDBOX/noyq" a
check "$RC:$ERR:$(ran_what)" "1:cr: yq is not on PATH; it needs mikefarah yq v4 or higher:||" \
  "resolver, a config and no yq: exit 1 naming yq, nothing runs"
design_config "cr-plugin-overrides: 'no'"
run_resolver "$SANDBOX/withyq" a
check "$RC:$ERR:$(ran_what)" "1:cr: cr-plugin-overrides in $CC_CONFIG is not a boolean:||" \
  "resolver, a non-boolean cr-plugin-overrides: exit 1 naming it, nothing runs"
printf 'topics: []\n' >"$CC_CONFIG"
run_resolver "$SANDBOX/withyq" a
check "$RC:$ERR:$(ran_what)" "1:cr: $CC_CONFIG has no integer schema-version:||" \
  "resolver, a config with no schema-version: exit 1, nothing runs"
design_config "cr-plugin-overrides: true"
run_resolver "$SANDBOX/jq-broken:$SANDBOX/withyq" a
check "$RC:$ERR:$(ran_what)" "1:jq: error: the config check broke
cr: jq failed checking $CC_CONFIG:||" "resolver, jq failing on the config check: jq's error, then the refusal, nothing runs"
rm -r "$CC_CONFIG" "$XDG_STATE_HOME/cc-tools/plugin-overrides"
cp "$SANDBOX/plugins.json" "$SANDBOX/plugins.kept"
echo "not json" >"$SANDBOX/plugins.json"
run_resolver "$SANDBOX/withjq" a
check "$RC:$(ran_what)" "1:|asked|" "resolver, an unreadable plugin list: exit 1, no bin/cr runs"
check_contains "$ERR" "jq: " "resolver, an unreadable plugin list: jq's error shown"
check_contains "$ERR" "cr: cannot read the output of \`claude plugin list --json\`" \
  "resolver, an unreadable plugin list: stderr says so, not that cc-tools is missing"
mv "$SANDBOX/plugins.kept" "$SANDBOX/plugins.json"
run_resolver "$SANDBOX/withjq" a
check "$RC:$(ran_what)" "5:|asked|installed" "resolver, no set: the installed bin/cr runs"

bad_as_cases "resolver --as" run_resolver "$SANDBOX/withjq"
# The resolver refuses an account with no gh keychain, and an inherited
# GH_TOKEN without --as, before it reads the plugin list.
mkdir "$HOME/.claude.nokey"
for flags in "--as nokey x" "--as nokey --no-plugin-overrides x" "--cr-strict --design --as nokey x"; do
  read -ra words <<<"$flags"
  GH_TOKEN=inherited bad_as "resolver $flags, no gh keychain" \
    "--as: no gh keychain for nokey at $HOME/.claude.nokey/gh/nokey.keychain-db; log in with: cr-account-links gh-login nokey" \
    run_resolver "$SANDBOX/withjq" "${words[@]}"
done
rmdir "$HOME/.claude.nokey"
for flags in "x" "--no-plugin-overrides x" "--cr-strict --design x" "--issues 5 --as work_1-a"; do
  read -ra words <<<"$flags"
  for ght in inherited ""; do
    GH_TOKEN="$ght" bad_as "resolver $flags, inherited GH_TOKEN '$ght'" "${GH_TOKEN_REFUSAL#cr: }" \
      run_resolver "$SANDBOX/withjq" "${words[@]}"
  done
done
GH_TOKEN=inherited run_resolver "$SANDBOX/withjq" --as work_1-a x
check "$RC:$(cat "$SANDBOX/enabled.args")" "5:$(lines --as work_1-a x)" \
  "resolver --as, inherited GH_TOKEN: accepted, bin/cr runs"

# Every prerequisite is checked before the arguments, whatever they are,
# with no config, and with cc-tools in the set, so that a launch that
# would exec the set's bin/cr without using any of them is refused too.
OVR_KEPT="$XDG_STATE_HOME/cc-tools/plugin-overrides/default/cc-tools"
mkdir -p "$OVR_KEPT/bin"
cp "$SANDBOX/install/enabled/bin/cr" "$OVR_KEPT/bin/cr"
for flags in "--as work_1-a x" "x" "--no-plugin-overrides x" "--as bad.name x"; do
  read -ra words <<<"$flags"
  reset
  rm -f "$SANDBOX/enabled.args" "$SANDBOX/override.which"
  ERR=$(env -u HOME PATH="$SANDBOX/withjq" /bin/bash "$RESOLVER" "${words[@]}" 2>&1)
  check "$?:$ERR:$(ran_what)" "1:cr: HOME is not set:||" "resolver $flags, HOME unset: exit 1 naming HOME, nothing runs"
  for case in "nojq|cr: jq is not on PATH" "noyq|cr: yq is not on PATH; it needs mikefarah yq v4 or higher" \
    "noclaude|cr: claude is not on PATH" "nogit|cr: git is not on PATH" "nogh|cr: gh is not on PATH" \
    "nosecurity|cr: security is not on PATH" "nossh|cr: ssh is not on PATH"; do
    run_resolver "$SANDBOX/${case%%|*}" "${words[@]}"
    check "$RC:$ERR:$(ran_what)" "1:${case#*|}:||" "resolver $flags, ${case%%|*}: exit 1 naming it, nothing runs"
  done
done
run_resolver "$SANDBOX/yq-v3:$SANDBOX/withjq" x
check "$RC:$ERR:$(ran_what)" "1:cr: yq is not mikefarah yq v4 or higher: yq (https://github.com/mikefarah/yq/) version 3.4.1:||" \
  "resolver, mikefarah yq v3, no config: exit 1 naming it, nothing runs"
ERR=$(env -u HOME PATH="$SANDBOX/nojq" /bin/bash "$RESOLVER" x 2>&1)
check "$?:$ERR" "1:$(lines "cr: HOME is not set" "cr: jq is not on PATH")" "resolver, HOME unset and no jq: both named"
rm -r "$XDG_STATE_HOME/cc-tools/plugin-overrides"

echo "[$(entry cc-tools@thevoskamps false "$SANDBOX/install/disabled")]" >"$SANDBOX/plugins.json"
run_resolver "$SANDBOX/withjq" a
check "$RC" "1" "resolver, cc-tools disabled: exit 1"
check_contains "$ERR" "cr: no enabled cc-tools@thevoskamps is installed" "resolver, cc-tools disabled: stderr says so"
check "$([ -f "$SANDBOX/disabled.args" ] && echo ran)$([ -f "$SANDBOX/claude.args" ] && echo claude)" "" \
  "resolver, cc-tools disabled: neither bin/cr nor claude runs"

echo "[]" >"$SANDBOX/plugins.json"
run_resolver "$SANDBOX/withjq" a
check "$RC:$([ -f "$SANDBOX/claude.args" ] && echo claude)" "1:" "resolver, cc-tools not installed: exit 1, claude does not run"
check_contains "$ERR" "cr: no enabled cc-tools@thevoskamps is installed" "resolver, cc-tools not installed: stderr says so"

echo 1 >"$SANDBOX/list.rc"
run_resolver "$SANDBOX/withjq" a
check "$RC" "1" "resolver, plugin list fails: exit 1"
check_contains "$ERR" "cr: \`claude plugin list --json\` failed" "resolver, plugin list fails: stderr says so"
rm "$SANDBOX/list.rc"

# The exec fails three ways, each 126 under bash 3.2: the install has no
# bin/cr, the install directory is gone, and bin/cr is not executable.
mkdir -p "$SANDBOX/install/nocr/bin" "$SANDBOX/install/noexec/bin"
cp "$SANDBOX/install/enabled/bin/cr" "$SANDBOX/install/noexec/bin/cr"
chmod -x "$SANDBOX/install/noexec/bin/cr"
for v in nocr gone noexec; do
  echo "[$(entry cc-tools@thevoskamps true "$SANDBOX/install/$v")]" >"$SANDBOX/plugins.json"
  run_resolver "$SANDBOX/withjq" a
  check "$RC:$([ -f "$SANDBOX/enabled.args" ] && echo ran)" "126:" "resolver, exec fails ($v): exit 126, nothing runs"
done

# --- hooks/cr-deploy.sh -----------------------------------------------------
TARGET_DIR="$HOME/.local/bin"
TARGET="$TARGET_DIR/cr"

# run_deploy <path> -- run the hook with PATH=<path>:/usr/bin:/bin;
# leaves OUT, ERR and RC.
run_deploy() {
  OUT=$(PATH="$1:/usr/bin:/bin" /bin/bash "$DEPLOY" </dev/null 2>"$SANDBOX/stderr")
  RC=$?
  ERR=$(cat "$SANDBOX/stderr")
}

# same_file -- whether $TARGET is still the file hard-linked as
# $SANDBOX/before, which a replacement breaks.
same_file() {
  [ "$TARGET" -ef "$SANDBOX/before" ] && echo same
}

check "$([ -e "$TARGET_DIR" ] && echo there)" "" "deploy: ~/.local/bin starts absent"
run_deploy "$SANDBOX/elsewhere"
check "$RC:$ERR" "0:" "deploy, missing target: exit 0, nothing on stderr"
check "$(cmp -s "$RESOLVER" "$TARGET" && echo same)" "same" "deploy, missing target: the resolver is written"
check "$([ -x "$TARGET" ] && echo yes)" "yes" "deploy, missing target: the written file is executable"
check "$(printf '%s' "$OUT" | "$JQ" -r '.systemMessage')" \
  "cc-tools updated the cr launcher at $TARGET; restart your shell and run cr to use it. $TARGET_DIR is not on PATH, so add it before cr can be found." \
  "deploy, missing target, not on PATH: the systemMessage says both"
check "$(find "$TARGET_DIR" -name '.cr.*')" "" "deploy: no temporary file is left behind"

ln "$TARGET" "$SANDBOX/before"
run_deploy "$TARGET_DIR"
check "$RC:$OUT" "0:" "deploy, current target: exit 0, nothing on stdout"
check "$(same_file)" "same" "deploy, current target: the file is not replaced"
rm "$SANDBOX/before"

echo "old" >"$TARGET"
ln "$TARGET" "$SANDBOX/before"
run_deploy "$TARGET_DIR"
check "$RC" "0" "deploy, differing target: exit 0"
check "$(cmp -s "$RESOLVER" "$TARGET" && echo same)" "same" "deploy, differing target: the resolver replaces it"
check "$(same_file)" "" "deploy, differing target: the file is replaced, not edited in place"
check "$(printf '%s' "$OUT" | "$JQ" -r '.systemMessage')" \
  "cc-tools updated the cr launcher at $TARGET; restart your shell and run cr to use it." \
  "deploy, differing target, on PATH: the systemMessage has no PATH note"

rm -r "$HOME/.local"
mkdir -p "$HOME/.local"
echo "a file" >"$TARGET_DIR"
run_deploy "$TARGET_DIR"
check "$RC" "0" "deploy, unwritable target: exit 0"
check "$(printf '%s' "$OUT" | "$JQ" -r '.systemMessage')" \
  "cc-tools could not update the cr launcher at $TARGET." "deploy, unwritable target: the systemMessage says so"

OUT=$(env -u HOME PATH=/usr/bin:/bin /bin/bash "$DEPLOY" </dev/null 2>"$SANDBOX/stderr")
RC=$?
check "$RC:$(cat "$SANDBOX/stderr")" "0:" "deploy, HOME unset: exit 0, nothing on stderr"
check "$(printf '%s' "$OUT" | "$JQ" -r '.systemMessage')" \
  "cc-tools could not update the cr launcher at ~/.local/bin/cr: HOME is not set." \
  "deploy, HOME unset: the systemMessage says so"

OUT=$(HOME='' PATH=/usr/bin:/bin /bin/bash "$DEPLOY" </dev/null 2>"$SANDBOX/stderr")
RC=$?
check "$RC:$(cat "$SANDBOX/stderr")" "0:" "deploy, HOME empty: exit 0, nothing on stderr"
check "$(printf '%s' "$OUT" | "$JQ" -r '.systemMessage')" \
  "cc-tools could not update the cr launcher at ~/.local/bin/cr: HOME is not set." \
  "deploy, HOME empty: the systemMessage says so"

echo
if [ "$FAILURES" -eq 0 ]; then
  echo "all passed"
else
  echo "$FAILURES failed"
  exit 1
fi
