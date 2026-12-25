#!/usr/bin/env bash
#
# cr-test.sh -- drive plugins/cc-tools/bin/cr, hooks/cr-resolver and
# hooks/cr-deploy.sh under the bash 3.2 macOS ships, with HOME,
# XDG_CONFIG_HOME and XDG_STATE_HOME pointed at scratch directories and a
# stub claude, a stub gh, a stub ssh, a stub security and a stub sleep first
# on PATH -- and, for the yq cases, one of two fake yqs that are not
# mikefarah v4+ ahead of them -- and the stub claude's plugin list naming
# this checkout's github-tools: cr's prerequisites, the environment it
# refuses, argument handling, repo detection, repository identity, ssh host
# aliases included, settings layers and their merge, its refusals, a
# missing or disabled github-tools among them, GIT_CONFIG_GLOBAL, --as and
# the config directory, --as and the account's gh token, the config file,
# --design, the plugin overrides, the issue flags, their naming run and
# their prompts, the modality prefix, --remote-work, and exit status; the resolver's exec of the
# enabled cc-tools or the override, its --as, behind --design, --name-prefix
# and --remote-work too, its config file, its refusals and its failed execs;
# and the deploy hook's missing, differing, current and unwritable targets
# and its unset or empty HOME.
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
unset CLAUDE_CONFIG_DIR CLAUDE_CODE_PLUGIN_DIRS GH_TOKEN GITHUB_TOKEN SLACK_REMOTE_CONTROL
# No git here reads an inherited GIT_ variable.
unset "${!GIT_@}"
# Keeps git from finding a repo above the sandbox, which would turn the
# outside-a-repo cases into inside-a-repo ones.
export GIT_CEILING_DIRECTORIES="$SANDBOX"
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
# With no init.defaultBranch set, git init prints a hint about it on stderr.
git config --global init.defaultBranch main
JQ="$(command -v jq)"

# The stub claude answers `plugin list --json` with $SANDBOX/plugins.json
# and the status in $SANDBOX/list.rc, 0 when absent, writing
# CLAUDE_CONFIG_DIR to $SANDBOX/list.ccd, and `--version` with
# $SANDBOX/claude.version, or 2.1.280 when absent. A call whose first
# argument is -p is the naming run: it writes its arguments one per line to
# $SANDBOX/naming.args, its directory, CLAUDE_CONFIG_DIR, GH_TOKEN and
# CLAUDE_CODE_PLUGIN_DIRS to $SANDBOX/naming.env, its whole environment to
# $SANDBOX/naming.allenv, prints
# $SANDBOX/naming.out, or when absent a result of `Fix the thing` and each
# issue its prompt names as #N, followed by whitespace, as
# /sdlc:orchestrate-slug ends its line, prints $SANDBOX/naming.err on
# stderr, and exits with the status in $SANDBOX/naming.rc, 0 when absent.
# Any other call is a launch: it writes its arguments one per line to
# $SANDBOX/claude.args, the file each --settings names to
# $SANDBOX/claude.settings, its directory,
# GIT_CONFIG_GLOBAL, CLAUDE_CONFIG_DIR, `unset` when it is, whether
# ./.git exists, and GH_TOKEN, GITHUB_TOKEN and CLAUDE_CODE_PLUGIN_DIRS,
# `unset` when they are, to $SANDBOX/claude.env, and its whole environment
# to $SANDBOX/claude.allenv, sends the signal named in
# $SANDBOX/claude.signal to its parent when that file exists, and then to
# itself -- or, when $SANDBOX/claude.survive exists, instead survives it,
# waits a second and appends to claude.env whether ./.git and the --settings
# file are still there -- and exits with the status in $SANDBOX/claude.rc, 0
# when absent.
# It names every command by absolute path so it runs on the restricted
# PATHs below.
mkdir -p "$SANDBOX/bin"
cat >"$SANDBOX/bin/claude" <<EOF
#!/bin/sh
if [ "\$*" = "plugin list --json" ]; then
  echo "\${CLAUDE_CONFIG_DIR-unset}" >"$SANDBOX/list.ccd"
  [ ! -f "$SANDBOX/plugins.json" ] || /bin/cat "$SANDBOX/plugins.json"
  exit "\$(/bin/cat "$SANDBOX/list.rc" 2>/dev/null || echo 0)"
fi
if [ "\$*" = --version ]; then
  /bin/cat "$SANDBOX/claude.version" 2>/dev/null || echo "2.1.280 (Claude Code)"
  exit 0
fi
if [ "\$1" = -p ]; then
  : >"$SANDBOX/naming.args"
  for a in "\$@"; do printf '%s\n' "\$a" >>"$SANDBOX/naming.args"; done
  {
    echo "pwd=\$(/bin/pwd -P)"
    echo "ccd=\${CLAUDE_CONFIG_DIR-unset}"
    echo "ght=\${GH_TOKEN-unset}"
    echo "cpd=\${CLAUDE_CODE_PLUGIN_DIRS-unset}"
  } >"$SANDBOX/naming.env"
  /usr/bin/env >"$SANDBOX/naming.allenv"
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
  echo "gbt=\${GITHUB_TOKEN-unset}"
  echo "cpd=\${CLAUDE_CODE_PLUGIN_DIRS-unset}"
} >"$SANDBOX/claude.env"
/usr/bin/env >"$SANDBOX/claude.allenv"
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
# a real gh can pick a fork's `upstream`; it exits with the status in
# $SANDBOX/gh.rc, 0 when absent, saying so on stderr when non-zero. An `api`
# call, which the prune makes, instead prints $SANDBOX/gh.pr.
cat >"$SANDBOX/bin/gh" <<EOF
#!/bin/sh
printf '%s\n' "\$*" >>"$SANDBOX/gh.calls"
echo "\${GH_TOKEN-unset}" >>"$SANDBOX/gh.token"
rc="\$(/bin/cat "$SANDBOX/gh.rc" 2>/dev/null || echo 0)"
if [ "\$rc" -ne 0 ]; then echo "stub gh: refused" >&2; fi
if [ "\$1" = api ]; then
  /bin/cat "$SANDBOX/gh.pr"
  exit "\$rc"
fi
case "\$3" in
  https://*) u=\${3%.git} ;;
  *) u=https://github.com/upstream/upstream-repo ;;
esac
if [ -f "$SANDBOX/gh.url" ]; then /bin/cat "$SANDBOX/gh.url"; else echo "\$u"; fi
exit "\$rc"
EOF
chmod +x "$SANDBOX/bin/gh"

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
# $SANDBOX/security.token, and exits with the status in
# $SANDBOX/security.rc, 0 when absent.
cat >"$SANDBOX/bin/security" <<EOF
#!/bin/sh
printf '%s\n' "\$*" >>"$SANDBOX/security.calls"
/bin/cat "$SANDBOX/security.token" 2>/dev/null
exit "\$(/bin/cat "$SANDBOX/security.rc" 2>/dev/null || echo 0)"
EOF
chmod +x "$SANDBOX/bin/security"

# The stub sleep returns at once, so a retried lookup costs nothing.
printf '#!/bin/sh\n' >"$SANDBOX/bin/sleep"
chmod +x "$SANDBOX/bin/sleep"

# What cr reads on stdin: nothing, unless a case writes it.
: >"$SANDBOX/stdin"

# reset -- forget the previous launch.
reset() {
  rm -f "$SANDBOX/claude.args" "$SANDBOX/claude.env" "$SANDBOX/claude.rc" "$SANDBOX/claude.signal" \
    "$SANDBOX/claude.survive" "$SANDBOX/claude.settings" "$SANDBOX/gh.calls" "$SANDBOX/gh.token" \
    "$SANDBOX/ssh.calls" "$SANDBOX/security.calls" "$SANDBOX/list.ccd" "$SANDBOX/naming.args" \
    "$SANDBOX/naming.env" "$SANDBOX/naming.allenv" "$SANDBOX/claude.allenv"
}

# entry <id> <enabled> <path> -- one `claude plugin list --json` element.
entry() {
  printf '{"id": "%s", "enabled": %s, "installPath": "%s"}' "$1" "$2" "$3"
}

# The plugin list bin/cr reads: this checkout's github-tools, enabled,
# after a disabled install of it.
GITHUB_TOOLS="$(cd "$TEST_DIR/../../github-tools" && pwd)"
PLUGINS_WITH_GITHUB_TOOLS="[$(entry github-tools@thevoskamps false /nowhere), \
$(entry github-tools@thevoskamps true "$GITHUB_TOOLS")]"
echo "$PLUGINS_WITH_GITHUB_TOOLS" >"$SANDBOX/plugins.json"

