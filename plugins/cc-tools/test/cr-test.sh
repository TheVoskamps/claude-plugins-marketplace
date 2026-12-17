#!/usr/bin/env bash
#
# cr-test.sh -- drive plugins/cc-tools/bin/cr, hooks/cr-resolver and
# hooks/cr-deploy.sh under the bash 3.2 macOS ships, with HOME,
# XDG_CONFIG_HOME and XDG_STATE_HOME pointed at scratch directories and a
# stub claude, a stub gh, a stub ssh and a stub security first on PATH --
# and, for the --design cases, a yq spy that records its calls and runs the
# real yq, or one of two fake yqs that are not mikefarah v4+, ahead of
# them -- and the stub claude's plugin list naming this checkout's
# github-tools: cr's argument handling, repo detection, repository
# identity, ssh host aliases included, settings layers and their merge,
# its refusals, a missing or disabled github-tools among them,
# GIT_CONFIG_GLOBAL, --as and the config directory, an inherited
# CLAUDE_CONFIG_DIR, --as and the account's gh token, --design and its
# config, the config's override keys, the issue flags, their naming run
# and their prompts, the plugin override set, its prune, confirmation and
# overridden tools, and exit status; the resolver's exec of the enabled
# cc-tools or the overridden one, its --as and override flags, behind
# --design and --name-prefix too, its config, its refusals and its failed
# execs; and the deploy hook's missing, differing, current and unwritable
# targets and its unset or empty HOME.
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
# and the status in $SANDBOX/list.rc, 0 when absent, writing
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
  exit "\$(/bin/cat "$SANDBOX/list.rc" 2>/dev/null || echo 0)"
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
# a real gh can pick a fork's `upstream`; it exits with the status in
# $SANDBOX/gh.rc, 0 when absent. An `api` call prints $SANDBOX/gh.graphql
# instead, nothing when that is absent.
cat >"$SANDBOX/bin/gh" <<EOF
#!/bin/sh
printf '%s\n' "\$*" >>"$SANDBOX/gh.calls"
echo "\${GH_TOKEN-unset}" >>"$SANDBOX/gh.token"
if [ "\$1" = api ]; then
  [ ! -f "$SANDBOX/gh.graphql" ] || /bin/cat "$SANDBOX/gh.graphql"
  exit "\$(/bin/cat "$SANDBOX/gh.rc" 2>/dev/null || echo 0)"
fi
case "\$3" in
  https://*) u=\${3%.git} ;;
  *) u=https://github.com/upstream/upstream-repo ;;
esac
if [ -f "$SANDBOX/gh.url" ]; then /bin/cat "$SANDBOX/gh.url"; else echo "\$u"; fi
exit "\$(/bin/cat "$SANDBOX/gh.rc" 2>/dev/null || echo 0)"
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

