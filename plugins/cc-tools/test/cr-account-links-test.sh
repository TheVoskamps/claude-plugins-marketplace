#!/usr/bin/env bash
#
# cr-account-links-test.sh -- drive plugins/cc-tools/bin/cr-account-links
# under the bash 3.2 macOS ships, with HOME pointed at a scratch directory:
# what list reports, what add creates, keeps and refuses, what remove
# removes and leaves, the refusals over arguments, the whitelist and yq,
# and gh-login's keychain, device flow and refusals, with curl and
# security stubbed so no case touches a real keychain or GitHub.
#
# Needs mikefarah yq v4 or higher and jq on PATH.
#
# Usage: cr-account-links-test.sh    (exit 0 when every case passes)

set -uo pipefail

TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LINKS="$TEST_DIR/../bin/cr-account-links"
SANDBOX="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/cr-account-links-test.XXXXXX")" && pwd -P)"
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

# last_line <text> -- the text's last line.
last_line() {
  printf '%s\n' "${1##*$'\n'}"
}

# above_last <text> -- every line of the text but its last, nothing for one
# line.
above_last() {
  case "$1" in *$'\n'*) printf '%s\n' "${1%$'\n'*}" ;; esac
}

export HOME="$SANDBOX/home"
CLAUDE="$HOME/.claude"
WHITELIST="$CLAUDE/.cc-tools/account-symlinks.yml"
WORK="$HOME/.claude.work"
# The whitelist is $HOME/.claude's whatever this holds.
export CLAUDE_CONFIG_DIR="$SANDBOX/decoy"

# whitelist <name>… -- write a whitelist naming the arguments.
whitelist() {
  local n
  {
    echo "schema-version: 1"
    echo "symlinks:"
    for n in "$@"; do echo "  - $n"; done
  } >"$WHITELIST"
}

# fresh -- a new home whose whitelist names CLAUDE.md, rules and skills,
# each present in ~/.claude, with no account.
fresh() {
  rm -rf "$HOME"
  mkdir -p "$CLAUDE/.cc-tools" "$CLAUDE/rules" "$CLAUDE/skills" "$CLAUDE/extra"
  echo text >"$CLAUDE/CLAUDE.md"
  whitelist CLAUDE.md rules skills
}

# run <arg>… -- run the script; leaves OUT, ERR and RC.
run() {
  OUT=$(/bin/bash "$LINKS" "$@" 2>"$SANDBOX/stderr")
  RC=$?
  ERR=$(cat "$SANDBOX/stderr")
}

# tree -- every path under the home but ~/.claude's own, with each
# symlink's target and each file's content, to compare before and after.
tree() {
  (cd "$HOME" && find . -path ./.claude -prune -o -print | sort | while IFS= read -r p; do
    if [ -L "$p" ]; then
      echo "$p -> $(readlink "$p")"
    elif [ -f "$p" ]; then
      echo "$p: $(cat "$p")"
    else
      echo "$p"
    fi
  done)
}

# row <state> <entry> -- one report line as the script prints it.
row() {
  printf '  %-15s  %s' "$1" "$2"
}

check "$([ -x "$LINKS" ] && echo yes)" "yes" "bin/cr-account-links is executable"

# --- arguments --------------------------------------------------------------
fresh
USAGE="1::cr-account-links: usage: cr-account-links list | add <name> | remove <name> | gh-login <name>"
for args in "" "bogus" "list x" "add" "remove" "add a b" "remove a b" "gh-login" "gh-login a b"; do
  read -ra words <<<"$args"
  run ${words[@]+"${words[@]}"}
  check "$RC:$OUT:$ERR" "$USAGE" "arguments '$args': refused with the usage"
done
for mode in add remove gh-login; do
  for bad in "" backup default a.b a/b "a b" .. "é"; do
    before=$(tree)
    run "$mode" "$bad"
    check "$RC:$ERR" "1:cr-account-links: '$bad' is not a valid account name" "$mode '$bad': refused"
    check "$(tree)" "$before" "$mode '$bad': nothing changed"
  done
done

# --- add --------------------------------------------------------------------
run add work
check "$RC:$ERR" "0:" "add, new account: exit 0"
check "$OUT" "work  $WORK
$(row created CLAUDE.md)
$(row created rules)
$(row created skills)" "add, new account: each link reported created"
for e in CLAUDE.md rules skills; do
  check "$(readlink "$WORK/$e")" "$CLAUDE/$e" "add, new account: $e links to the same name under ~/.claude"