# run_cr <dir> [<arg>…] -- run bin/cr from <dir> with the stub claude,
# gh, ssh, security and sleep first on PATH and $SANDBOX/stdin on stdin;
# leaves ARGS (claude's arguments, one per line), SETTINGS (the content of
# each --settings file at launch), ENV, GH (gh's calls), GHT (GH_TOKEN at
# each gh call), SSH (ssh's calls), SEC (security's calls), ERR and RC.
run_cr() {
  local dir=$1
  shift
  reset
  (cd "$dir" && PATH="$SANDBOX/bin:$PATH" /bin/bash "$CR" "$@") >/dev/null 2>"$SANDBOX/stderr" <"$SANDBOX/stdin"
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
check "$GH" "repo view https://github-work/owner/my-repo.git --json url --jq .url" \
  "ssh -G fails: the origin's host is left as it is"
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

# gh repo view fails for an origin on GitHub: cr refuses, showing gh's error.
echo 1 >"$SANDBOX/gh.rc"
for form in git@github.com:owner/my-repo.git https://Acme.GHE.com/owner/my-repo git@github-work:owner/my-repo.git; do
  git -C "$REPO" remote set-url origin "$form"
  run_cr "$REPO" x
  check "$RC:$ARGS:$(state_files)" "1::" "gh cannot resolve $form: exit 1, claude does not run, no merged file"
  check_contains "$ERR" "stub gh: refused
cr: gh repo view could not resolve 'origin', $form, which is on GitHub; launching nothing" \
    "gh cannot resolve $form: stderr holds gh's error"
done
# For one on any other host: the local identity, host and committed layers
# only.
for form in git@git.example.com:owner/my-repo.git "$SANDBOX/somewhere.git"; do
  git -C "$REPO" remote set-url origin "$form"
  run_cr "$REPO" x
  check "$RC:$(merged .order)" '0:["host","committed"]' "gh cannot resolve $form: only the host and committed layers apply"
  check "$(dirname "$(settings_arg)")" "$XDG_STATE_HOME/cc-tools/local" "gh cannot resolve $form: the merged file is under local/"
done
git -C "$REPO" remote set-url origin git@github.com:owner/my-repo.git
rm "$SANDBOX/gh.rc"

# --- bin/cr: refusals -------------------------------------------------------
# no_claude -- empty when claude did not run.
no_claude() {
  [ ! -f "$SANDBOX/claude.args" ] || echo ran
}

echo '{"order": [' >"$OWNER_L"
run_cr "$REPO" x
check "$RC:$(no_claude)" "1:" "a layer that is not valid JSON: exit 1, claude does not run"
check_contains "$ERR" "cr: $OWNER_L is not valid JSON" "a layer that is not valid JSON: stderr names the file"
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

# Prerequisites: a PATH holding every tool cr and the cr-plugin-override and
# github-ref it runs need, the stubs standing in for some, and one lacking
# each tool cr checks.
TOOLS="$SANDBOX/tools"
mkdir -p "$TOOLS" "$SANDBOX/aside"
for t in claude gh security sleep; do ln -s "$SANDBOX/bin/$t" "$TOOLS/$t"; done
for t in git jq yq date mkdir mktemp cat rm mv tr; do ln -s "$(command -v "$t")" "$TOOLS/$t"; done

# on_tools <arg>… -- run cr from $REPO with PATH=$TOOLS; leaves ERR and RC.
on_tools() {
  reset
  (cd "$REPO" && PATH="$TOOLS" /bin/bash "$CR" "$@") >/dev/null 2>"$SANDBOX/stderr" <"$SANDBOX/stdin"
  RC=$?
  ERR=$(cat "$SANDBOX/stderr")
}
for tool in claude git gh jq yq security date mkdir mktemp cat rm; do
  mv "$TOOLS/$tool" "$SANDBOX/aside/$tool"
  on_tools x
  check "$RC:$ERR:$(no_claude)" "1:cr: cannot start: $tool is not on PATH:" "$tool not on PATH: exit 1 naming it, claude does not run"
  mv "$SANDBOX/aside/$tool" "$TOOLS/$tool"
done
# The same PATH with the tools back launches claude, so the refusals above
# are the missing tool's and not the restricted PATH's.
on_tools x
check "$RC:$(no_claude)" "0:ran" "every tool on a restricted PATH: claude runs"
mkdir "$SANDBOX/nothing"
for flags in x "--as nobody --design" "--no-plugin-overrides --plugin-overrides" "--issues"; do
  read -ra words <<<"$flags"
  ERR=$(cd "$REPO" && env -u HOME CLAUDE_CODE_PLUGIN_DIRS=/x PATH="$SANDBOX/nothing" /bin/bash "$CR" "${words[@]}" 2>&1)
  check "$?:$ERR" "1:cr: cannot start: HOME is not set; claude is not on PATH; git is not on PATH; gh is not on PATH; jq is not on PATH; yq is not on PATH; security is not on PATH; date is not on PATH; mkdir is not on PATH; mktemp is not on PATH; cat is not on PATH; rm is not on PATH" \
    "nothing on PATH and no HOME, cr $flags: every one named, ahead of anything else wrong"
done

# yq that is not mikefarah v4+, with no config file.
mkdir -p "$SANDBOX/yq-python" "$SANDBOX/yq-v3"
printf '#!/bin/sh\necho "yq 3.2.3"\n' >"$SANDBOX/yq-python/yq"
printf '#!/bin/sh\necho "yq (https://github.com/mikefarah/yq/) version 3.4.1"\n' >"$SANDBOX/yq-v3/yq"
chmod +x "$SANDBOX/yq-python/yq" "$SANDBOX/yq-v3/yq"
PYTHON_YQ_MSG="cr: cannot start: yq is not mikefarah yq v4 or higher: yq 3.2.3"
V3_YQ_MSG="cr: cannot start: yq is not mikefarah yq v4 or higher: yq (https://github.com/mikefarah/yq/) version 3.4.1"
# run_cr puts $SANDBOX/bin ahead of PATH, and it holds no yq.
PATH="$SANDBOX/yq-python:$PATH" run_cr "$REPO" x
check "$RC:$ERR:$(no_claude)" "1:$PYTHON_YQ_MSG:" "a yq that is not mikefarah's: exit 1, claude does not run"
PATH="$SANDBOX/yq-v3:$PATH" run_cr "$REPO" x
check "$RC:$ERR:$(no_claude)" "1:$V3_YQ_MSG:" "mikefarah yq v3: exit 1, claude does not run"

# Claude Code's version.
for old in 2.1.279 2.0.999 1.9.999; do
  echo "$old (Claude Code)" >"$SANDBOX/claude.version"
  run_cr "$REPO" x
  check "$RC:$ERR:$(no_claude)" "1:cr: cannot start: Claude Code is $old, older than 2.1.280:" "Claude Code $old: refused"
done
for new in 2.1.280 2.1.1000 2.2.0 3.0.0; do
  echo "$new (Claude Code)" >"$SANDBOX/claude.version"
  run_cr "$REPO" x
  check "$RC:$(no_claude)" "0:ran" "Claude Code $new: claude runs"
done
echo "no idea" >"$SANDBOX/claude.version"
run_cr "$REPO" x
check "$RC:$(no_claude)" "1:" "Claude Code naming no version: refused"
rm "$SANDBOX/claude.version"

# github-tools missing, disabled, or unlisted because the list fails: cr
# refuses on every launch, before it resolves anything, writing no merged
# file even with a layer present -- inside a repo with an origin, one with
# none, and outside any git repo, which it leaves without a .git.
GITHUB_TOOLS_MSG="cr: cc-tools needs the github-tools plugin installed and enabled; install or enable github-tools@thevoskamps to use cr"
for plugins in "[]" "[$(entry other@thevoskamps true "$GITHUB_TOOLS")]" \
  "[$(entry github-tools@thevoskamps false "$GITHUB_TOOLS")]" "list fails"; do
  if [ "$plugins" = "list fails" ]; then
    echo 1 >"$SANDBOX/list.rc"
  else
    echo "$plugins" >"$SANDBOX/plugins.json"
  fi
  for dir in "$REPO" "$LOCAL" "$SANDBOX/outside"; do
    mkdir -p "$dir"
    run_cr "$dir" x
    check "$RC:$ERR:$(no_claude)" "1:$GITHUB_TOOLS_MSG:" "github-tools $plugins, in ${dir##*/}: exit 1 naming github-tools"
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
mkdir "$ACCOUNT" "$HOME/elsewhere" "$HOME/.claude.default" "$HOME/.claude.backup" "$HOME/.claude.a.b"
ln -s "$HOME/elsewhere" "$HOME/.claude.linked"
ln -s "$HOME/nowhere" "$HOME/.claude.dangling"
echo '{}' >"$HOME/.claude.json"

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

# An inherited CLAUDE_CONFIG_DIR: only the one --as names, which a deployed
# resolver exports, is accepted.
CLAUDE_CONFIG_DIR="$ACCOUNT" run_cr "$REPO" --as work_1-a x
check "$RC:$(no_claude)" "0:ran" "--as, inherited CLAUDE_CONFIG_DIR naming its directory: claude runs"
check_contains "$ENV" "ccd=$ACCOUNT
" "--as, inherited CLAUDE_CONFIG_DIR naming its directory: claude runs with it"
for bad in "$HOME/inherited" "$HOME/.claude" "$ACCOUNT" ''; do
  CLAUDE_CONFIG_DIR="$bad" run_cr "$REPO" x
  check "$RC:$ERR:$(no_claude)" "1:cr: CLAUDE_CONFIG_DIR is set in the environment, to '$bad'; unset it, and name an account with --as:" \
    "no --as, inherited CLAUDE_CONFIG_DIR '$bad': refused"
done
for bad in "$HOME/inherited" "$HOME/.claude.linked" "$ACCOUNT/" ''; do
  CLAUDE_CONFIG_DIR="$bad" run_cr "$REPO" --as work_1-a x
  check "$RC:$ERR:$(no_claude)" \
    "1:cr: CLAUDE_CONFIG_DIR is set in the environment, to '$bad' rather than the $ACCOUNT that --as work_1-a names; unset it:" \
    "--as, inherited CLAUDE_CONFIG_DIR '$bad': refused"
done
for flags in x "--no-plugin-overrides x" "--as work_1-a x"; do
  read -ra words <<<"$flags"
  for value in /somewhere ''; do
    CLAUDE_CODE_PLUGIN_DIRS="$value" run_cr "$REPO" "${words[@]}"
    check "$RC:$ERR:$(no_claude)" "1:cr: CLAUDE_CODE_PLUGIN_DIRS is set in the environment; unset it, since cr sets it itself:" \
      "inherited CLAUDE_CODE_PLUGIN_DIRS '$value', cr $flags: refused"
  done
done

mv "$HOME/.claude" "$HOME/.claude.aside"
echo "a file" >"$HOME/.claude"
run_cr "$REPO" x
check "$RC:$(no_claude)" "1:" "logs/ cannot be created: exit 1, claude does not run"
check_contains "$ERR" "cr: cannot create $HOME/.claude/logs" "logs/ cannot be created: stderr names it"
rm "$HOME/.claude"
mv "$HOME/.claude.aside" "$HOME/.claude"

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

# bad_as_cases <label> <run> <arg> -- every refusal of --as by the function
# <run> given <arg> first.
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

# No keychain: gh's own login, no security call, nothing about gh.
run_cr "$REPO" --as work_1-a x
check "$RC:$SEC:$ERR" "0::$DETECTED" "--as, no keychain: no security call, nothing printed about gh"
check_contains "$ENV" "ght=unset" "--as, no keychain: GH_TOKEN stays unset"
check "$GHT" "unset" "--as, no keychain: github-ref's gh runs with no GH_TOKEN"
# refuses_tokens <label> <arg>… -- cr refuses an inherited GH_TOKEN and
# GITHUB_TOKEN, each alone and both.
refuses_tokens() {
  local label=$1 tail="unset it, since cr runs gh on the machine's own login here:"
  shift
  GH_TOKEN=inherited run_cr "$REPO" "$@" x
  check "$RC:$ERR:$(no_claude):$GH" "1:cr: set in the environment: GH_TOKEN; $tail:" "$label, inherited GH_TOKEN: refused, no gh call"
  GITHUB_TOKEN='' run_cr "$REPO" "$@" x
  check "$RC:$ERR:$(no_claude):$GH" "1:cr: set in the environment: GITHUB_TOKEN; $tail:" "$label, empty GITHUB_TOKEN: refused, no gh call"
  GH_TOKEN=a GITHUB_TOKEN=b run_cr "$REPO" "$@" x
  check "$RC:$ERR:$(no_claude):$GH" "1:cr: set in the environment: GH_TOKEN GITHUB_TOKEN; $tail:" "$label, both inherited: both named"
}
refuses_tokens "--as, no keychain" --as work_1-a

# The keychain holds the token.
mkdir -p "$ACCOUNT/gh"
: >"$KEYCHAIN"
echo stored-token >"$SANDBOX/security.token"
run_cr "$REPO" --as work_1-a x
check "$RC:$SEC" "0:find-generic-password -s cr-gh:github.com -a work_1-a -w $KEYCHAIN" \
  "--as, a keychain: the token is read from the keychain named by its absolute path"
check_contains "$ENV" "ght=stored-token" "--as, a keychain: claude runs with GH_TOKEN set to the stored token"
check "$GHT" "stored-token" "--as, a keychain: github-ref's gh runs with the stored token"
GH_TOKEN=inherited GITHUB_TOKEN=inherited2 run_cr "$REPO" --as work_1-a x
check_contains "$ENV" "ght=stored-token
gbt=inherited2" "--as, a keychain, inherited tokens: the stored token as GH_TOKEN, GITHUB_TOKEN as it was"
check "$GHT" "stored-token" "--as, a keychain, inherited GH_TOKEN: github-ref's gh runs with the stored token"

# Without --as, a keychain on disk changes nothing.
run_cr "$REPO" x
check "$RC:$SEC" "0:" "no --as, an account has a keychain: no security call"
check_contains "$ENV" "ght=unset" "no --as: GH_TOKEN stays unset"
refuses_tokens "no --as"

# The read fails, or finds an empty token.
REFUSAL="cr: --as: no gh token for work_1-a in $KEYCHAIN; log in with: cr-account-links gh-login work_1-a"
echo 44 >"$SANDBOX/security.rc"
GH_TOKEN=inherited run_cr "$REPO" --as work_1-a x
check "$RC:$ERR:$(no_claude):$GH" "1:$REFUSAL::" "--as, the keychain read fails: exit 1 with the refusal, claude does not run"
rm "$SANDBOX/security.rc"
: >"$SANDBOX/security.token"
run_cr "$REPO" --as work_1-a x
check "$RC:$ERR:$(no_claude)" "1:$REFUSAL:" "--as, the keychain holds an empty token: exit 1 with the refusal"
rm -r "$ACCOUNT/gh" "$SANDBOX/security.token"

# --- bin/cr: exit status ----------------------------------------------------
reset
echo 7 >"$SANDBOX/claude.rc"
(cd "$REPO" && PATH="$SANDBOX/bin:$PATH" /bin/bash "$CR" x) >/dev/null 2>&1
check "$?" "7" "claude's exit status is cr's"

# --- bin/cr: the config file and --design -----------------------------------
CC_CONFIG="$XDG_CONFIG_HOME/cc-tools/config.yml"
DESIGN_DEFAULT='{"autoCompactEnabled":false,"idleCompaction":false}'
mkdir -p "$XDG_CONFIG_HOME/cc-tools"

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
check "$RC:$ARGS" "0:$(lines --name "[Design] x my-repo" --remote-control --allowedTools Grep Glob \
  --debug-file "$HOME/.claude/logs/[Design] x my-repo" --settings "$DMERGED" --effort medium --model opus)" \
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
check "$RC:$ARGS" "0:$(lines --name "[Design] x my-repo" --remote-control --allowedTools Grep Glob \
  --debug-file "$HOME/.claude/logs/[Design] x my-repo" --settings "$DMERGED" --effort high --add-dir "a b" --verbose --model opus)" \
  "--design, cr-design-args set: every argument but --settings passes to claude, before the passed-through ones"
check "$(merged .)" '{"x":[1]}' "--design, cr-design-args set: its inline --settings object is the merged file"
check "$(cmp -s "$CC_CONFIG" "$SANDBOX/config.before" && echo same)" "same" "--design: cr does not write the config"

# A bare first design argument is not taken into --allowedTools's list.
design_config "cr-design-args: \"--settings '{}' Bash\""
run_cr "$REPO" --design x --model opus
DMERGED=$(settings_arg)
check "$RC:$ARGS" "0:$(lines --name "[Design] x my-repo" --remote-control --allowedTools Grep Glob \
  --debug-file "$HOME/.claude/logs/[Design] x my-repo" --settings "$DMERGED" Bash --model opus)" \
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
check "$RC:$ARGS" "0:$(lines --name "[Design] x my-repo" --remote-control --debug-file "$HOME/.claude/logs/[Design] x my-repo" \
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
AFTER_ROOT=$ROOT_LINE
design_config "cr-design-args: \"--settings $SANDBOX/nothere.json\""
design_refusal "--settings naming no file" \
  "the --settings value '$SANDBOX/nothere.json' in cr-design-args in $CC_CONFIG is neither a JSON object nor a readable file holding one"
design_config "cr-design-args: \"--settings '[1]'\""
design_refusal "--settings an inline list" \
  "the --settings value '[1]' in cr-design-args in $CC_CONFIG is neither a JSON object nor a readable file holding one"
echo '[1]' >"$SANDBOX/list-settings.json"
design_config "cr-design-args: \"--settings $SANDBOX/list-settings.json\""
design_refusal "--settings a file holding a list" \
  "the --settings value '$SANDBOX/list-settings.json' in cr-design-args in $CC_CONFIG is neither a JSON object nor a readable file holding one"
AFTER_ROOT=
check "$(state_files)" "" "--design refusals write no merged file"

# bad_config_cases <label> <run>… -- every refusal of a config file, by the
# command <run>, which takes cr's arguments after its own. Each case leaves
# the config file it wrote.
bad_config_cases() {
  local label=$1 key value
  shift
  printf 'topics: []\n' >"$CC_CONFIG"
  bad_as "$label, no schema-version" "$CC_CONFIG has no integer schema-version" "$@" x
  : >"$CC_CONFIG"
  bad_as "$label, an empty config" "$CC_CONFIG is malformed: it is not a single YAML mapping" "$@" x
  printf 'schema-version: 1.5\n' >"$CC_CONFIG"
  bad_as "$label, schema-version 1.5" "$CC_CONFIG has no integer schema-version" "$@" x
  printf 'schema-version: 0\n' >"$CC_CONFIG"
  bad_as "$label, schema-version 0" "$CC_CONFIG has schema-version 0, lower than 1" "$@" x
  printf 'schema-version: 1\n---\nschema-version: 1\n' >"$CC_CONFIG"
  bad_as "$label, two YAML documents" "$CC_CONFIG is malformed: it is not a single YAML mapping" "$@" x
  for key in cr-plugin-overrides cr-plugin-overrides-confirm; do
    for value in '"true"' yes 1 '[true]' ''; do
      design_config "$key: $value"
      bad_as "$label, $key: $value" "$key in $CC_CONFIG is not a boolean" "$@" x
      bad_as "$label --no-plugin-overrides, $key: $value" "$key in $CC_CONFIG is not a boolean" "$@" --no-plugin-overrides x
    done
  done
  printf 'schema-version: 1\ntopics: [a\n' >"$CC_CONFIG"
  "$@" x
  check "$RC:$(no_claude)$([ -e "$SANDBOX/enabled.args" ] && echo ran)" "1:" "$label, malformed YAML: exit 1, nothing runs"
  check_contains "$ERR" "cr: $CC_CONFIG is malformed: " "$label, malformed YAML: stderr names the file"
  design_config
  chmod 000 "$CC_CONFIG"
  bad_as "$label, an unreadable config" "cannot read $CC_CONFIG" "$@" x
  chmod 644 "$CC_CONFIG"
}
bad_config_cases "cr" run_cr "$REPO"
bad_config_cases "cr --design" run_cr "$REPO" --design

printf 'schema-version: 7\nnew-key: 1\ncr-plugin-overrides: true\n' >"$CC_CONFIG"
cp "$CC_CONFIG" "$SANDBOX/config.before"
run_cr "$REPO" x --model opus
check "$RC:$(sed -n '9,$p' "$SANDBOX/claude.args")" "0:$(lines --model opus)" "a higher schema-version: claude runs, with no design argument"
check "$(cmp -s "$CC_CONFIG" "$SANDBOX/config.before" && echo same)" "same" "cr does not write the config"
rm "$CC_CONFIG"

# --- bin/cr: the plugin overrides -------------------------------------------
SETS="$XDG_STATE_HOME/cc-tools/plugin-overrides"

# override <account> <plugin> <N> -- put an override from pull request N,
# taken at commit c<N>, in the account's set.
override() {
  mkdir -p "$SETS/$1/$2/bin"
  printf 'source: "%s"\nkind: pr\nrepository: github.com/o/r\ncommit: c%s\nref: refs/pull/%s/head\nurl: https://github.com/o/r.git\n' "$3" "$3" "$3" \
    >"$SETS/$1/$2/.cr-plugin-override.yml"
}
# pr <state> <head> -- what gh answers about every pull request.
pr() {
  printf '{"data": {"repository": {"defaultBranchRef": {"name": "main"}, "pullRequest": {"state": "%s", "baseRefName": "main", "headRefOid": "%s"}}}}\n' \
    "$1" "$2" >"$SANDBOX/gh.pr"
}
pr OPEN c7

# With no set, an empty one, or overrides off, the command line and the
# environment are the same.
run_cr "$REPO" --no-plugin-overrides x
OFF_ARGS=$ARGS
OFF_ENV=$(sort "$SANDBOX/claude.allenv")
check_contains "$ENV" "cpd=unset" "--no-plugin-overrides: CLAUDE_CODE_PLUGIN_DIRS is unset"
# same_as_off <label> -- the last launch matches that one, and stderr names
# no override.
same_as_off() {
  check "$RC:$ARGS" "0:$OFF_ARGS" "$1: the command line is the one without overrides"
  check "$(sort "$SANDBOX/claude.allenv")" "$OFF_ENV" "$1: the environment is the one without overrides"
  check "$ERR" "$DETECTED" "$1: nothing about overrides on stderr, and no wait"
}
run_cr "$REPO" x
same_as_off "no override set"
check "$([ -e "$SETS" ] && echo there)" "" "no override set: cr creates none"
mkdir -p "$SETS/default"
run_cr "$REPO" x
same_as_off "an empty override set"
override default alpha 7
run_cr "$REPO" --no-plugin-overrides x
same_as_off "--no-plugin-overrides over a set with a plugin"
check "$GH" "repo view https://github.com/owner/my-repo.git --json url --jq .url" "--no-plugin-overrides: no prune"
design_config 'cr-plugin-overrides: false'
run_cr "$REPO" x
same_as_off "cr-plugin-overrides: false over a set with a plugin"
check "$GH" "repo view https://github.com/owner/my-repo.git --json url --jq .url" "cr-plugin-overrides: false: no prune"

# On: the overrides are printed, and cr waits for Enter.
LOADING="cr: loading plugin overrides from $SETS/default:
  alpha  from 7  at c7
cr: press Enter to launch with them "
echo >"$SANDBOX/stdin"
run_cr "$REPO" --plugin-overrides x
check "$RC:$ERR" "0:$LOADING$DETECTED" "--plugin-overrides over cr-plugin-overrides: false: the overrides are printed"
check_contains "$ENV" "cpd=$SETS/default" "--plugin-overrides: claude runs with the set"
rm "$CC_CONFIG"
run_cr "$REPO" x
check "$RC:$ERR:$ARGS" "0:$LOADING$DETECTED:$OFF_ARGS" "a set with a plugin, no config: loaded by default, after Enter"
check_contains "$ENV" "cpd=$SETS/default" "a set with a plugin: CLAUDE_CODE_PLUGIN_DIRS names it"
: >"$SANDBOX/stdin"
run_cr "$REPO" x
check "$RC:$ERR:$(no_claude)" "1:$LOADING
cr: no Enter was given; launching nothing:" "end of file in place of Enter: claude does not run"
design_config 'cr-plugin-overrides-confirm: true'
run_cr "$REPO" x
check "$RC:$(no_claude)" "1:" "cr-plugin-overrides-confirm: true: cr waits"
design_config 'cr-plugin-overrides-confirm: false'
run_cr "$REPO" x
check "$RC:$ERR" "0:${LOADING%cr: press*}$DETECTED" "cr-plugin-overrides-confirm: false: printed, no wait"

# Each account has its own set.
run_cr "$REPO" --as work_1-a x
check "$RC:$ERR" "0:$DETECTED" "--as, default's set alone holds a plugin: nothing is loaded"
check_contains "$ENV" "cpd=unset" "--as, default's set alone holds a plugin: CLAUDE_CODE_PLUGIN_DIRS is unset"
override work_1-a beta 7
run_cr "$REPO" --as work_1-a x
check_contains "$ENV" "cpd=$SETS/work_1-a" "--as: the account's set is loaded"
check_contains "$ERR" "  beta  from 7  at c7" "--as: the account's overrides are printed"
rm -r "$SETS/work_1-a"

# The naming run gets the set too, after the wait.
for flag in --issues --orchestrate --orchestrate-groom; do
  run_cr "$REPO" "$flag" 7
  check "$RC:$(grep cpd= "$SANDBOX/naming.env"):$(grep cpd= "$SANDBOX/claude.env")" "0:cpd=$SETS/default:cpd=$SETS/default" \
    "$flag: the naming run and the session load the same set"
done
rm "$CC_CONFIG"
run_cr "$REPO" --issues 7
check "$RC:$([ -e "$SANDBOX/naming.args" ] && echo named)" "1:" "--issues, no Enter: the naming run does not start"

# The prune runs first: what it clears is said, what it cannot judge refuses.
design_config 'cr-plugin-overrides-confirm: false'
pr OPEN c8
run_cr "$REPO" x
check "$RC" "0" "a stale override: claude runs"
check_contains "$ERR" "cr-plugin-override: warning: kept alpha: it is stale" "a stale override: the prune's warning is shown"
echo 1 >"$SANDBOX/gh.rc"
run_cr "$REPO" x
check "$RC:$(no_claude)" "1:" "the prune fails: exit 1, claude does not run"
check_contains "$ERR" "stub gh: refused
cr: cr-plugin-override prune failed; launching nothing" "the prune fails: stderr holds its error and says so"
rm "$SANDBOX/gh.rc"
override default gamma 8
pr MERGED c8
run_cr "$REPO" x
check "$RC:$ERR" "0:cleared alpha: github.com/o/r#7 is merged into main
cleared gamma: github.com/o/r#8 is merged into main
$DETECTED" "the prune clears the whole set: said, nothing is loaded, no wait"
check_contains "$ENV" "cpd=unset" "the prune clears the whole set: CLAUDE_CODE_PLUGIN_DIRS is unset"

# github-ref and cr-plugin-override come from the set when it holds their
# plugin. Each stand-in records that it ran.
pr OPEN c7
override default github-tools 7
cp "$GITHUB_TOOLS/bin/github-ref" "$SETS/default/github-tools/bin/real-ref"
cat >"$SETS/default/github-tools/bin/github-ref" <<EOF
#!/bin/bash
echo "\$1" >>"$SANDBOX/override-ref"
exec /bin/bash "$GITHUB_TOOLS/bin/github-ref" "\$@"
EOF
chmod +x "$SETS/default/github-tools/bin/github-ref"
echo '[]' >"$SANDBOX/plugins.json"
run_cr "$REPO" x
check "$RC:$(cat "$SANDBOX/override-ref" 2>/dev/null)" "0:origin" "github-tools overridden: its github-ref runs, with none installed"
run_cr "$REPO" --no-plugin-overrides x
check "$RC:$ERR" "1:$GITHUB_TOOLS_MSG" "github-tools overridden, overrides off, none installed: refused"
rm "$SANDBOX/override-ref"
echo "$PLUGINS_WITH_GITHUB_TOOLS" >"$SANDBOX/plugins.json"
run_cr "$REPO" --no-plugin-overrides x
check "$RC:$([ -e "$SANDBOX/override-ref" ] && echo ran)" "0:" "github-tools overridden, overrides off: the installed github-ref runs"
pr MERGED c7
run_cr "$REPO" x
check "$RC:$([ -e "$SANDBOX/override-ref" ] && echo ran):$(ls "$SETS/default")" "0::" \
  "github-tools cleared by the prune: the installed github-ref runs"

pr OPEN c7
override default cc-tools 7
cat >"$SETS/default/cc-tools/bin/cr-plugin-override" <<EOF
#!/bin/bash
echo "\$1" >>"$SANDBOX/override-tool"
EOF
run_cr "$REPO" x
check "$RC:$(tr '\n' ' ' <"$SANDBOX/override-tool")" "0:prune list " "cc-tools overridden: its cr-plugin-override runs"
rm "$SANDBOX/override-tool"

# cr run from the cc-tools override itself, as the resolver runs it.
cp -R "$TEST_DIR/../bin/." "$SETS/default/cc-tools/bin/"
INSTALLED_CR=$CR
CR="$SETS/default/cc-tools/bin/cr"
run_cr "$REPO" x
check "$RC:$(no_claude)" "0:ran" "cr run from a cc-tools override still open: claude runs"
pr MERGED c7
run_cr "$REPO" x
check "$RC:$ERR:$(no_claude)" "1:cleared cc-tools: github.com/o/r#7 is merged into main
cr: the prune cleared the cc-tools override this cr runs from; launching nothing. Relaunch, or add another cc-tools override and relaunch:" \
  "the prune clears the override cr runs from: refused, saying to relaunch"
CR=$INSTALLED_CR
pr OPEN c7

# The flags stand anywhere among the leading options, and pass on after them.
override default alpha 7
for flags in "--as work_1-a --no-plugin-overrides" "--no-plugin-overrides --as work_1-a" \
  "--design --no-plugin-overrides --cr-strict" "--name-prefix p --no-plugin-overrides --issues 7"; do
  read -ra words <<<"$flags"
  run_cr "$REPO" "${words[@]}"
  check "$RC:$(grep cpd= "$SANDBOX/claude.env")" "0:cpd=unset" "cr $flags: accepted, overrides off"
done
run_cr "$REPO" x --no-plugin-overrides
check "$(sed -n '9,$p' "$SANDBOX/claude.args"):$(grep cpd= "$SANDBOX/claude.env")" "--no-plugin-overrides:cpd=$SETS/default" \
  "--no-plugin-overrides after a name word: passed to claude"
for flags in "--plugin-overrides --no-plugin-overrides" "--no-plugin-overrides --as work_1-a --plugin-overrides"; do
  read -ra words <<<"$flags"
  bad_as "cr $flags" "give at most one of --plugin-overrides and --no-plugin-overrides" run_cr "$REPO" "${words[@]}" x
done
rm -r "$XDG_STATE_HOME/cc-tools"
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
check "$RC:$ARGS" "0:$(lines --name "[Run] Fix the thing #7 #8 my-repo" --remote-control \
  --debug-file "$HOME/.claude/logs/[Run] Fix the thing #7 #8 my-repo" "/sdlc:orchestrate 7 #8" --allowedTools Grep Glob \
  --allowedTools Bash)" "--orchestrate: the prompt follows --debug-file's value, ahead of every option taking several values"