# reset -- forget the previous launch.
reset() {
  rm -f "$SANDBOX/claude.args" "$SANDBOX/claude.env" "$SANDBOX/claude.rc" "$SANDBOX/claude.signal" \
    "$SANDBOX/claude.survive" "$SANDBOX/claude.settings" "$SANDBOX/gh.calls" "$SANDBOX/gh.token" \
    "$SANDBOX/ssh.calls" "$SANDBOX/security.calls" "$SANDBOX/list.ccd" "$SANDBOX/naming.args" \
    "$SANDBOX/naming.env" "$SANDBOX/yq.calls"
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

# gh repo view fails: the local identity, host and committed layers only.
echo 1 >"$SANDBOX/gh.rc"
run_cr "$REPO" x
check "$RC:$(merged .order)" '0:["host","committed"]' "gh repo view fails: only the host and committed layers apply"
check "$(dirname "$(settings_arg)")" "$XDG_STATE_HOME/cc-tools/local" "gh repo view fails: the merged file is under local/"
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

# PATHs holding every tool cr runs but one; the stubs stand in for claude
# and gh.
for tool in git gh jq; do
  d="$SANDBOX/no-$tool"
  mkdir -p "$d"
  for t in claude gh; do ln -s "$SANDBOX/bin/$t" "$d/$t"; done
  for t in git jq date mkdir rm; do ln -s "$(command -v "$t")" "$d/$t"; done
  mv "$d/$tool" "$SANDBOX/aside-$tool"
  reset
  (cd "$REPO" && PATH="$d" /bin/bash "$CR" x) >/dev/null 2>"$SANDBOX/stderr"
  check "$?:$(no_claude)" "1:" "$tool not on PATH: exit 1, claude does not run"
  check "$(cat "$SANDBOX/stderr")" "cr: $tool is not on PATH" "$tool not on PATH: stderr names it"
  mv "$SANDBOX/aside-$tool" "$d/$tool"
done
# The same PATH with the tool put back launches claude, so the refusals
# above are the missing tool's and not the restricted PATH's.
reset
(cd "$REPO" && PATH="$SANDBOX/no-jq" /bin/bash "$CR" x) >/dev/null 2>&1
check "$?:$(no_claude)" "0:ran" "every tool on a restricted PATH: claude runs"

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
mkdir "$ACCOUNT" "$HOME/elsewhere" "$HOME/.claude.backup" "$HOME/.claude.a.b"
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

# An inherited CLAUDE_CONFIG_DIR, empty included, is refused with or
# without --as.
CCD_REFUSAL="cr: CLAUDE_CONFIG_DIR is set; unset it, and name an account with --as <name>"
for ccd in "$HOME/inherited" "$ACCOUNT" ''; do
  for flags in "" "--as work_1-a"; do
    read -ra words <<<"$flags"
    CLAUDE_CONFIG_DIR="$ccd" run_cr "$REPO" ${words[@]+"${words[@]}"} x
    check "$RC:$ERR:$(no_claude)$([ -e "$SANDBOX/list.ccd" ] && echo asked)" "1:$CCD_REFUSAL:" \
      "inherited CLAUDE_CONFIG_DIR '$ccd', flags '$flags': exit 1 naming it, nothing runs"
  done
done

mkdir -p "$HOME/.claude.nologs"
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

ERR=$(cd "$REPO" && env -u HOME PATH="$SANDBOX/bin:$PATH" /bin/bash "$CR" --as work_1-a x 2>&1)
check "$?:$ERR" "1:cr: --as: HOME is not set" "cr --as, HOME unset: exit 1 with a message"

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

# No keychain: GH_TOKEN as cr found it, no security call, nothing about gh.
run_cr "$REPO" --as work_1-a x
check "$RC:$SEC:$ERR" "0::$DETECTED" "--as, no keychain: no security call, nothing printed about gh"
check_contains "$ENV" "ght=unset" "--as, no keychain: GH_TOKEN stays unset"
check "$GHT" "unset" "--as, no keychain: github-ref's gh runs with no GH_TOKEN"
GH_TOKEN=inherited run_cr "$REPO" --as work_1-a x
check "$RC:$SEC:$ERR" "0::$DETECTED" "--as, no keychain, inherited GH_TOKEN: no security call, nothing printed about gh"
check_contains "$ENV" "ght=inherited" "--as, no keychain, inherited GH_TOKEN: left as it is"

# The keychain holds the token.
mkdir -p "$ACCOUNT/gh"
: >"$KEYCHAIN"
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
GH_TOKEN=inherited run_cr "$REPO" x
check_contains "$ENV" "ght=inherited" "no --as, inherited GH_TOKEN: left as it is"
check "$GHT" "inherited" "no --as, inherited GH_TOKEN: github-ref's gh runs with it"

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

printf 'topics: []\ncr-design-args: ""\n' >"$CC_CONFIG"
design_refusal "no schema-version" "$CC_CONFIG has no integer schema-version"
printf 'schema-version: 0\ncr-design-args: ""\n' >"$CC_CONFIG"
design_refusal "schema-version 0" "$CC_CONFIG has schema-version 0, lower than 1"
printf 'schema-version: 1\n---\nschema-version: 1\n' >"$CC_CONFIG"
design_refusal "two YAML documents" "$CC_CONFIG is malformed: it is not a single YAML mapping"
printf 'schema-version: 1\ntopics: [a\n' >"$CC_CONFIG"
run_cr "$REPO" --design x
check "$RC:$(no_claude)" "1:" "--design, malformed YAML: exit 1, claude does not run"
check_contains "$ERR" "cr: --design: $CC_CONFIG is malformed: " "--design, malformed YAML: stderr names the file"

design_config 'cr-design-args: ""'
chmod 000 "$CC_CONFIG"
design_refusal "an unreadable config" "cannot read $CC_CONFIG"
chmod 644 "$CC_CONFIG"

# yq missing, or not mikefarah v4+: the no-jq PATH holds every tool cr runs
# but yq.
reset
(cd "$REPO" && PATH="$SANDBOX/no-jq" /bin/bash "$CR" --design x) >/dev/null 2>"$SANDBOX/stderr"
check "$?:$(cat "$SANDBOX/stderr"):$(no_claude)" "1:cr: --design: yq is not on PATH; it needs mikefarah yq v4 or higher:" \
  "--design, no yq: exit 1 naming yq, claude does not run"
(cd "$REPO" && PATH="$SANDBOX/no-jq" /bin/bash "$CR" x) >/dev/null 2>"$SANDBOX/stderr"
check "$?:$(cat "$SANDBOX/stderr"):$(no_claude)" "1:cr: yq is not on PATH; it needs mikefarah yq v4 or higher:" \
  "no --design, a config, no yq: exit 1 naming yq without --design:, claude does not run"
PATH="$SANDBOX/yq-python:$PATH" design_refusal "a yq that is not mikefarah's" "yq is not mikefarah yq v4 or higher: yq 3.2.3"
PATH="$SANDBOX/yq-v3:$PATH" design_refusal "mikefarah yq v3" \
  "yq is not mikefarah yq v4 or higher: yq (https://github.com/mikefarah/yq/) version 3.4.1"
PATH="$SANDBOX/yq-v3:$PATH" run_cr "$REPO" x
check "$RC:$ERR:$(no_claude)" \
  "1:cr: yq is not mikefarah yq v4 or higher: yq (https://github.com/mikefarah/yq/) version 3.4.1:" \
  "no --design, a config, mikefarah yq v3: exit 1 without --design:, claude does not run"

# Without --design, a present config is read all the same, and a design
# key in it is not used.
PATH="$SANDBOX/yq-spy:$PATH" run_cr "$REPO" x --model opus
check "$RC:$([ -s "$SANDBOX/yq.calls" ] && echo called)" "0:called" "no --design, a config: cr runs yq"
check "$(sed -n '9,$p' "$SANDBOX/claude.args")" "$(lines --model opus)" "no --design: no design argument"
design_config 'cr-design-args: 5'
run_cr "$REPO" x
check "$RC" "0" "no --design: a cr-design-args that is not a string is not refused"
printf 'schema-version: 1\ntopics: [a\n' >"$CC_CONFIG"
run_cr "$REPO" x
check "$RC:$(no_claude)" "1:" "no --design, malformed YAML: exit 1, claude does not run"
check_contains "$ERR" "cr: $CC_CONFIG is malformed: " "no --design, malformed YAML: stderr names the file, without --design:"
printf 'topics: []\n' >"$CC_CONFIG"
run_cr "$REPO" x
check "$RC:$ERR" "1:cr: $CC_CONFIG has no integer schema-version" "no --design, no schema-version: exit 1"
for key in cr-plugin-overrides cr-plugin-overrides-confirm; do
  for bad in '"yes"' 1 '[true]' ''; do
    design_config "$key: $bad"
    run_cr "$REPO" x
    check "$RC:$ERR:$(no_claude)" "1:cr: $key in $CC_CONFIG is not a boolean:" "$key: $bad: exit 1, claude does not run"
  done
done
rm "$CC_CONFIG"
(cd "$REPO" && PATH="$SANDBOX/no-jq" /bin/bash "$CR" x) >/dev/null 2>&1
check "$?:$(no_claude)" "0:ran" "no --design, no config, no yq: claude runs"
PATH="$SANDBOX/yq-spy:$PATH" run_cr "$REPO" x
check "$RC:$(cat "$SANDBOX/yq.calls" 2>/dev/null)" "0:" "no --design, no config: no yq call"
PATH="$SANDBOX/yq-spy:$PATH" run_cr "$REPO" --design x
check "$RC:$([ -s "$SANDBOX/yq.calls" ] && echo called)" "0:called" "--design: cr runs yq"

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
mkdir -p "$ACCOUNT/gh"
: >"$KEYCHAIN"
echo stored-token >"$SANDBOX/security.token"
run_cr "$REPO" --design --as work_1-a --name-prefix p --orchestrate 7
check "$RC:$(cat "$SANDBOX/naming.env")" "0:$(lines "pwd=$REPO" "ccd=$ACCOUNT" ght=stored-token)" \
  "--as before the issue flag: the naming run has the account's CLAUDE_CONFIG_DIR and GH_TOKEN"
check "$(sed -n '/^--debug-file$/{n;p;}' "$SANDBOX/claude.args")" "$ACCOUNT/logs/p: Fix the thing #7 my-repo" \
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

# --- bin/cr: plugin overrides ------------------------------------------------
SETS="$XDG_STATE_HOME/cc-tools/plugin-overrides"
SET="$SETS/default"
PLAIN_LAUNCH=$(lines --name "x my-repo" --remote-control --debug-file "$HOME/.claude/logs/x my-repo" \
  --allowedTools Grep Glob)
OVERRIDE_LAUNCH=$(lines --name "x my-repo" --remote-control --plugin-dir "$SET" \
  --debug-file "$HOME/.claude/logs/x my-repo" --allowedTools Grep Glob)

# plugin_override <set> <name> <kind> <ref> <commit> -- a plugin folder in
# <set> with its marker, source and repository fixed.
plugin_override() {
  mkdir -p "$1/$2"
  printf 'source: "#7"\nkind: "%s"\nrepository: "github.com/owner/my-repo"\nref: "%s"\ncommit: "%s"\n' \
    "$3" "$4" "$5" >"$1/$2/.cr-plugin-override.yml"
}
# pr_state <state> <head> -- the answer the stub gh gives prune for any pull
# request.
pr_state() {
  printf '{"data": {"repository": {"defaultBranchRef": {"name": "main"}, "issueOrPullRequest": {"__typename": "PullRequest", "state": "%s", "baseRefName": "main", "headRefOid": "%s"}}}}\n' \
    "$1" "$2" >"$SANDBOX/gh.graphql"
}

run_cr "$REPO" x
check "$RC:$ARGS" "0:$PLAIN_LAUNCH" "no override set: the command line has no --plugin-dir"
mkdir -p "$SET"
run_cr "$REPO" x
check "$RC:$ARGS" "0:$PLAIN_LAUNCH" "an empty override set: the command line has no --plugin-dir"

plugin_override "$SET" alpha pr refs/pull/7/head abc
pr_state OPEN abc
run_cr "$REPO" x
check "$RC:$ARGS" "0:$OVERRIDE_LAUNCH" "a plugin in the set: --plugin-dir names the set"
check_contains "$ERR" "cr: plugin override: alpha from #7 at abc" "a plugin in the set: it is printed on stderr"
check_contains "$GH" "api graphql" "a plugin in the set: prune runs"

# Prune runs before the launch: a merged pull request's override is gone,
# and with it the --plugin-dir.
pr_state MERGED abc
run_cr "$REPO" x
check "$RC:$ARGS:$([ -d "$SET/alpha" ] && echo kept)" "0:$PLAIN_LAUNCH:" \
  "prune clears the only override: no --plugin-dir"
check_contains "$ERR" "cleared alpha: pull request #7 was merged" "prune's report reaches stderr"

plugin_override "$SET" alpha pr refs/pull/7/head abc
pr_state OPEN def
run_cr "$REPO" x
check "$RC:$ARGS" "0:$OVERRIDE_LAUNCH" "a stale override: kept and loaded"
check_contains "$ERR" "alpha is stale" "a stale override: prune's warning reaches stderr"
pr_state OPEN abc

# The naming run loads the override set the session does.
run_cr "$REPO" --issues 7
check "$RC:$(cat "$SANDBOX/naming.args")" "0:$(lines -p "/sdlc:orchestrate-slug 7" --name "cr naming #7 my-repo" \
  --plugin-dir "$SET" --output-format json)
