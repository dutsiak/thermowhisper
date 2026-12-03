#!/bin/sh
# Test of sync-back.sh: temporary repositories with a bare `origin`, and a stub `gh` on PATH.
dir=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
failed=0
export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=core.autocrlf GIT_CONFIG_VALUE_0=false
unset GITHUB_STEP_SUMMARY GITHUB_ACTIONS ASSIGNEE
printf '#!/bin/sh\necho "$*" >> "$GH_LOG"\ncase "$1 $2" in "pr list") cat "$GH_PRS" ;; "api --paginate") cat "$GH_FILES" ;; "issue list") cat "$GH_OPEN" ;; "issue create") echo https://example.invalid/issues/9 ;; esac\n' > "$tmp/gh"
chmod +x "$tmp/gh"
export PATH="$tmp:$PATH" GH_LOG="$tmp/gh.log" GH_OPEN="$tmp/gh.open" GH_PRS="$tmp/gh.prs" GH_FILES="$tmp/gh.files" GITHUB_REPOSITORY=o/r SYNC_PAUSE=0

check() { if [ "$2" != "$3" ]; then echo "FAIL: $1: expected '$3', got '$2'"; failed=1; fi }
has() { if ! grep -qF -- "$2" "$3"; then echo "FAIL: $1: '$2' not found"; failed=1; fi }
hasnot() { if grep -qF -- "$2" "$3"; then echo "FAIL: $1: '$2' must not be there"; failed=1; fi }
commit() { echo "$2" > "$1"; git add -A; git commit -qm "$2"; }
contains_main() { git -C "$tmp/origin.git" merge-base --is-ancestor main "$1" && echo yes || echo no; }

setup() {   # a fresh origin with main, dev, stage and a clone in $tmp/work
  cd "$tmp" || exit 1
  rm -rf origin.git seed work; : > "$GH_LOG"; : > "$GH_OPEN"; : > "$GH_PRS"; : > "$GH_FILES"
  git init -q --bare -b main origin.git
  git clone -q origin.git seed 2>/dev/null; cd seed || exit 1
  git config user.name "github-actions[bot]"; git config user.email "41898282+github-actions[bot]@users.noreply.github.com"
  commit base one; git push -q origin HEAD:main
  git push -q origin HEAD:dev HEAD:stage
}
task() {    # $1 - branch, $2 - file, $3 - text: task branch from main, merged into dev, stage and main
  git fetch -q origin; git switch -q -C "$1" origin/main; commit "$2" "$3"
  for t in dev stage main; do git switch -q -C "x-$t" "origin/$t"; git merge -q --no-ff "$1" -m "Merge $1 into $t"; git push -q origin "x-$t:$t"; git fetch -q origin; done
}
run() {
  git clone -q "$tmp/origin.git" "$tmp/work" 2>/dev/null; cd "$tmp/work" || exit 1
  git config user.name "github-actions[bot]"; git config user.email "41898282+github-actions[bot]@users.noreply.github.com"
  sh "$dir/sync-back.sh" "$@" > "$tmp/log" 2>&1; code=$?
  cd "$tmp/seed" || exit 1
}

setup; run dev stage
check "nothing to do: exit" "$code" 0; has "nothing to do" "dev: main is already in it" "$tmp/log"

setup; task t1 a.txt a; run dev stage
check "task in main: exit" "$code" 0
check "task in main: dev" "$(contains_main dev)" yes
check "task in main: stage" "$(contains_main stage)" yes
hasnot "same files: no build" "workflow run" "$GH_LOG"

# the point of the sync: two tasks, then a new branch from main has exactly one merge base with dev and stage
setup; task t1 a.txt a; run dev stage; git switch -q -C old origin/main; task t2 b.txt b; rm -rf "$tmp/work"; run dev stage
git fetch -q origin; git switch -q -C t3 origin/main; commit c.txt c
check "one merge base with dev" "$(git merge-base --all origin/dev t3 | wc -l | tr -d ' ')" 1
check "only own file in the PR into stage" "$(git diff --name-only origin/stage...t3)" c.txt

# a commit that exists only in main (release): dev and stage get it and are built
setup; task t1 a.txt a; git switch -q -C rel origin/main; commit CHANGELOG.md rel; git push -q origin rel:main; run dev stage
check "release commit: exit" "$code" 0
has "release commit: build dev" "workflow run branch.yml --ref dev" "$GH_LOG"
has "release commit: build stage" "workflow run branch.yml --ref stage" "$GH_LOG"

# fast-forward: dev has nothing of its own
setup; git switch -q -C f origin/main; commit f.txt f; git push -q origin f:main; run dev
check "fast-forward: dev equals main" "$(git -C "$tmp/origin.git" rev-parse dev)" "$(git -C "$tmp/origin.git" rev-parse main)"
has "fast-forward: build" "workflow run branch.yml --ref dev" "$GH_LOG"