run_cr "$REPO" --orchestrate-groom '#7'
check "$RC:$(sed -n 6p "$SANDBOX/claude.args"):$(grep -c orchestrate "$SANDBOX/claude.args")" "0:/sdlc:orchestrate-groom #7:1" \
  "--orchestrate-groom: the prompt is /sdlc:orchestrate-groom with the issues as given"
check "$(sed -n 2p "$SANDBOX/naming.args")" "/sdlc:orchestrate-slug #7" "--orchestrate-groom: the naming run gets the issues as given"
run_cr "$REPO" --orchestrate-ready 7
check "$RC:$(no_naming):$(tail -n 2 "$SANDBOX/claude.args")" "0::$(lines --orchestrate-ready 7)" \
  "--orchestrate-ready: no issue flag of cr's, so it passes to claude and no naming run starts"

run_cr "$REPO" --name-prefix "WIP x" --issues 7
check "$RC:$(sed -n 2p "$SANDBOX/claude.args")" "0:WIP x: Fix the thing #7 my-repo" "--name-prefix: the session is <text>: <slug-line> <repo>"
check "$(sed -n 5p "$SANDBOX/claude.args")" "$HOME/.claude/logs/WIP x: Fix the thing #7 my-repo" "--name-prefix: the debug log takes the name"