$NAMING_TOOLS" "an override in the set, --issues: the naming run gets --plugin-dir naming the set"

# cr run from a cc-tools override, as the resolver execs it, whose prune
# clears that override and so deletes the folder cr runs from.
mkdir -p "$SET/cc-tools/bin"
cp "$CR" "$TEST_DIR/../bin/cr-plugin-override" "$SET/cc-tools/bin/"
plugin_override "$SET" cc-tools pr refs/pull/7/head abc
pr_state MERGED abc
CR="$SET/cc-tools/bin/cr" run_cr "$REPO" x
check "$RC:$ARGS:$([ -e "$SET/cc-tools" ] && echo kept)" "0:$PLAIN_LAUNCH:" \
  "prune clears the cc-tools override cr runs from: cr still lists the set and launches"
check_contains "$ERR" "cleared cc-tools: pull request #7 was merged" \
  "prune clears the cc-tools override cr runs from: prune's report reaches stderr"
check_lacks "$ERR" "list failed" "prune clears the cc-tools override cr runs from: list does not fail"
pr_state OPEN abc
plugin_override "$SET" alpha pr refs/pull/7/head abc

# The account's own set, its prune running as the account's GitHub user.
plugin_override "$SETS/work_1-a" beta pr refs/pull/7/head abc
mkdir -p "$ACCOUNT/gh"
: >"$ACCOUNT/gh/work_1-a.keychain-db"
echo stored-token >"$SANDBOX/security.token"
GH_TOKEN=inherited run_cr "$REPO" --as work_1-a x
check_contains "$ARGS" "--plugin-dir
$SETS/work_1-a
" "--as work_1-a: the account's set"
check_contains "$ERR" "cr: plugin override: beta from #7 at abc" "--as work_1-a: the account's overrides are printed"
check "$(sort -u <<<"$GHT")" "stored-token" "--as work_1-a, a keychain: prune's gh calls run with the account's token"
rm -r "$ACCOUNT/gh" "$SANDBOX/security.token"

