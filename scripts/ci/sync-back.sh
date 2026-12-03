#!/bin/sh
# Sync: keeps the rule "dev and stage always contain main" (section 2 of GIT STRATEGY). While it holds, a task branch
# created from main shows only its own files in a Pull Request into dev or stage.
# Usage (a clone with a remote `origin`, git 2.38 or newer): sh scripts/ci/sync-back.sh dev stage   (or one of them)
# For each branch: nothing if main is already in it; otherwise main is merged into it and pushed. Nothing is checked out.
# On GitHub (gh, GH_TOKEN, GITHUB_REPOSITORY): if the merge changed files, the build of that branch is started;
# on a conflict an issue is opened (ASSIGNEE - optional) and closed by the next successful sync. Exit 1 if any branch was not synced.
failed=0
tries=3
github() { [ -n "${GITHUB_REPOSITORY:-}" ] && command -v gh >/dev/null 2>&1; }
say() { echo "sync-back: $*"; [ -z "${GITHUB_STEP_SUMMARY:-}" ] || echo "- $*" >> "$GITHUB_STEP_SUMMARY"; }
err() { say "$*" >&2; [ -z "${GITHUB_ACTIONS:-}" ] || echo "::error::sync-back: $*"; failed=1; }

issue_title() { echo "Sync main into $1 needs a person"; }
open_issue() {   # the number of the open issue of branch $1 (only one opened by the CI itself), or nothing
  # "app/github-actions" is how `gh --json author` names the CI bot; `gh issue list --author` does not find it
  gh issue list --state open --limit 100 --json number,title,author \
    --jq "map(select(.author.login == \"app/github-actions\" and .title == \"$(issue_title "$1")\")) | .[0].number // empty"
}