echo '{"is_error": false, "result": "anything at all #8."}' >"$SANDBOX/naming.out"
run_cr "$REPO" --issues 7 8
check "$RC:$(sed -n 2p "$SANDBOX/claude.args")" "0:anything at all #8. my-repo" \
  "--issues: any non-empty result is the slug line, whatever its content"
rm "$SANDBOX/naming.out"

# --design with every issue flag, and every leading option in any order.
for case in "--issues|[Design] " "--orchestrate|[Run] " "--orchestrate-groom|[Groom] "; do
  flag=${case%|*}
  run_cr "$REPO" --name-prefix p --design --cr-strict "$flag" 7 --model opus
  check "$RC:$(sed -n 2p "$SANDBOX/claude.args")" "0:${case#*|}p: Fix the thing #7 my-repo" \
    "--design $flag: the modality prefix, then --name-prefix's text and the slug-derived name"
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
mkdir -p "$ACCOUNT/gh"
: >"$KEYCHAIN"
echo stored-token >"$SANDBOX/security.token"
run_cr "$REPO" --design --as work_1-a --name-prefix p --orchestrate 7
check "$RC:$(cat "$SANDBOX/naming.env")" "0:$(lines "pwd=$REPO" "ccd=$ACCOUNT" ght=stored-token cpd=unset)" \
  "--as before the issue flag: the naming run has the account's CLAUDE_CONFIG_DIR and GH_TOKEN"