# An account with no saved GitHub login: prune refuses to reach gh or a
# remote, and cr skips the prune and launches with the set as it is.
GH_TOKEN=inherited run_cr "$REPO" --as work_1-a x
check "$RC:$(ls "$SETS/work_1-a")" "0:beta" \
  "--as, no keychain, an override in the set: cr launches, prune clearing nothing"
check_lacks "$GH" "api graphql" "--as, no keychain, an override in the set: prune makes no gh call"
check_contains "$ARGS" "--plugin-dir
$SETS/work_1-a
" "--as, no keychain, an override in the set: the set is loaded"
check_contains "$ERR" "cr-plugin-override: work_1-a has no saved GitHub login" \
  "--as, no keychain, an override in the set: prune says the account has no login"
check_contains "$ERR" "cr: pruning the override set was skipped, work_1-a having no saved GitHub login; log it in with: cr-account-links gh-login work_1-a" \
  "--as, no keychain, an override in the set: cr says pruning was skipped and how to log the account in"
check_contains "$ERR" "cr: plugin override: beta from #7 at abc" \
  "--as, no keychain, an override in the set: the override kept is printed"
check_lacks "$ERR" "prune failed" "--as, no keychain, an override in the set: no prune failure is reported"
run_cr "$REPO" --as work_1-a --no-plugin-overrides x
check "$RC" "0" "--as, no keychain, an override in the set, --no-plugin-overrides: cr launches"
rm -r "$SETS/work_1-a"
GH_TOKEN=inherited run_cr "$REPO" --as work_1-a x
check "$RC:$(grep -c -- '--plugin-dir' "$SANDBOX/claude.args")" "0:0" \
  "--as, no keychain, no override in the set: cr launches"