done
check "$([ -e "$WORK/extra" ] && echo there)$([ -e "$CLAUDE_CONFIG_DIR" ] && echo decoy)" "" \
  "add: nothing unlisted is linked, and CLAUDE_CONFIG_DIR is not touched"

before=$(tree)
run add work
check "$RC:$OUT" "0:work  $WORK
$(row linked CLAUDE.md)
$(row linked rules)
$(row linked skills)" "add again: each link reported linked"
check "$(tree)" "$before" "add again: nothing changed"

fresh
mkdir -p "$WORK/rules"
echo mine >"$WORK/CLAUDE.md"
echo mine >"$WORK/rules/r"
run add work
check "$RC:$OUT" "0:work  $WORK
$(row kept "CLAUDE.md (real file)")
$(row kept "rules (real directory)")
$(row created skills)" "add over a real file and directory: kept and reported, the missing link created"
check "$(cat "$WORK/CLAUDE.md" "$WORK/rules/r")" "mine
mine" "add over a real file and directory: their content stands"

# refused_add <label> <message>… -- add work exits 1 with each message on
# stderr, and changes nothing.
refused_add() {
  local label=$1 before message
  shift
  before=$(tree)
  run add work
  check "$RC:$OUT" "1:" "$label: exit 1"
  for message in "$@"; do
    check_contains "$ERR" "cr-account-links: $message" "$label: stderr says '$message'"
  done
  check "$(tree)" "$before" "$label: nothing changed"
}

fresh
mkdir "$WORK"
ln -s "$CLAUDE/extra" "$WORK/skills"
refused_add "add, wrong target" "$WORK/skills is a symlink to $CLAUDE/extra (wrong target)" "nothing was changed"

fresh
mkdir "$WORK"
ln -s "$CLAUDE/gone" "$WORK/skills"
refused_add "add, dangling link" "$WORK/skills is a symlink to $CLAUDE/gone (dangling)"

fresh
rm -r "$CLAUDE/skills"
refused_add "add, missing source, no account" "$CLAUDE/skills does not exist" "nothing was changed"
check "$([ -e "$WORK" ] && echo there)" "" "add, missing source: the account directory is not created"
mkdir "$WORK"
ln -s "$CLAUDE/skills" "$WORK/skills"
refused_add "add, link whose source is gone" "$WORK/skills is a symlink to $CLAUDE/skills (dangling)"

fresh
rm "$CLAUDE/CLAUDE.md"
mkdir "$WORK"
echo mine >"$WORK/CLAUDE.md"
refused_add "add, real file whose source is gone" "$CLAUDE/CLAUDE.md does not exist" "nothing was changed"

fresh
rm -r "$CLAUDE/rules"
mkdir -p "$WORK/rules"
refused_add "add, real directory whose source is gone" "$CLAUDE/rules does not exist" "nothing was changed"

fresh
echo text >"$HOME/.claude.work"
refused_add "add, a plain file in the account's place" "$WORK exists and is not a directory"
fresh
ln -s "$HOME/nowhere" "$WORK"
refused_add "add, a dangling symlink in the account's place" "$WORK exists and is not a directory"

fresh
mkdir -p "$HOME/deep/er"
ln -s "$HOME/deep/er" "$WORK"
run add work
check "$RC:$(readlink "$HOME/deep/er/skills")" "0:$CLAUDE/skills" "add, the account directory is a symlink: links created in it"

# A relative link to the same name is right wherever the account is.
fresh
mkdir "$WORK"
ln -s ../.claude/skills "$WORK/skills"
ln -s "$CLAUDE/rules/" "$WORK/rules"
run add work
check "$RC:$OUT" "0:work  $WORK
$(row created CLAUDE.md)
$(row linked rules)
$(row linked skills)" "add: a relative target and a trailing slash each count as linked"