check "$(sed -n '/^--debug-file$/{n;p;}' "$SANDBOX/claude.args")" "$ACCOUNT/logs/[Run] p: Fix the thing #7 my-repo" \
  "--as with an issue flag: the debug log is the account's"
rm -r "$ACCOUNT/gh" "$SANDBOX/security.token"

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
for out in "not json" '{"result": 5}' '{"other": "x"}'; do
  echo "$out" >"$SANDBOX/naming.out"
  run_cr "$REPO" --issues 7
  check "$RC:$ERR:$(no_claude)" "1:${ROOT_LINE}$NAMING_FAILED 7: cr cannot read the naming run's output; launching nothing
cr: the naming run's stderr: boom:" \
    "the naming run prints '$out': exit 1 quoting its stderr, the session does not launch"
done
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
bad_flags "two issue flags" "give at most one of --issues, --orchestrate and --orchestrate-groom" --issues 7 --orchestrate 8
bad_flags "two issue flags, no issue between" "--issues needs at least one issue, as N or #N" --issues --orchestrate 8
bad_flags "--name-prefix=<text>" "spell the prefix as '--name-prefix <text>', not '--name-prefix=x'" --name-prefix=x --issues 7
bad_flags "--name-prefix empty" "--name-prefix needs non-empty text" --name-prefix "" --issues 7
bad_flags "--name-prefix with no text" "--name-prefix needs non-empty text" --name-prefix
bad_flags "--name-prefix without an issue flag" \
  "--name-prefix needs one of --issues, --orchestrate and --orchestrate-groom" --name-prefix x foo