# Overrides turned off, by flag or by the config.
for flags in "--no-plugin-overrides" "--as work_1-a --no-plugin-overrides" "--no-plugin-overrides --cr-strict"; do
  read -ra words <<<"$flags"
  plugin_override "$SETS/work_1-a" beta pr refs/pull/7/head abc
  run_cr "$REPO" "${words[@]}" x
  check "$RC:$(grep -c -- '--plugin-dir' "$SANDBOX/claude.args")" "0:0" "$flags: no --plugin-dir"
  check_lacks "$GH" "api graphql" "$flags: no prune"
done
rm -r "$SETS/work_1-a"
design_config "cr-plugin-overrides: false"
run_cr "$REPO" x
check "$RC:$ARGS" "0:$PLAIN_LAUNCH" "cr-plugin-overrides false: no --plugin-dir"
check_lacks "$GH" "api graphql" "cr-plugin-overrides false: no prune"
run_cr "$REPO" --plugin-overrides x
check "$RC:$ARGS" "0:$OVERRIDE_LAUNCH" "cr-plugin-overrides false, --plugin-overrides: the set is loaded"
design_config "cr-plugin-overrides: true"
run_cr "$REPO" x
check "$RC:$ARGS" "0:$OVERRIDE_LAUNCH" "cr-plugin-overrides true: the set is loaded"
for flags in "--plugin-overrides --no-plugin-overrides" "--no-plugin-overrides --as work_1-a --plugin-overrides"; do
  read -ra words <<<"$flags"
  bad_flags "$flags" "give at most one of --plugin-overrides and --no-plugin-overrides" "${words[@]}"