# A whitelist entry more is a link more.
whitelist CLAUDE.md rules skills extra extra
run add work
check "$RC:$(readlink "$WORK/extra")" "0:$CLAUDE/extra" "add, a name added to the whitelist: linked, once though listed twice"
echo "symlinks: []
schema-version: 7" >"$WHITELIST"
run add empty
check "$RC:$OUT:$([ -d "$HOME/.claude.empty" ] && ls -A "$HOME/.claude.empty")" "0:empty  $HOME/.claude.empty:" \
  "add, an empty whitelist of a higher schema-version: an empty account"

# --- list -------------------------------------------------------------------
fresh
run list
check "$RC:$OUT" "0:no accounts" "list: no accounts"

mkdir "$WORK" "$HOME/.claude.backup" "$HOME/.claude.backup.20260101_000000" "$HOME/.claude.backup.20260101_000000.2" \
  "$HOME/.claude.default" "$HOME/elsewhere"
echo '{}' >"$HOME/.claude.json"
ln -s "$HOME/elsewhere" "$HOME/.claude.linked"
whitelist CLAUDE.md rules skills docs plugins settings.json
mkdir "$CLAUDE/docs" "$CLAUDE/plugins"
echo '{}' >"$CLAUDE/settings.json"
ln -s "$CLAUDE/CLAUDE.md" "$WORK/CLAUDE.md"
ln -s "$CLAUDE/extra" "$WORK/rules"
ln -s "$CLAUDE/gone" "$WORK/skills"
mkdir "$WORK/docs"
echo mine >"$WORK/settings.json"
ln -s "$CLAUDE/extra" "$WORK/extra"
ln -s "$CLAUDE/gone/deep" "$WORK/.hidden"
ln -s "$HOME/elsewhere" "$WORK/outside"
mkdir "$WORK/gh"
: >"$WORK/gh/work.keychain-db"
before=$(tree)
run list
check "$RC:$ERR:$OUT" "0::linked  $HOME/.claude.linked
$(row missing CLAUDE.md)
$(row missing rules)
$(row missing skills)
$(row missing docs)
$(row missing plugins)
$(row missing settings.json)
$(row "gh missing" "$HOME/.claude.linked/gh/linked.keychain-db")
work  $WORK
$(row linked CLAUDE.md)
$(row "wrong target" "rules -> $CLAUDE/extra")
$(row dangling "skills -> $CLAUDE/gone")
$(row "real directory" docs)
$(row missing plugins)
$(row "real file" settings.json)
$(row "not whitelisted" ".hidden -> $CLAUDE/gone/deep")
$(row "not whitelisted" "extra -> $CLAUDE/extra")
$(row "gh present" "$WORK/gh/work.keychain-db")" \
  "list: every state, unlisted links into ~/.claude, the gh keychain last, no backup or default directory, no plain file"
check "$(tree)" "$before" "list: nothing changed"

whitelist extra
run list
check_contains "$OUT" "$(row linked extra)" "list, a name added to the whitelist: covered"

# --- remove -----------------------------------------------------------------
whitelist CLAUDE.md rules
before=$(tree)
run remove work
check "$RC:$OUT" "0:work  $WORK
$(row removed CLAUDE.md)
$(row removed extra)" "remove: each same-name link reported, whitelisted or not"
check "$(tree)" "$(printf '%s\n' "$before" | grep -v -e '^./.claude.work/CLAUDE.md ' -e '^./.claude.work/extra ')" \
  "remove: the directory and everything else stay"
run remove work
check "$RC:$OUT" "0:work  $WORK" "remove again: nothing to remove"

# --- list, where a target leads ---------------------------------------------
# listed_unlisted <label> <target> <yes|no> -- whether list reports an
# unlisted link to the target in the account.
listed_unlisted() {
  local got=no
  ln -s "$2" "$WORK/probe"
  run list
  case "$OUT" in *"$(row "not whitelisted" "probe -> $2")"*) got=yes ;; esac
  check "$RC:$ERR:$got" "0::$3" "list, $1 ($2)"
  rm "$WORK/probe"
}