for flag in --issues --orchestrate --orchestrate-groom; do
  bad_flags "$flag with no issue" "$flag needs at least one issue, as N or #N" "$flag"
  bad_flags "$flag then a flag" "$flag needs at least one issue, as N or #N" "$flag" --model opus
  for bad in 7x '#' '' '##7' owner/repo#7; do
    bad_flags "$flag '$bad'" "$flag: '$bad' is not an issue; give each as N or #N" "$flag" 7 "$bad"
  done
done

# --- bin/cr: the modality prefix --------------------------------------------
# composed -- the name cr gave the last launch, and the debug log's.
composed() {
  sed -n 2p "$SANDBOX/claude.args"
  sed -n '/^--debug-file$/{n;p;}' "$SANDBOX/claude.args"
}

# composed_as <name> -- what composed prints for a session cr named <name>.
composed_as() {
  lines "$1" "$HOME/.claude/logs/$1"
}

# With no design argument, the arguments cr adds itself end at Glob, so what
# follows it is what passed through.
design_config 'cr-design-args: ""'

# passed -- the last launch's arguments after cr's own, given that
# cr-design-args is empty.
passed() {
  sed '1,/^Glob$/d' "$SANDBOX/claude.args"
}

run_cr "$REPO" --design
check "$(sed -n 2p "$SANDBOX/claude.args" | sed 's/[A-Z][a-z][a-z][0-3][0-9]-[0-2][0-9]:[0-5][0-9]/STAMP/')" "[Design] STAMP my-repo" \
  "--design, no name words: the prefix, then the date stamp"

# Each modality's launch with the prefix it gives, and a composed name.
for case in "--design x|[Design] |x my-repo" "--design --issues 7|[Design] |Fix the thing #7 my-repo" \
  "--orchestrate 7|[Run] |Fix the thing #7 my-repo" "--design --orchestrate 7|[Run] |Fix the thing #7 my-repo" \
  "--orchestrate-groom 7|[Groom] |Fix the thing #7 my-repo" "--design --orchestrate-groom 7|[Groom] |Fix the thing #7 my-repo" \
  "--name-prefix wip --orchestrate-groom 7|[Groom] |wip: Fix the thing #7 my-repo" \
  "x||x my-repo" "--issues 7||Fix the thing #7 my-repo"; do
  IFS='|' read -r flags mode name <<<"$case"
  read -ra words <<<"$flags"
  run_cr "$REPO" "${words[@]}" --name "foo bar" --name=a=b -n c -nd --model opus
  check "$RC:$(composed)" "0:$(composed_as "$mode$name")" "cr $flags: the composed name and the debug log, a name passed through or not"
  check "$(passed)" "$(lines --name "${mode}foo bar" "--name=${mode}a=b" -n "${mode}c" "-n${mode}d" --model opus)" \
    "cr $flags: a passed-through name in each spelling gets '$mode' and nothing else"
  run_cr "$REPO" "${words[@]}" --verbose --name
  check "$(passed)" "$(lines --verbose --name)" "cr $flags: a last --name reaches claude as typed"
  run_cr "$REPO" "${words[@]}" -n
  check "$(passed)" "-n" "cr $flags: a last -n reaches claude as typed"
  run_cr "$REPO" "${words[@]}" -n a -- --name b --name=c -n d -ne
  check "$(passed)" "$(lines -n "${mode}a" -- --name b --name=c -n d -ne)" "cr $flags: nothing after a bare -- is prefixed"
  run_cr "$REPO" "${words[@]}" --name -- -n a
  check "$(passed)" "$(lines --name "${mode}--" -n "${mode}a")" "cr $flags: a -- that is --name's value does not end the options"
  typed=()
  prefixed=()
  for value in "-n foo" -nfoo --name=foo --name -n --; do
    typed+=(--append-system-prompt "$value" --name a --name=b -n c -nd)
    prefixed+=(--append-system-prompt "$value" --name "${mode}a" "--name=${mode}b" -n "${mode}c" "-n${mode}d")
  done
  run_cr "$REPO" "${words[@]}" "${typed[@]}"
  check "$(passed)" "$(lines "${prefixed[@]}")" \
    "cr $flags: a name's spelling or a -- as another option's value reaches claude as typed, and each name after it gets '$mode'"
done

# Every option that requires a value, by claude's own account, and options
# that take none, or none that starts with a `-`; each kind in one launch,
# with a session name after every option.
typed=()
prefixed=()
for opt in --add-dir --advisor --agent --agent-color --agent-id --agent-name --agent-type --agents --allowedTools \
  --allowed-tools --append-subagent-system-prompt --append-subagent-system-prompt-file --append-system-prompt \
  --append-system-prompt-file --autocompact --betas --channels --correlation-id \
  --dangerously-load-development-channels --debug-file --deep-link-last-fetch --deep-link-repo --disallowedTools \
  --disallowed-tools --effort --environment --fallback-model --fast-mode --file --input-format --json-schema \
  --managed-settings --max-budget-usd --max-thinking-tokens --max-turns --mcp-config --messaging-socket-path \
  --metadata --model --output-format --parent-session-id --permission-mode --permission-prompt-tool \
  --permission-prompts --plan-mode-instructions --plugin-dir --plugin-dir-no-mcp --plugin-url --pool --prefill \
  --project-config-root --ref \
  --remote-control-session-name-prefix --resume-drops-turn --resume-session-at --rewind-files --sdk-url \
  --session-id --setting-sources --settings --system-prompt --system-prompt-file --system-prompt-snapshot \
  --task-budget --team-name --teammate-mode --thinking --thinking-display --tools --workload; do
  typed+=("$opt" "-n foo" -n a)
  prefixed+=("$opt" "-n foo" -n "[Design] a")
done
run_cr "$REPO" --design x "${typed[@]}"
check "$(passed)" "$(lines "${prefixed[@]}")" "--design, each option that requires a value: its value reaches claude as typed"
typed=()
prefixed=()
for opt in --verbose --resume -r --continue -c --debug -d --worktree -w --model=opus; do
  typed+=("$opt" -n a)
  prefixed+=("$opt" -n "[Design] a")
done
run_cr "$REPO" --design x "${typed[@]}"
check "$(passed)" "$(lines "${prefixed[@]}")" "--design, each option that takes no dashed value: a -n after it is a session name"
run_cr "$REPO" --design x --add-dir a b -n c
check "$(passed)" "$(lines --add-dir a b -n "[Design] c")" "--design, an option given several values: a -n after them is a session name"

# The same spellings in cr-design-args. With design arguments, cr's own
# --allowedTools comes ahead of --debug-file, so passed does not isolate what
# follows cr's arguments; these cases read from the leading --effort instead.
design_config "cr-design-args: \"--effort high --name 'foo bar' --name=a -n b -nc\""
for case in "--design x|[Design] " "--design --orchestrate 7|[Run] " "--design --orchestrate-groom 7|[Groom] "; do
  mode=${case#*|}
  read -ra words <<<"${case%|*}"
  run_cr "$REPO" "${words[@]}" --name d
  check "$RC:$(sed -n '/^--effort$/,$p' "$SANDBOX/claude.args")" \
    "0:$(lines --effort high --name "${mode}foo bar" "--name=${mode}a" -n "${mode}b" "-n${mode}c" --name "${mode}d")" \
    "cr ${case%|*}: a name in cr-design-args gets the prefix in each spelling"
done
design_config "cr-design-args: \"--effort high --append-system-prompt '-n foo' --name a --append-system-prompt\""
run_cr "$REPO" --design x "-n bar" -n b
check "$(sed -n '/^--effort$/,$p' "$SANDBOX/claude.args")" \
  "$(lines --effort high --append-system-prompt "-n foo" --name "[Design] a" --append-system-prompt "-n bar" -n "[Design] b")" \
  "--design, another option's value in cr-design-args, or passed through for one ending it: as typed"
design_config 'cr-design-args: "--effort high -- --name a"'
run_cr "$REPO" --design x --name b
check "$(sed -n '/^--effort$/,$p' "$SANDBOX/claude.args")" "$(lines --effort high -- --name a --name b)" \
  "--design, a bare -- in cr-design-args: nothing after it is prefixed, the passed-through arguments included"
design_config 'cr-design-args: "--effort high --name"'
run_cr "$REPO" --design x
check "$(sed -n '/^--effort$/,$p' "$SANDBOX/claude.args")" "$(lines --effort high --name)" \
  "--design, --name last in cr-design-args with nothing passed through: as typed"
rm "$CC_CONFIG"

# --- bin/cr: --remote-work --------------------------------------------------
CHANNELS=(--dangerously-load-development-channels plugin:slack-remote-control@thevoskamps-remote-work)

# src <file> -- the SLACK_REMOTE_CONTROL line of an environment dump, empty
# when the variable is unset.
src() {
  grep '^SLACK_REMOTE_CONTROL=' "$SANDBOX/$1"
}

# remote_args <value> -- the arguments claude gets for --remote-work <value>,
# one per line.
remote_args() {
  case "$1" in
    rc) lines --remote-control ;;
    slack) lines "${CHANNELS[@]}" ;;
  esac
}