conflict() {  # $1 - the branch, $2 - why. An issue, not a Pull Request: "Resolve conflicts" on a PR main -> dev would merge dev INTO main.
  err "main cannot be merged into $1 automatically: $2. A person or an agent merges it (section 2 of GIT STRATEGY)."
  github || return 0
  number=$(open_issue "$1") || return 0
  if [ -n "$number" ]; then say "$1: the issue #$number is already open"; return 0; fi
  url=$(gh issue create --title "$(issue_title "$1")" --body "main cannot be merged into $1 automatically: $2.
A person, on the computer:  git switch $1; git pull --ff-only; git merge origin/main -m \"Merge main into $1\"  (resolve, build, test), git push.
An AI agent: the branch chore/Sync-main-into-$1-vX.Y.Z and a Pull Request into $1 (section 2 of GIT STRATEGY).
Never open a Pull Request from main for this: resolving the conflict on the web page would put $1 into main.
This issue is closed by the next successful sync.") || { err "$1: could not open the issue"; return 0; }
  say "$1: opened $url"
  [ -z "${ASSIGNEE:-}" ] || gh issue edit "$url" --add-assignee "$ASSIGNEE" >/dev/null 2>&1 || say "could not assign $ASSIGNEE"
}

done_issue() {  # $1 - the branch holds main: close its open issue, if any
  github || return 0
  number=$(open_issue "$1" 2>/dev/null) || return 0
  [ -z "$number" ] || gh issue close "$number" --comment "main is in $1 now." >/dev/null 2>&1 || say "could not close the issue #$number"
}

start_build() {  # $1 - the branch
  if github; then
    if gh workflow run branch.yml --ref "$1"; then say "$1: files changed, its build is started"; else err "$1: synced, but its build was not started. Start it: gh workflow run branch.yml --ref $1"; fi
  else
    say "$1: files changed - run the build and tests of $1"
  fi
}

# GitHub does not recompute the diff of an open Pull Request when only its target branch gets main: a PR opened
# before the sync keeps showing foreign files. Close and reopen makes GitHub compute it again (with the CI token no
# workflow starts, the checks of the commit stay). Only for a PR that really shows a file git does not.
refresh_prs() {  # $1 - the branch
  github || return 0
  git fetch -q --prune origin || return 0
  prs=$(gh pr list --base "$1" --state open --limit 50 --json number,headRefOid,isCrossRepository \
    --jq '.[] | select(.isCrossRepository == false) | "\(.number) \(.headRefOid)"') || return 0
  while read -r number sha; do
    [ -n "$number" ] && git cat-file -e "$sha^{commit}" 2>/dev/null || continue
    [ "$(git merge-base --all "origin/$1" "$sha" | wc -l | tr -d ' ')" = 1 ] || continue   # several: a refresh cannot help
    real=$(git -c core.quotepath=false diff --no-renames --name-only "origin/$1...$sha")
    shown=$(gh api --paginate "repos/$GITHUB_REPOSITORY/pulls/$number/files" --jq '.[].filename') || continue
    [ -n "$shown" ] || continue
    printf '%s\n' "$shown" | grep -qvxF -e "$real" || continue
    gh pr close "$number" >/dev/null 2>&1 || { say "PR #$number shows an old diff and could not be refreshed: close and reopen it"; continue; }
    # the comment comes after the close (never a false one) and before the reopen (it is there if the reopen is lost)
    gh pr comment "$number" --body "main is now in $1; the CI closes and reopens this PR so that its diff shows only its own files. If it stays closed, or has no checks, close and reopen it by hand." >/dev/null 2>&1
    if gh pr reopen "$number" >/dev/null 2>&1; then
      say "PR #$number: its diff was out of date and is refreshed (closed and reopened)"
    else
      err "PR #$number was closed to refresh its diff and could NOT be reopened: reopen it by hand"
    fi
  done <<PRS
$prs
PRS
}

sync_one() {  # $1 - the branch
  i=1
  while :; do
    git fetch -q --prune origin || { err "git fetch failed"; return; }
    main=$(git rev-parse -q --verify refs/remotes/origin/main) || { err "no branch origin/main"; return; }
    old=$(git rev-parse -q --verify "refs/remotes/origin/$1") || { say "$1: no such branch, skipped"; return; }
    if git merge-base --is-ancestor "$main" "$old"; then say "$1: main is already in it"; done_issue "$1"; return; fi
    if git merge-base --is-ancestor "$old" "$main"; then
      new=$main                                   # fast-forward
    else
      out=$(git merge-tree --write-tree "$old" "$main"); code=$?
      if [ "$code" = 1 ]; then conflict "$1" "there is a merge conflict"; return; fi
      [ "$code" = 0 ] || { err "$1: git merge-tree failed (git 2.38 or newer is needed)"; return; }
      new=$(git commit-tree "$(printf '%s\n' "$out" | head -n 1)" -p "$old" -p "$main" -m "Merge main into $1") || { err "$1: cannot create the merge commit"; return; }
    fi
    if pushed=$(git push -q origin "$new:refs/heads/$1" 2>&1); then
      say "$1: main merged in"
      done_issue "$1"
      [ "$(git rev-parse "$new^{tree}")" = "$(git rev-parse "$old^{tree}")" ] || start_build "$1"
      return
    fi
    printf '%s\n' "$pushed" >&2
    case "$pushed" in                            # the CI token may not push a workflow file that is new in this repository
      *'refusing to allow a GitHub App to create or update workflow'*) conflict "$1" "both $1 and main changed a workflow file and the CI token may not push the merged result"; return ;;
    esac
    if [ "$i" -ge "$tries" ]; then err "$1: push failed $tries times (see the message of git above)"; return; fi
    i=$((i + 1)); sleep "${SYNC_PAUSE:-5}"        # somebody pushed meanwhile: fetch and merge again
  done
}

[ "$#" -gt 0 ] || { echo "sync-back: give the branches, for example: dev stage" >&2; exit 2; }
for branch in "$@"; do
  case "$branch" in dev|stage) sync_one "$branch"; refresh_prs "$branch" ;; *) err "only dev and stage can be synced, not '$branch'" ;; esac
done
exit $failed