fresh
mkdir -p "$WORK" "$HOME/elsewhere/sub"
ln -s "$HOME/elsewhere/sub" "$CLAUDE/away"
listed_unlisted "a relative target in a directory that is gone" ../.claude/nodir/z yes
listed_unlisted "a relative target by way of a directory that is gone" ../.claude/nodir/../z yes
listed_unlisted "an absolute target with '..' in a directory that is gone" "$CLAUDE/../.claude/nodir/z" yes
listed_unlisted "a relative target through a symlink under ~/.claude" ../.claude/away/z yes
listed_unlisted "a relative target that exists" ../.claude/extra yes
listed_unlisted "a target ending in '..'" ../.claude/extra/.. no
listed_unlisted "a target leaving through a symlink under ~/.claude" ../.claude/away/../z no
listed_unlisted "a target leaving ~/.claude" "$CLAUDE/nodir/../../z" no
listed_unlisted "a relative target elsewhere" ../.claude-other/nodir/z no
listed_unlisted "a relative target in the account" nodir/z no
listed_unlisted "the root" / no

# A relative target starts from where the account directory really is.
mv "$WORK" "$HOME/elsewhere/acct"
ln -s "$HOME/elsewhere/acct" "$WORK"
listed_unlisted "a relative target, the account a symlink" ../../.claude/nodir/z yes
listed_unlisted "a relative target elsewhere, the account a symlink" ../.claude/nodir/z no

# --- remove, a source that is gone, and no such account ---------------------
fresh
run add work
rm -r "$CLAUDE/skills"
run remove work
check "$RC:$([ -L "$WORK/skills" ] && echo left)" "0:" "remove: a same-name link whose source is gone is removed"
run remove none
check "$RC:$ERR" "1:cr-account-links: no account directory $HOME/.claude.none" "remove, no such account: refused"

# --- the whitelist ----------------------------------------------------------
# refused_whitelist <label> <message> [<tool error>] -- every mode exits 1
# with the message, which names the whitelist, below the tool error when
# one is given, and changes nothing. The tool error is matched as a prefix
# of yq's own line.
refused_whitelist() {
  local mode before
  before=$(tree)
  for mode in list "add work" "add other" "remove work"; do
    read -ra words <<<"$mode"
    run "${words[@]}"
    check "$RC:$OUT:$(last_line "$ERR")" "1::cr-account-links: $2" "$1, $mode: exit 1 naming the whitelist"
    if [ -n "${3-}" ]; then
      check_contains "|$(above_last "$ERR")" "|$3" "$1, $mode: yq's own error above the message"
    else
      check "$(above_last "$ERR")" "" "$1, $mode: nothing above the message"
    fi
  done
  check "$(tree)" "$before" "$1: nothing changed"
}

fresh
run add work
rm "$WORK/rules"
rm "$WHITELIST"
refused_whitelist "whitelist absent" "no whitelist at $WHITELIST"
mkdir "$WHITELIST"
refused_whitelist "whitelist a directory" "no whitelist at $WHITELIST"
rmdir "$WHITELIST"

# Each malformed whitelist, as printf's %b takes it. yq cannot parse the
# first, nor index the second, and its error shows.
printf 'schema-version: [1\n' >"$WHITELIST"
refused_whitelist "whitelist 'schema-version: [1\n'" "$WHITELIST is malformed" "Error: bad file '$WHITELIST'"
printf -- '- rules\n' >"$WHITELIST"
refused_whitelist "whitelist '- rules\n'" "$WHITELIST is malformed" "Error: cannot index array with 'schema-version'"
for text in '' 'text\n' 'schema-version: 1\n' 'schema-version: 1\nsymlinks: rules\n' \
  'schema-version: 1\nsymlinks: {rules: 1}\n' 'schema-version: 1\nsymlinks: [rules, 42]\n' \
  'schema-version: 1\nsymlinks: [[rules]]\n' 'schema-version: 1\nsymlinks: [~]\n' \
  'schema-version: one\nsymlinks: [rules]\n' 'schema-version: 1.5\nsymlinks: [rules]\n' \
  'schema-version: 1\nsymlinks: [rules]\n---\nschema-version: 1\nsymlinks: [rules]\n'; do
  printf '%b' "$text" >"$WHITELIST"
  refused_whitelist "whitelist '$text'" "$WHITELIST is malformed"
done
echo 'symlinks: [rules]' >"$WHITELIST"
refused_whitelist "whitelist with no stamp" "$WHITELIST has no schema-version"
for stamp in 0 -1; do
  printf 'schema-version: %s\nsymlinks: [rules]\n' "$stamp" >"$WHITELIST"
  refused_whitelist "whitelist stamped $stamp" "$WHITELIST has schema-version $stamp, and 1 or higher is needed"