# swapped <value> -- the last launch's arguments with those --remote-work
# <value> gives in place of --remote-control.
swapped() {
  local a
  while IFS= read -r a; do
    if [ "$a" = --remote-control ]; then remote_args "$1"; else lines "$a"; fi
  done <"$SANDBOX/claude.args"
}

# Each launch without the flag, then with each value: the arguments differ
# in the remote ones alone. The date stamp could differ between two
# launches, so every case names the session.
design_config 'cr-design-args: "Bash --effort high"'
for flags in "x --model opus" "--orchestrate 7 --model opus" "--orchestrate-groom 7 --verbose" "--issues 7" \
  "--design x --model opus" "--design --orchestrate 7 --model opus" "--cr-strict --as work_1-a x"; do
  read -ra words <<<"$flags"
  run_cr "$REPO" "${words[@]}"
  check "$RC:$(grep -c '^--remote-control$' "$SANDBOX/claude.args"):$(src claude.allenv)" "0:1:" \
    "cr $flags: --remote-control, no SLACK_REMOTE_CONTROL"
  check_lacks "$ARGS" "--dangerously-load-development-channels" "cr $flags: no channels flag"
  RC_ARGS=$(swapped rc)
  SLACK_ARGS=$(swapped slack)
  NONE_ARGS=$(swapped none)
  PLAIN_ERR=$ERR
  run_cr "$REPO" --remote-work rc "${words[@]}"
  check "$RC:$ARGS:$(src claude.allenv):$ERR" "0:$RC_ARGS::$PLAIN_ERR" "--remote-work rc $flags: as without it"
  run_cr "$REPO" --remote-work none "${words[@]}"
  check "$RC:$ARGS:$(src claude.allenv):$ERR" "0:$NONE_ARGS::$PLAIN_ERR" \
    "--remote-work none $flags: no remote-control flag, all else as without it"
  run_cr "$REPO" --remote-work slack "${words[@]}"
  check "$RC:$ARGS:$(src claude.allenv):$ERR" "0:$SLACK_ARGS:SLACK_REMOTE_CONTROL=1:$PLAIN_ERR" \
    "--remote-work slack $flags: the channels flag and SLACK_REMOTE_CONTROL=1, all else as without it"
  # An option straight after the channel ends the flag's values.
  check "$(grep -A 1 '^plugin:slack-remote-control@' "$SANDBOX/claude.args" | sed -n '2s/^--.*/option/p')" "option" \
    "--remote-work slack $flags: an option follows the channel"
done
rm "$CC_CONFIG"

for flag in --issues --orchestrate --orchestrate-groom; do
  run_cr "$REPO" --remote-work slack "$flag" 7
  check "$RC:$(cat "$SANDBOX/naming.args"):$(src naming.allenv)" \
    "0:$(naming_args "/sdlc:orchestrate-slug 7" "cr naming #7 my-repo"):" \
    "--remote-work slack $flag: the naming run gets no channels flag and no SLACK_REMOTE_CONTROL"
done

# An inherited SLACK_REMOTE_CONTROL: only slack replaces it.
for flags in x "--remote-work rc x" "--remote-work none x"; do
  read -ra words <<<"$flags"
  for value in 1 other ''; do
    SLACK_REMOTE_CONTROL="$value" run_cr "$REPO" "${words[@]}"
    check "$RC:$(src claude.allenv)" "0:SLACK_REMOTE_CONTROL=$value" "cr $flags, inherited SLACK_REMOTE_CONTROL '$value': left as it is"
  done
done
SLACK_REMOTE_CONTROL=other run_cr "$REPO" --remote-work slack x
check "$RC:$(src claude.allenv)" "0:SLACK_REMOTE_CONTROL=1" "--remote-work slack, inherited SLACK_REMOTE_CONTROL: set to 1"

# Before and after each other leading option.
for own in --cr-strict "--as work_1-a" --design "--name-prefix p" --plugin-overrides --no-plugin-overrides; do
  for flags in "--remote-work slack $own" "$own --remote-work slack"; do
    read -ra words <<<"$flags"
    run_cr "$REPO" "${words[@]}" --issues 7
    check "$RC:$(src claude.allenv):$(grep -c -e '^--remote-work$' "$SANDBOX/claude.args")" "0:SLACK_REMOTE_CONTROL=1:0" \
      "cr $flags: accepted"
  done
done

run_cr "$REPO" x --remote-work slack
check "$RC:$(sed -n '9,$p' "$SANDBOX/claude.args"):$(sed -n 3p "$SANDBOX/claude.args"):$(src claude.allenv)" \
  "0:$(lines --remote-work slack):--remote-control:" "--remote-work after a name word: passed to claude"
run_cr "$REPO" --issues 7 --remote-work=bogus
check "$RC:$(sed -n '9,$p' "$SANDBOX/claude.args")" "0:--remote-work=bogus" "--remote-work=<value> after an issue flag's issues: passed to claude"
run_cr "$REPO" --issues 7 --remote-work bogus
check "$RC:$(sed -n '9,$p' "$SANDBOX/claude.args")" "0:$(lines --remote-work bogus)" \
  "--remote-work after an issue flag's issues: passed to claude"

for bad in bogus '' RC --as; do
  bad_flags "--remote-work '$bad'" "--remote-work: '$bad' is not one of rc, slack and none" --remote-work "$bad" x
done
bad_flags "--remote-work with no value" "--remote-work needs one of rc, slack and none" --cr-strict --remote-work
for value in rc slack none; do
  bad_flags "--remote-work twice, $value first" "--remote-work is given twice" --remote-work "$value" --design --remote-work slack x
  bad_flags "--remote-work=$value" "spell the remote work as '--remote-work <value>', not '--remote-work=$value'" \
    "--remote-work=$value" x
done

# slack adds no refusal and no message, and removes none.
mkdir -p "$SANDBOX/slackplain"
for dir in "$LOCAL" "$SANDBOX/slackplain"; do
  run_cr "$dir" x
  PLAIN_ERR=$ERR
  run_cr "$dir" --remote-work slack x
  check "$RC:$ERR:$(src claude.allenv)" "0:$PLAIN_ERR:SLACK_REMOTE_CONTROL=1" "--remote-work slack in ${dir##*/}: launches, printing what it prints without it"
  run_cr "$dir" --cr-strict x
  PLAIN_ERR=$ERR
  run_cr "$dir" --cr-strict --remote-work slack x
  check "$RC:$ERR:$(no_claude)" "1:$PLAIN_ERR:" "--remote-work slack --cr-strict in ${dir##*/}: refused as without it"
done
echo 1 >"$SANDBOX/gh.rc"
run_cr "$REPO" x
PLAIN_ERR=$ERR
run_cr "$REPO" --remote-work slack x
check "$RC:$ERR:$(no_claude)" "1:$PLAIN_ERR:" "--remote-work slack, gh cannot resolve the origin: refused as without it"
rm "$SANDBOX/gh.rc"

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
check "$ERR" "cr: --cr-strict: not inside a git repo" "--cr-strict outside a repo: stderr says why"
check "$ARGS:$([ -e "$PLAIN/.git" ] && echo git)" ":" "--cr-strict outside a repo: no claude, no git init"

run_cr "$PLAIN" x
check "$RC:$(sed -n 2p "$SANDBOX/claude.args")" "0:x (local)" "outside a repo: the repo is named (local)"
check_contains "$ENV" "git=yes" "outside a repo: claude runs inside a fresh git init"
check_contains "$ENV" "pwd=$PLAIN
" "outside a repo: claude runs from the current directory"
check "$([ -e "$PLAIN/.git" ] && echo left)" "" "outside a repo: the .git is removed on exit"
check "$ERR" "" "outside a repo: git's own error is not shown"

# Any other failure of the check: refused with git's error, no git init.
echo "gitdir: $SANDBOX/no-such-gitdir" >"$PLAIN/.git"
run_cr "$PLAIN" x
check "$RC:$(no_claude)" "1:" "a .git naming a missing directory: refused"
check_contains "$ERR" "cr: git cannot tell whether this directory is in a repo: fatal: not a git repository: " \
  "a .git naming a missing directory: git's error is shown"
rm "$PLAIN/.git"
mkdir "$SANDBOX/badconfig"
git init -q "$SANDBOX/badconfig"
echo "[core" >"$SANDBOX/badconfig/.git/config"
run_cr "$SANDBOX/badconfig" x
check "$RC:$(no_claude)" "1:" "a repo git cannot read: refused"
check_contains "$ERR" "bad config" "a repo git cannot read: git's error is shown"

