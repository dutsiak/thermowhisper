#!/bin/sh
# Test of check-noise.sh in a temporary repository.
dir=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
failed=0
unset GITHUB_ACTIONS
export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=core.autocrlf GIT_CONFIG_VALUE_0=false
commit() { echo "$1" > "$1.txt"; git add -A; git commit -qm "$1"; }
into() { git switch -q "$2"; git merge -q --no-ff "$1" -m "Merge $1 into $2"; }
expect() {  # $1 - case, $2 - text that must be in the output, $3 - branch
  got=$(sh "$dir/check-noise.sh" dev "$3" 2>&1); code=$?
  case "$got" in *"$2"*) [ "$code" = 0 ] && return ;; esac
  echo "FAIL: $1: exit $code, output: $got"; failed=1
}
git init -q -b main "$tmp/r" && cd "$tmp/r" || exit 1
git config user.name "github-actions[bot]"; git config user.email "41898282+github-actions[bot]@users.noreply.github.com"
commit m1; git branch dev
git switch -q -c a main; commit a1
git switch -q -c b main; commit b1
into a dev; into b dev; into a main; into b main
git switch -q -c c main; commit c1
expect "main not synced into dev" "does not have yet" c
into main dev
expect "after the sync" "clean" c
into c dev                                       # c is in dev
git switch -q -c d main; commit d1; into d dev; into d main; into main dev
git switch -q c; git merge -q --no-ff main -m "Merge main into c"; commit c2
expect "main merged into a branch that is already in dev" "several common commits" c
git switch -q main; commit release; git switch -q -c e main; commit e1
expect "a commit only in main (one common commit)" "does not have yet" e
into main dev
expect "after its sync" "clean" e
[ "$failed" -eq 0 ] && echo "check-noise-test: OK"
exit $failed