done
for entry in '""' . .. a/b /a a/ '"a\nb"'; do
  printf 'schema-version: 1\nsymlinks: [rules, %s, skills]\n' "$entry" >"$WHITELIST"
  refused_whitelist "whitelist entry $entry" "$WHITELIST has an entry that is empty, '.', '..', or holds a '/' or a line break"
done

# The same account under a good whitelist runs, so the refusals above are
# the whitelist's.
whitelist CLAUDE.md rules skills
run add work
check "$RC" "0" "negative control: a good whitelist: add runs"

# --- yq and HOME ------------------------------------------------------------
# A PATH with no yq, then with a yq that is not mikefarah's v4.
mkdir "$SANDBOX/bin"
before=$(tree)
for mode in list "add other" "remove work"; do
  read -ra words <<<"$mode"
  ERR=$(PATH="$SANDBOX/bin" /bin/bash "$LINKS" "${words[@]}" 2>&1)
  check "$?:$ERR" "1:cr-account-links: yq is not on PATH; mikefarah yq v4 or higher is needed" "no yq, $mode: exit 1 naming yq"
done
for version in "yq 3.4.3" "yq (https://github.com/mikefarah/yq/) version 3.4.1"; do
  printf '#!/bin/sh\necho "%s"\n' "$version" >"$SANDBOX/bin/yq"
  chmod +x "$SANDBOX/bin/yq"
  ERR=$(PATH="$SANDBOX/bin" /bin/bash "$LINKS" list 2>&1)
  check "$?:$ERR" "1:cr-account-links: the yq on PATH is not mikefarah yq v4 or higher: $version" "$version: exit 1 naming yq"
done
check "$(tree)" "$before" "no usable yq: nothing changed"

for home in "-u HOME" "HOME="; do
  read -ra words <<<"$home"
  ERR=$(env "${words[@]}" /bin/bash "$LINKS" list 2>&1)
  check "$?:$ERR" "1:cr-account-links: HOME is not set" "env $home: refused"
done

# --- gh-login ---------------------------------------------------------------
# Stubs stand in for GitHub and the keychain, on a PATH holding nothing
# else gh-login runs but jq, mkdir and chmod, and no yq. Each appends its
# arguments, one line per call, to $SANDBOX/<name>.calls.
#
# curl answers the device code request with $SANDBOX/device.json, the
# n-th token request with line n of $SANDBOX/token.responses, and
# GET /user with $SANDBOX/user.json, recording what it reads on stdin to
# $SANDBOX/curl.stdin. security creates the keychain file create-keychain
# names, keeps the token an `add-generic-password` line on its stdin
# carries in $SANDBOX/stored, recording that stdin to $SANDBOX/security.stdin,
# and has find-generic-password succeed once a token is stored, printing it
# under -w, and fail with an error before. While $SANDBOX/security.fail
# exists, security -i exits 1 with an error at its first line and stores
# nothing. sleep returns at once.
GHBIN="$SANDBOX/ghbin"
mkdir -p "$GHBIN"
for t in jq mkdir chmod; do ln -s "$(command -v "$t")" "$GHBIN/$t"; done
cat >"$GHBIN/curl" <<EOF
#!/bin/sh
printf '%s\n' "\$*" >>"$SANDBOX/curl.calls"
for a in "\$@"; do url=\$a; done
case "\$url" in
  */login/device/code) /bin/cat "$SANDBOX/device.json" ;;
  */login/oauth/access_token)
    n=\$((\$(/bin/cat "$SANDBOX/token.count" 2>/dev/null || echo 0) + 1))
    echo "\$n" >"$SANDBOX/token.count"
    /usr/bin/sed -n "\${n}p" "$SANDBOX/token.responses"
    ;;
  */user)
    /bin/cat >>"$SANDBOX/curl.stdin"
    /bin/cat "$SANDBOX/user.json"
    ;;