local_layers "$PLAIN"
run_cr "$PLAIN" x
check "$RC:$(merged .order)" '0:["host","committed"]' "git init directory: only the host and committed layers apply"
check "$GH" "" "git init directory: no gh call"
check "$(dirname "$(settings_arg)")" "$XDG_STATE_HOME/cc-tools/local" "git init directory: the merged file is under local/"

for sig in INT TERM; do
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
for sig in INT TERM; do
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

# A PATH for the resolver: the stub claude, jq and yq.
mkdir -p "$SANDBOX/withjq"
ln -s "$SANDBOX/bin/claude" "$SANDBOX/withjq/claude"
ln -s "$JQ" "$SANDBOX/withjq/jq"
ln -s "$(command -v yq)" "$SANDBOX/withjq/yq"

# run_resolver <path> [<arg>…] -- run the resolver with PATH=<path>;
# leaves ERR and RC.
run_resolver() {
  local path=$1
  shift
  reset
  rm -f "$SANDBOX/enabled.args" "$SANDBOX/enabled.ccd" "$SANDBOX/disabled.args" "$SANDBOX/list.ccd"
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
check "$(cat "$SANDBOX/list.ccd"):$(cat "$SANDBOX/enabled.ccd")" "$ACCOUNT:$ACCOUNT" \
  "resolver --as: the plugin list and bin/cr both run with CLAUDE_CONFIG_DIR set to the account's directory"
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
  check "$RC:$(cat "$SANDBOX/list.ccd"):$(cat "$SANDBOX/enabled.ccd")" "5:$ACCOUNT:$ACCOUNT" \
    "resolver $flags: the plugin list and bin/cr run as the account"
  check "$(cat "$SANDBOX/enabled.args")" "$(lines "${words[@]}" --orchestrate 7 --model opus)" \
    "resolver $flags: the arguments reach bin/cr unchanged"
done
run_resolver "$SANDBOX/withjq" --issues 7 --as work_1-a
check "$(cat "$SANDBOX/list.ccd"):$(cat "$SANDBOX/enabled.args")" "unset:$(lines --issues 7 --as work_1-a)" \
  "resolver, --as after an issue flag: passed on, CLAUDE_CONFIG_DIR stays unset"
run_resolver "$SANDBOX/withjq" --design --name-prefix
check "$RC:$(cat "$SANDBOX/enabled.args")" "5:$(lines --design --name-prefix)" \
  "resolver, --name-prefix with no text: passed on for bin/cr to refuse"

# --as behind --remote-work <value>, and each use of it bin/cr refuses.
for value in rc slack none; do
  run_resolver "$SANDBOX/withjq" --remote-work "$value" --as work_1-a x
  check "$RC:$ERR:$(cat "$SANDBOX/list.ccd"):$(cat "$SANDBOX/enabled.ccd"):$(cat "$SANDBOX/enabled.args")" \
    "5::$ACCOUNT:$ACCOUNT:$(lines --remote-work "$value" --as work_1-a x)" \
    "resolver --remote-work $value --as: the plugin list and bin/cr run as the account, the arguments unchanged"
done
for flags in "--remote-work bogus x" --remote-work "--remote-work rc --remote-work slack x" "--remote-work=slack x" \
  "--remote-work --as nobody"; do
  read -ra words <<<"$flags"
  run_resolver "$SANDBOX/withjq" "${words[@]}"
  check "$RC:$ERR:$(cat "$SANDBOX/enabled.args")" "5::$(lines "${words[@]}")" \
    "resolver $flags: passed on as typed for bin/cr to refuse, nothing printed"
done

# An inherited CLAUDE_CONFIG_DIR or CLAUDE_CODE_PLUGIN_DIRS is refused.
for value in "$HOME/inherited" "$ACCOUNT" ''; do
  for flags in x "--as work_1-a x"; do
    read -ra words <<<"$flags"
    CLAUDE_CONFIG_DIR="$value" bad_as "resolver $flags, inherited CLAUDE_CONFIG_DIR '$value'" \
      "CLAUDE_CONFIG_DIR is set in the environment, to '$value'; unset it, and name an account with --as" \
      run_resolver "$SANDBOX/withjq" "${words[@]}"
    CLAUDE_CODE_PLUGIN_DIRS="$value" bad_as "resolver $flags, inherited CLAUDE_CODE_PLUGIN_DIRS '$value'" \
      "CLAUDE_CODE_PLUGIN_DIRS is set in the environment; unset it, since cr sets it itself" \
      run_resolver "$SANDBOX/withjq" "${words[@]}"
  done
done

bad_as_cases "resolver --as" run_resolver "$SANDBOX/withjq"

# The config file, and the cc-tools override.
bad_config_cases "resolver" run_resolver "$SANDBOX/withjq"
rm "$CC_CONFIG"
for account in default work_1-a; do
  mkdir -p "$SETS/$account/cc-tools/bin"
  cat >"$SETS/$account/cc-tools/bin/cr" <<EOF
#!/bin/sh
{
  echo "$account"
  echo "\${CLAUDE_CONFIG_DIR-unset}"
  for a in "\$@"; do printf '%s\n' "\$a"; done
} >"$SANDBOX/override.args"
exit 6
EOF
  chmod +x "$SETS/$account/cc-tools/bin/cr"
done
# resolves <expected> <label> <arg>… -- the resolver exits with the status
# <expected> starts with, and passes the arguments on to the bin/cr the rest
# names: `<account> <CLAUDE_CONFIG_DIR>` for that account's override, or
# `installed`.
resolves() {
  local want=$1 label=$2 got
  shift 2
  rm -f "$SANDBOX/override.args"
  run_resolver "$SANDBOX/withjq" "$@"
  if [ -f "$SANDBOX/override.args" ]; then
    got="$RC $(tr '\n' ' ' <"$SANDBOX/override.args")"
  else
    got="$RC installed $(tr '\n' ' ' <"$SANDBOX/enabled.args")"
  fi
  check "$got" "$want $* " "resolver, $label: $*"
}
resolves "6 default unset" "cc-tools overridden" a
resolves "6 default unset" "cc-tools overridden" --plugin-overrides a
resolves "6 work_1-a $ACCOUNT" "cc-tools overridden" --as work_1-a a
resolves "5 installed" "cc-tools overridden, overrides off" --no-plugin-overrides a
resolves "5 installed" "cc-tools overridden, overrides off" --as work_1-a --no-plugin-overrides a
resolves "5 installed" "cc-tools overridden, overrides off" --no-plugin-overrides --design --as work_1-a a
resolves "6 default unset" "the flag after a name word" a --no-plugin-overrides
for value in rc slack none; do
  resolves "6 work_1-a $ACCOUNT" "cc-tools overridden" --remote-work "$value" --as work_1-a a
  resolves "5 installed" "cc-tools overridden, overrides off" --remote-work "$value" --no-plugin-overrides a
done
design_config 'cr-plugin-overrides: false'
resolves "5 installed" "cr-plugin-overrides: false" a
resolves "6 default unset" "cr-plugin-overrides: false" --plugin-overrides a
for value in rc slack none; do
  resolves "6 default unset" "cr-plugin-overrides: false" --remote-work "$value" --plugin-overrides a
done
rm "$CC_CONFIG"
rm -r "$SETS/default/cc-tools"
resolves "5 installed" "a set without cc-tools" a
bad_as "resolver, both flags" "give at most one of --plugin-overrides and --no-plugin-overrides" \
  run_resolver "$SANDBOX/withjq" --plugin-overrides --cr-strict --no-plugin-overrides a
rm -r "$SETS"

# Prerequisites, whatever the arguments, ahead of the environment.
for tool in claude jq yq; do
  mv "$SANDBOX/withjq/$tool" "$SANDBOX/aside/$tool"
  bad_as "resolver, no $tool" "cannot start: $tool is not on PATH" run_resolver "$SANDBOX/withjq" a
  mv "$SANDBOX/aside/$tool" "$SANDBOX/withjq/$tool"
done
for flags in x "--as nobody" --as; do
  read -ra words <<<"$flags"
  ERR=$(env -u HOME CLAUDE_CONFIG_DIR=/x PATH="$SANDBOX/nothing" /bin/bash "$RESOLVER" "${words[@]}" 2>&1)
  check "$?:$ERR" "1:cr: cannot start: HOME is not set; claude is not on PATH; jq is not on PATH; yq is not on PATH" \
    "resolver $flags, nothing on PATH and no HOME: every one named"
done
bad_as "resolver, a yq that is not mikefarah's" "${PYTHON_YQ_MSG#cr: }" run_resolver "$SANDBOX/yq-python:$SANDBOX/withjq" a
bad_as "resolver, mikefarah yq v3" "${V3_YQ_MSG#cr: }" run_resolver "$SANDBOX/yq-v3:$SANDBOX/withjq" a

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
