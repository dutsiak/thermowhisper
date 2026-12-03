#!/bin/sh
# Test of find-build.sh with a stub `gh` on PATH: $STUB_LIST - lines "run expired repo head sha", $STUB_PATH - the workflow of a run.
dir=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
failed=0
unset FORCE_BUILD
cat > "$tmp/gh" <<'STUB'
#!/bin/sh
case "$2" in
  */artifacts*) [ -z "$STUB_FAIL" ] || exit 1; cat "$STUB_LIST" ;;
  */runs/66) echo ".github/workflows/other.yml push main" ;;
  */runs/*) echo "$STUB_PATH ${STUB_EVENT:-pull_request} ${STUB_BRANCH:-feat/x}" ;;
esac
STUB
chmod +x "$tmp/gh"
export PATH="$tmp:$PATH" STUB_LIST="$tmp/list" STUB_PATH=.github/workflows/pr.yml GITHUB_REPOSITORY=o/r
git init -q -b main "$tmp/r" && cd "$tmp/r" || exit 1
git config user.name "github-actions[bot]"; git config user.email "41898282+github-actions[bot]@users.noreply.github.com"
git commit -q --allow-empty -m one; in=$(git rev-parse HEAD)
git switch -q -c other; git commit -q --allow-empty -m other; out=$(git rev-parse HEAD)
git switch -q main; git commit -q --allow-empty -m two; old=$in; git commit -q --allow-empty -m three; in=$(git rev-parse HEAD~1)
check() {   # $1 - case, $2 - expected output
  got=$(sh "$dir/find-build.sh" abc123 2>/dev/null)
  [ "$got" = "$2" ] || { echo "FAIL: $1: expected '$2', got '$got'"; failed=1; }
}
: > "$STUB_LIST";                                       check "nothing built" "run="
echo "11 false 1 1 $in" > "$STUB_LIST";                 check "built in a PR" "run=11"
STUB_PATH=.github/workflows/branch.yml;                 check "built by a branch run" "run=11"
STUB_PATH=.github/workflows/pr.yml@refs/pull/1/merge;   check "path with a ref" "run=11"
STUB_PATH=.github/workflows/pr.yml
echo "11 true 1 1 $in" > "$STUB_LIST";                  check "expired" "run="
echo "11 false 1 2 $in" > "$STUB_LIST";                 check "artifact of a fork" "run="
echo "66 false 1 1 $in" > "$STUB_LIST";                 check "another workflow" "run="
echo "11 false 1 1 $out" > "$STUB_LIST";                check "a branch that is not part of this code" "run="
echo "11 false 1 1 $old" > "$STUB_LIST";                check "an older commit of the history" "run="
echo "11 false 1 1 $(git rev-parse HEAD)" > "$STUB_LIST"; check "the checked-out commit itself" "run=11"
echo "11 false 1 1 0123456789012345678901234567890123456789" > "$STUB_LIST"; check "unknown commit" "run="
printf '11 true 1 1 %s\n22 false 1 2 %s\n66 false 1 1 %s\n33 false 1 1 %s\n' "$in" "$in" "$in" "$in" > "$STUB_LIST"; check "the first good one" "run=33"
export STUB_EVENT STUB_BRANCH
STUB_PATH=.github/workflows/branch.yml; STUB_EVENT=push; STUB_BRANCH=dev
echo "11 false 1 1 $out" > "$STUB_LIST";                check "a build of the branch dev (merged code)" "run=11"
STUB_BRANCH=feat/x;                                     check "a push run of a task branch" "run="
STUB_PATH=.github/workflows/pr.yml; STUB_EVENT=pull_request; STUB_BRANCH=dev; check "a PR run from a branch named dev" "run="
STUB_BRANCH=feat/x
echo "11 false 1 1 $in" > "$STUB_LIST"
STUB_FAIL=1; export STUB_FAIL;                          check "API error" "run="
unset STUB_FAIL
FORCE_BUILD=true; export FORCE_BUILD;                   check "forced" "run="
unset FORCE_BUILD
sh "$dir/find-build.sh" '$(touch pwned)' >/dev/null 2>&1; [ "$?" = 2 ] || { echo "FAIL: bad tree id accepted"; failed=1; }
[ ! -e pwned ] || { echo "FAIL: shell characters were run"; failed=1; }
[ "$failed" -eq 0 ] && echo "find-build-test: OK"
exit $failed
