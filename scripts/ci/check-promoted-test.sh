#!/bin/sh
# Test of check-promoted.sh in a temporary clone.
dir=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
failed=0
export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=core.autocrlf GIT_CONFIG_VALUE_0=false
commit() { echo "$1" > "$1.txt"; git add -A; git commit -qm "$1"; }
expect() {  # $1 - case, $2 - exit code, $3 - target, $4 - branch name, $5 - head
  sh "$dir/check-promoted.sh" "$3" "$4" "$5" >/dev/null 2>&1; code=$?
  [ "$code" = "$2" ] || { echo "FAIL: $1: expected exit $2, got $code"; failed=1; }
}
git init -q -b main "$tmp/o" && cd "$tmp/o" || exit 1
git config user.name "github-actions[bot]"; git config user.email "41898282+github-actions[bot]@users.noreply.github.com"
commit m1; git branch dev; git branch stage
git switch -q -c feat main; commit f1
git clone -q "$tmp/o" "$tmp/c" 2>/dev/null; cd "$tmp/c" || exit 1
expect "into dev: nothing to check" 0 dev feat origin/feat
expect "into stage before dev" 1 stage feat origin/feat
git -C "$tmp/o" switch -q dev; git -C "$tmp/o" merge -q --no-ff feat -m "Merge feat into dev"; git fetch -q origin
expect "into stage after dev" 0 stage feat origin/feat
expect "into main before stage" 1 main feat origin/feat
git -C "$tmp/o" switch -q stage; git -C "$tmp/o" merge -q --no-ff feat -m "Merge feat into stage"; git fetch -q origin
expect "into main after stage" 0 main feat origin/feat
expect "release branch is exempt" 0 main chore/Release-v1.0.0 origin/feat
[ "$failed" -eq 0 ] && echo "check-promoted-test: OK"
exit $failed