# conflict in dev: an issue is opened, stage is still synced, exit 1
setup; git switch -q -C d origin/dev; commit base devside; git push -q origin d:dev
git switch -q -C m origin/main; commit base mainside; git push -q origin m:main
before=$(git -C "$tmp/origin.git" rev-parse dev); ASSIGNEE=somebody; export ASSIGNEE; run dev stage; unset ASSIGNEE
check "conflict: exit" "$code" 1
check "conflict: dev untouched" "$(git -C "$tmp/origin.git" rev-parse dev)" "$before"
check "conflict: stage synced" "$(contains_main stage)" yes
has "conflict: only issues of the CI count" '.author.login == "app/github-actions"' "$GH_LOG"
has "conflict: issue opened" "issue create --title Sync main into dev needs a person" "$GH_LOG"
hasnot "conflict: no Pull Request" "pr create" "$GH_LOG"
has "conflict: assignee" "--add-assignee somebody" "$GH_LOG"
echo 9 > "$tmp/gh.open"; : > "$GH_LOG"; rm -rf "$tmp/work"; run dev
hasnot "conflict again: no second issue" "issue create" "$GH_LOG"

# a person merged main into dev: the next sync closes the issue
git fetch -q origin; git switch -q -C fix origin/dev; git merge -q -X ours origin/main -m "Merge main into dev"; git push -q origin fix:dev
: > "$GH_LOG"; rm -rf "$tmp/work"; run dev
check "resolved: exit" "$code" 0; has "resolved: issue closed" "issue close 9" "$GH_LOG"

# somebody pushes into dev while the sync runs: the first push is rejected, the second try succeeds
setup; task t1 a.txt a
git switch -q -C other origin/dev; commit o.txt other; git push -q origin other:refs/heads/waiting
cat > "$tmp/origin.git/hooks/pre-receive" <<'HOOK'
#!/bin/sh
if [ ! -f raced ]; then : > raced; env -u GIT_QUARANTINE_PATH git update-ref refs/heads/dev refs/heads/waiting; exit 1; fi
HOOK
chmod +x "$tmp/origin.git/hooks/pre-receive"; run dev
check "race: exit" "$code" 0
check "race: main in dev" "$(contains_main dev)" yes
check "race: the other push is kept" "$(git -C "$tmp/origin.git" merge-base --is-ancestor waiting dev && echo yes || echo no)" yes

# the platform refuses a push with a new version of a workflow file: no retries, an issue
setup; task t1 a.txt a; git switch -q -C f origin/main; commit f.txt f; git push -q origin f:main
printf '#!/bin/sh
echo "refusing to allow a GitHub App to create or update workflow x without workflows permission" >&2; echo x >> tried; exit 1
' > "$tmp/origin.git/hooks/pre-receive"; chmod +x "$tmp/origin.git/hooks/pre-receive"; run dev
check "workflow refused: exit" "$code" 1; has "workflow refused: issue" "issue create" "$GH_LOG"
check "workflow refused: one try" "$(wc -l < "$tmp/origin.git/tried" | tr -d ' ')" 1

setup; git push -q origin :stage; git switch -q -C f origin/main; commit f.txt f; git push -q origin f:main; run dev stage
check "missing branch: exit" "$code" 0; has "missing branch" "stage: no such branch" "$tmp/log"
run main; check "main is refused: exit" "$code" 1
run; check "no arguments: exit" "$code" 2

# an open Pull Request that still shows a foreign file is closed and reopened; a correct one is left alone
setup; git switch -q -C f origin/main; commit only.txt only; git push -q origin f:main
git switch -q -C t8 origin/main; commit own.txt own; git push -q origin t8
echo "8 $(git rev-parse t8)" > "$GH_PRS"; printf 'own.txt
only.txt
' > "$GH_FILES"; run dev
check "stale PR: exit" "$code" 0; has "stale PR: closed" "pr close 8" "$GH_LOG"; has "stale PR: reopened" "pr reopen 8" "$GH_LOG"
: > "$GH_LOG"; echo own.txt > "$GH_FILES"; rm -rf "$tmp/work"; run dev
hasnot "correct PR: left alone" "pr close" "$GH_LOG"

# without GitHub (another platform): plain git, no gh calls
setup; unset GITHUB_REPOSITORY; git switch -q -C f origin/main; commit f.txt f; git push -q origin f:main; run dev
check "no platform: exit" "$code" 0; has "no platform: hint" "run the build and tests of dev" "$tmp/log"
check "no platform: gh not used" "$(wc -c < "$GH_LOG" | tr -d ' ')" 0

[ "$failed" -eq 0 ] && echo "sync-back-test: OK"
exit $failed