done
for flag in --plugin-overrides --no-plugin-overrides; do
  bad_flags "$flag twice" "$flag is given twice" "$flag" --cr-strict "$flag"
done

# The confirmation.
design_config "cr-plugin-overrides-confirm: true"
reset
(cd "$REPO" && printf '\n' | PATH="$SANDBOX/bin:$PATH" /bin/bash "$CR" x) >/dev/null 2>"$SANDBOX/stderr"
check "$?:$(no_claude)" "0:ran" "confirm true, Enter: claude runs"
check_contains "$(cat "$SANDBOX/stderr")" "cr: press Enter to launch with these overrides" "confirm true: cr asks for Enter"
reset
mkfifo "$SANDBOX/enter"
(cd "$REPO" && PATH="$SANDBOX/bin:$PATH" /bin/bash "$CR" x <"$SANDBOX/enter") >/dev/null 2>&1 &
cr_pid=$!
exec 7>"$SANDBOX/enter"
sleep 2
check "$(no_claude)" "" "confirm true: cr waits for Enter before launching"
echo >&7
exec 7>&-
wait "$cr_pid"
check "$?:$(no_claude)" "0:ran" "confirm true: Enter launches claude"
rm "$SANDBOX/enter"
run_cr "$REPO" x </dev/null
check "$RC:$(no_claude)" "1:" "confirm true, stdin closed: claude does not run"
check_contains "$ERR" "cr: stdin closed before Enter; not launching with these overrides" \
  "confirm true, stdin closed: cr says why"
for confirm in false absent; do
  if [ "$confirm" = false ]; then design_config "cr-plugin-overrides-confirm: false"; else rm "$CC_CONFIG"; fi
  run_cr "$REPO" x </dev/null
  check "$RC:$(no_claude)" "0:ran" "confirm $confirm: claude runs"
  check_lacks "$ERR" "press Enter" "confirm $confirm: cr does not ask for Enter"
done

# github-ref and cr-plugin-override come from the overridden plugins.
mkdir -p "$SET/github-tools/bin" "$SET/cc-tools/bin"
cat >"$SET/github-tools/bin/github-ref" <<EOF
#!/bin/sh
echo "\$*" >"$SANDBOX/override-github-ref"
echo 'github.com|owner|my-repo'
EOF
cat >"$SET/cc-tools/bin/cr-plugin-override" <<EOF
#!/bin/sh
echo "\$*" >>"$SANDBOX/override-cr-plugin-override"
EOF
rm -f "$SANDBOX/override-github-ref" "$SANDBOX/override-cr-plugin-override"
echo "[]" >"$SANDBOX/plugins.json"
run_cr "$REPO" x
check "$RC:$(cat "$SANDBOX/override-github-ref" 2>/dev/null)" "0:origin" \
  "github-tools overridden: its github-ref runs, with no installed github-tools needed"
check "$(cat "$SANDBOX/override-cr-plugin-override" 2>/dev/null)" "$(lines prune list)" \
  "cc-tools overridden: its cr-plugin-override runs prune, then list"
# A prune failing other than for a missing login still refuses the launch.
cat >"$SET/cc-tools/bin/cr-plugin-override" <<EOF
#!/bin/sh
[ "\$1" != prune ] || exit 1
EOF
run_cr "$REPO" x
check "$RC:$(no_claude)" "1:" "prune exits 1: claude does not run"
check_contains "$ERR" "cr-plugin-override prune failed; launch with --no-plugin-overrides" \
  "prune exits 1: cr says prune failed"