esac
EOF
cat >"$GHBIN/security" <<EOF
#!/bin/sh
printf '%s\n' "\$*" >>"$SANDBOX/security.calls"
case "\$1" in
  create-keychain) : >"\$3" ;;
  -i)
    while IFS= read -r line; do
      printf '%s\n' "\$line" >>"$SANDBOX/security.stdin"
      if [ -f "$SANDBOX/security.fail" ]; then
        echo 'stub security -i: refused' >&2
        exit 1
      fi
      set -- \$line
      [ "\$1" != add-generic-password ] || printf '%s\n' "\$8" >"$SANDBOX/stored"
    done
    ;;
  find-generic-password)
    if [ ! -f "$SANDBOX/stored" ]; then
      echo 'stub security: the item could not be found' >&2
      exit 44
    fi
    case " \$* " in *" -w "*) /bin/cat "$SANDBOX/stored" ;; esac
    ;;
esac
EOF
cat >"$GHBIN/sleep" <<EOF
#!/bin/sh
printf '%s\n' "\$*" >>"$SANDBOX/sleep.calls"
EOF
chmod +x "$GHBIN/curl" "$GHBIN/security" "$GHBIN/sleep"

# gh_run <path> <arg>… -- run the script with PATH=<path>, forgetting the
# stubs' earlier calls; leaves OUT, ERR, RC and each stub's calls in CURL,
# SEC and SLEEP.
gh_run() {
  local path=$1
  shift
  rm -f "$SANDBOX"/*.calls "$SANDBOX/curl.stdin" "$SANDBOX/security.stdin" "$SANDBOX/token.count"
  OUT=$(PATH="$path" /bin/bash "$LINKS" "$@" 2>"$SANDBOX/stderr")
  RC=$?
  ERR=$(cat "$SANDBOX/stderr")
  CURL=$(cat "$SANDBOX/curl.calls" 2>/dev/null)
  SEC=$(cat "$SANDBOX/security.calls" 2>/dev/null)
  SLEEP=$(cat "$SANDBOX/sleep.calls" 2>/dev/null)
}

# mode <path> <octal> -- the octal when it is exactly <path>'s mode.
mode() {
  [ -z "$(find "$1" -prune -perm "$2")" ] || echo "$2"
}

DEVICE='{"device_code": "dev-code", "user_code": "ABCD-1234", "verification_uri": "https://github.com/login/device", "interval": 3}'
echo "$DEVICE" >"$SANDBOX/device.json"
USER_JSON='{"login": "octo-user"}'
echo "$USER_JSON" >"$SANDBOX/user.json"
PENDING='{"error": "authorization_pending"}'
SLOW='{"error": "slow_down", "interval": 8}'

# The whitelist absent and no yq on PATH: gh-login needs neither.
fresh
rm "$WHITELIST"
mkdir "$WORK"
KC="$WORK/gh/work.keychain-db"
printf '%s\n' "$PENDING" "$SLOW" '{"access_token": "gho_first", "token_type": "bearer"}' >"$SANDBOX/token.responses"
gh_run "$GHBIN" gh-login work
check "$RC:$ERR" "0:" "gh-login, no whitelist, no yq: exit 0"
check "$(mode "$WORK/gh" 700):$(mode "$KC" 600)" "700:600" "gh-login: the gh directory is mode 700 and the keychain 600"
check "$SEC" "create-keychain -P $KC
set-keychain-settings $KC
-i
find-generic-password -s cr-gh:github.com -a work -w $KC" \
  "gh-login, no keychain: created with -P and default settings, the token stored on stdin, every call naming it by path"
check "$(cat "$SANDBOX/stored")" "gho_first" "gh-login: the token is stored"
check "$(cat "$SANDBOX/security.stdin")" "add-generic-password -U -s cr-gh:github.com -a work -w gho_first \"$KC\"" \
  "gh-login: the token reaches security on stdin, in an add-generic-password -U for the keychain"
check_contains "$(sed -n 1p "$SANDBOX/curl.calls")" \
  "--data-urlencode client_id=178c6fc778ccc68e1d6a --data-urlencode scope=repo read:org project https://github.com/login/device/code" \
  "gh-login: the device code request carries gh's client ID and the scopes repo read:org project"
check "$(grep -c 'client_id=178c6fc778ccc68e1d6a.*access_token$' "$SANDBOX/curl.calls")" "3" \
  "gh-login: the token endpoint is polled until it answers with a token"
check "$SLEEP" "3
3
8" "gh-login: polls at the device code's interval, 5 seconds more after slow_down"
check "$(cat "$SANDBOX/curl.stdin")" 'header = "Authorization: Bearer gho_first"' \
  "gh-login: GET /user reads the token from curl's config on stdin"
check_contains "$OUT" "https://github.com/login/device" "gh-login: the verification URL is printed"
check_contains "$OUT" "ABCD-1234" "gh-login: the user code is printed"
check_contains "$OUT" "signed in as the GitHub user account work should act as" "gh-login: says which GitHub user to approve as"
check_contains "$OUT" "octo-user" "gh-login: the token's GitHub user is printed"
check "$(printf '%s\n%s\n%s\n%s\n' "$OUT" "$ERR" "$CURL" "$SEC" | grep -c gho_)" "0" \
  "gh-login: the token is in no argument and not in the output"

# A repeat login, under a malformed whitelist: the keychain is reused and
# the stored token replaced.
echo 'symlinks: [' >"$WHITELIST"
printf '%s\n' '{"access_token": "gho_second"}' >"$SANDBOX/token.responses"
gh_run "$GHBIN" gh-login work
check "$RC:$ERR" "0:" "gh-login again, a malformed whitelist: exit 0"
check "$SEC" "-i
find-generic-password -s cr-gh:github.com -a work -w $KC" "gh-login again: the keychain is reused, not recreated"
check "$(cat "$SANDBOX/stored")" "gho_second" "gh-login again: the stored token is replaced"

# A repeat login whose replacement fails leaves the old token stored, and
# must not report success.
printf '%s\n' '{"access_token": "gho_third"}' >"$SANDBOX/token.responses"
: >"$SANDBOX/security.fail"
gh_run "$GHBIN" gh-login work
rm "$SANDBOX/security.fail"
check "$RC:$ERR" "1:stub security -i: refused
cr-account-links: cannot store the token in $KC" \
  "gh-login again, security -i fails: exit 1 below security's error, the old token still stored"
check "$(cat "$SANDBOX/stored")" "gho_second" "gh-login again, security -i fails: the old token is untouched"
check_contains "$OUT" "ABCD-1234" "gh-login again, security -i fails: the device flow ran"
check "$(printf '%s\n' "$OUT" | grep -c 'now acts on')" "0" "gh-login again, security -i fails: no login is reported"

# With no token stored before, the read-back fails too, and its error shows.
mv "$SANDBOX/stored" "$SANDBOX/stored.kept"
: >"$SANDBOX/security.fail"
gh_run "$GHBIN" gh-login work
rm "$SANDBOX/security.fail"
mv "$SANDBOX/stored.kept" "$SANDBOX/stored"
check "$RC:$ERR" "1:stub security -i: refused
stub security: the item could not be found
cr-account-links: cannot store the token in $KC" \
  "gh-login, security -i and the read-back failing: exit 1 below both of security's errors"

# A device flow that ends in an error stores nothing.
for error in access_denied expired_token incorrect_device_code; do
  rm -f "$SANDBOX/stored"
  printf '%s\n' "$PENDING" "{\"error\": \"$error\", \"error_description\": \"GitHub says $error.\"}" >"$SANDBOX/token.responses"
  gh_run "$GHBIN" gh-login work
  check "$RC:$ERR" "1:cr-account-links: github.com refused the login: GitHub says $error.; nothing was stored" \
    "gh-login, $error: exit 1 with GitHub's error_description"
  check "$([ -f "$SANDBOX/stored" ] && echo stored):$SEC" ":" "gh-login, $error: nothing reaches the keychain"
done
echo '{"error": "unauthorized_client", "error_description": "No such client."}' >"$SANDBOX/device.json"
gh_run "$GHBIN" gh-login work
check "$RC:$ERR:$SLEEP" "1:cr-account-links: github.com refused the device code request: No such client.:" \
  "gh-login, the device code request refused: exit 1 with GitHub's error_description, no polling"

# An answer that is not one JSON object -- empty, whitespace only, not JSON,
# or JSON of another type -- is refused as such, below jq's own error, which
# never quotes the answer.
NOT_OBJECT='jq: error (at <stdin>:0): not exactly one JSON object'
for body in '' '   ' 'not json' '"a string"' '{} {}'; do
  jq_err=$NOT_OBJECT
  [ "$body" != 'not json' ] || jq_err='jq: parse error: Invalid numeric literal at line 1, column 4'
  printf '%s\n' "$body" >"$SANDBOX/device.json"
  gh_run "$GHBIN" gh-login work
  check "$RC:$ERR:$SLEEP" \
    "1:$jq_err
cr-account-links: github.com answered the device code request with something other than a JSON object:" \
    "gh-login, device code answer '$body': exit 1 naming a non-object answer below jq's error, no polling"
  echo "$DEVICE" >"$SANDBOX/device.json"
  rm -f "$SANDBOX/stored"
  printf '%s\n' "$PENDING" "$body" >"$SANDBOX/token.responses"
  gh_run "$GHBIN" gh-login work
  check "$RC:$ERR" \
    "1:$jq_err
cr-account-links: github.com answered the token request with something other than a JSON object; nothing was stored" \
    "gh-login, token answer '$body': exit 1 naming a non-object answer below jq's error"
  check "$([ -f "$SANDBOX/stored" ] && echo stored):$SEC" ":" "gh-login, token answer '$body': nothing reaches the keychain"
done

# An interval with a leading zero is read in base 10, through slow_down too.
echo '{"device_code": "dev-code", "user_code": "ABCD-1234", "interval": "08"}' >"$SANDBOX/device.json"
printf '%s\n' "$SLOW" '{"access_token": "gho_fourth"}' >"$SANDBOX/token.responses"
gh_run "$GHBIN" gh-login work
check "$RC:$ERR:$SLEEP" "0::8
13" "gh-login, interval 08 then slow_down: exit 0, polling at 8 then 13 seconds"
echo "$DEVICE" >"$SANDBOX/device.json"

# GET /user answering with an error, or with no JSON object, after the token
# is stored.
echo '{"message": "Bad credentials"}' >"$SANDBOX/user.json"
printf '%s\n' '{"access_token": "gho_fifth"}' >"$SANDBOX/token.responses"
gh_run "$GHBIN" gh-login work
check "$RC:$ERR" \
  "1:cr-account-links: the token is stored in $KC, but GET https://api.github.com/user named no user: Bad credentials" \
  "gh-login, GET /user refused: exit 1 with GitHub's message"
echo '<html>' >"$SANDBOX/user.json"
gh_run "$GHBIN" gh-login work
check "$RC:$ERR" \
  "1:jq: parse error: Invalid numeric literal at EOF at line 1, column 6
cr-account-links: the token is stored in $KC, but GET https://api.github.com/user answered with something other than a JSON object" \
  "gh-login, GET /user not JSON: exit 1 naming a non-object answer below jq's error"
echo "$USER_JSON" >"$SANDBOX/user.json"

# No account directory.
gh_run "$GHBIN" gh-login none
check "$RC:$ERR:$CURL:$SEC" "1:cr-account-links: no account directory $HOME/.claude.none::" \
  "gh-login, no account directory: refused, nothing contacted"
check "$([ -e "$HOME/.claude.none" ] && echo created)" "" "gh-login, no account directory: none is created"

# A PATH missing curl, jq or security, then all three.
rm -r "$WORK/gh"
for tool in curl jq security; do
  d="$SANDBOX/no-$tool"
  mkdir -p "$d"
  for t in curl jq security sleep mkdir chmod; do
    [ "$t" = "$tool" ] || ln -s "$GHBIN/$t" "$d/$t"
  done
  gh_run "$d" gh-login work
  check "$RC:$ERR" "1:cr-account-links: gh-login needs curl, jq and security on PATH, and these are missing: $tool" \
    "gh-login, no $tool: exit 1 naming it"
  check "$([ -e "$WORK/gh" ] && echo created):$CURL:$SEC" "::" "gh-login, no $tool: no directory, no keychain, no request"
done
mkdir -p "$SANDBOX/no-tools"
for t in sleep mkdir chmod; do ln -s "$GHBIN/$t" "$SANDBOX/no-tools/$t"; done
gh_run "$SANDBOX/no-tools" gh-login work
check "$RC:$ERR" "1:cr-account-links: gh-login needs curl, jq and security on PATH, and these are missing: curl jq security" \
  "gh-login, none of the three: exit 1 naming each"

echo
if [ "$FAILURES" -eq 0 ]; then
  echo "all passed"
else
  echo "$FAILURES failed"
  exit 1
fi