check_lacks "$ERR" "pruning the override set was skipped" "prune exits 1: not reported as skipped"
echo "$PLUGINS_WITH_GITHUB_TOOLS" >"$SANDBOX/plugins.json"
# Under --as, only an account with no keychain has its failed prune skipped.
plugin_override "$SETS/work_1-a" cc-tools pr refs/pull/7/head abc
mkdir "$SETS/work_1-a/cc-tools/bin"
cp "$SET/cc-tools/bin/cr-plugin-override" "$SETS/work_1-a/cc-tools/bin/"
rm -r "$SET"
mkdir -p "$ACCOUNT/gh"
: >"$ACCOUNT/gh/work_1-a.keychain-db"
echo stored-token >"$SANDBOX/security.token"
run_cr "$REPO" --as work_1-a x
check "$RC:$(no_claude)" "1:" "--as, a keychain, prune exits 1: claude does not run"
check_contains "$ERR" "cr-plugin-override prune failed; launch with --no-plugin-overrides" \
  "--as, a keychain, prune exits 1: cr says prune failed"
check_lacks "$ERR" "pruning the override set was skipped" "--as, a keychain, prune exits 1: not reported as skipped"
rm -r "$ACCOUNT/gh" "$SANDBOX/security.token"
run_cr "$REPO" --as work_1-a x
check "$RC:$(no_claude)" "0:ran" "--as, no keychain, prune exits 1: cr launches"
check_contains "$ERR" "cr: pruning the override set was skipped, work_1-a having no saved GitHub login" \
  "--as, no keychain, prune exits 1: cr says pruning was skipped"
check_lacks "$ERR" "prune failed" "--as, no keychain, prune exits 1: no prune failure is reported"
rm -r "$SETS/work_1-a"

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

# PATHs for the resolver: the stub claude, with and without jq.
mkdir -p "$SANDBOX/withjq" "$SANDBOX/nojq"
ln -s "$SANDBOX/bin/claude" "$SANDBOX/withjq/claude"
ln -s "$SANDBOX/bin/claude" "$SANDBOX/nojq/claude"
ln -s "$JQ" "$SANDBOX/withjq/jq"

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

for flags in "" "--as work_1-a"; do
  read -ra words <<<"$flags"
  CLAUDE_CONFIG_DIR="$HOME/inherited" run_resolver "$SANDBOX/withjq" ${words[@]+"${words[@]}"} x
  check "$RC:$ERR:$([ -e "$SANDBOX/list.ccd" ] && echo asked)$([ -e "$SANDBOX/enabled.args" ] && echo ran)" \
    "1:$CCD_REFUSAL:" "resolver, inherited CLAUDE_CONFIG_DIR, flags '$flags': exit 1 naming it, nothing runs"
done

bad_as_cases "resolver --as" run_resolver "$SANDBOX/withjq"

# With cc-tools in the account's override set, the resolver execs that
# override's bin/cr, unless overrides are off.
for set in default work_1-a; do
  mkdir -p "$SETS/$set/cc-tools/bin"
  cat >"$SETS/$set/cc-tools/bin/cr" <<EOF
#!/bin/sh
: >"$SANDBOX/override.args"
echo "\${CLAUDE_CONFIG_DIR-unset}" >"$SANDBOX/override.ccd"
for a in "\$@"; do printf '%s\n' "\$a" >>"$SANDBOX/override.args"; done
echo "$set" >>"$SANDBOX/override.args"
exit 6
EOF
  chmod +x "$SETS/$set/cc-tools/bin/cr"
done
# run_resolver_o <arg>… -- run_resolver on the PATH with jq and yq,
# forgetting which bin/cr ran before.
mkdir -p "$SANDBOX/withyq"
for t in claude jq; do ln -s "$SANDBOX/withjq/$t" "$SANDBOX/withyq/$t"; done
ln -s "$YQ" "$SANDBOX/withyq/yq"
run_resolver_o() {
  rm -f "$SANDBOX/override.args" "$SANDBOX/override.ccd"
  run_resolver "$SANDBOX/withyq" "$@"
}
run_resolver_o x
check "$RC:$(cat "$SANDBOX/override.args" 2>/dev/null):$([ -e "$SANDBOX/list.ccd" ] && echo asked)" "6:$(lines x default):" \
  "resolver, cc-tools overridden: execs the override's bin/cr, with no plugin list"
run_resolver_o --cr-strict --as work_1-a x
check "$RC:$(cat "$SANDBOX/override.args" 2>/dev/null):$(cat "$SANDBOX/override.ccd")" \
  "6:$(lines --cr-strict --as work_1-a x work_1-a):unset" \
  "resolver --as, cc-tools overridden: execs the account's override, CLAUDE_CONFIG_DIR unset"
for flags in "--no-plugin-overrides" "--as work_1-a --no-plugin-overrides" "--no-plugin-overrides --design --as work_1-a"; do
  read -ra words <<<"$flags"
  run_resolver_o "${words[@]}" x
  check "$RC:$([ -e "$SANDBOX/override.args" ] && echo override):$(cat "$SANDBOX/enabled.args" 2>/dev/null)" \
    "5::$(lines "${words[@]}" x)" "resolver $flags: execs the installed bin/cr"
done
design_config "cr-plugin-overrides: false"
run_resolver_o x
check "$RC:$([ -e "$SANDBOX/override.args" ] && echo override)" "5:" \
  "resolver, cr-plugin-overrides false: execs the installed bin/cr"
run_resolver_o --plugin-overrides x
check "$RC:$(cat "$SANDBOX/override.args" 2>/dev/null)" "6:$(lines --plugin-overrides x default)" \
  "resolver, cr-plugin-overrides false, --plugin-overrides: execs the override"
design_config "cr-plugin-overrides: 1"
run_resolver_o x
check "$RC:$ERR" "1:cr: cr-plugin-overrides in $CC_CONFIG is not a boolean" "resolver, a non-boolean key: refused"
design_config "cr-plugin-overrides-confirm: yes please"
run_resolver_o x
check "$RC:$ERR" "1:cr: cr-plugin-overrides-confirm in $CC_CONFIG is not a boolean" \
  "resolver, a non-boolean confirm key: refused"
printf 'schema-version: 1\ntopics: [a\n' >"$CC_CONFIG"
run_resolver_o x
check "$RC:$([ -e "$SANDBOX/override.args" ] && echo ran)" "1:" "resolver, a malformed config: exit 1, nothing runs"
check_contains "$ERR" "cr: $CC_CONFIG is malformed: " "resolver, a malformed config: stderr names it"
printf 'topics: []\n' >"$CC_CONFIG"
run_resolver_o x
check "$RC:$ERR" "1:cr: $CC_CONFIG has no integer schema-version" "resolver, no schema-version: refused"
design_config
run_resolver "$SANDBOX/withjq" x
check "$RC:$ERR" "1:cr: yq is not on PATH; it needs mikefarah yq v4 or higher" "resolver, a config, no yq: refused"
ln -s "$SANDBOX/yq-v3/yq" "$SANDBOX/withjq/yq"
run_resolver "$SANDBOX/withjq" x
check "$RC:$ERR" "1:cr: yq is not mikefarah yq v4 or higher: yq (https://github.com/mikefarah/yq/) version 3.4.1" \
  "resolver, a config, mikefarah yq v3: refused"
rm "$SANDBOX/withjq/yq" "$CC_CONFIG"
for flags in "--plugin-overrides --no-plugin-overrides" "--no-plugin-overrides --as work_1-a --plugin-overrides"; do
  read -ra words <<<"$flags"
  run_resolver_o "${words[@]}" x
  check "$RC:$ERR:$([ -e "$SANDBOX/override.args" ] && echo ran)$([ -e "$SANDBOX/enabled.args" ] && echo ran)" \
    "1:cr: give at most one of --plugin-overrides and --no-plugin-overrides:" "resolver $flags: refused, nothing runs"
done
run_resolver_o --no-plugin-overrides --no-plugin-overrides x
check "$RC:$ERR" "1:cr: --no-plugin-overrides is given twice" "resolver, --no-plugin-overrides twice: refused"
rm -r "$SETS"

ERR=$(env -u HOME PATH="$SANDBOX/withjq" /bin/bash "$RESOLVER" --as work_1-a x 2>&1)
check "$?:$ERR" "1:cr: --as: HOME is not set" "resolver --as, HOME unset: exit 1 with a message"

run_resolver "$SANDBOX/nojq" a
check "$RC" "1" "resolver, no jq: exit 1"
check_contains "$ERR" "cr: jq is not on PATH" "resolver, no jq: stderr says so"
check "$([ -f "$SANDBOX/enabled.args" ] && echo ran)" "" "resolver, no jq: bin/cr does not run"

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
