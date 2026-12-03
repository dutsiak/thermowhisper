#!/bin/sh
# Was exactly this code already built and tested? A successful build uploads the artifact build-<git tree id>;
# the tree id covers every file (code, workflows, scripts, global.json), so the same id means the same input.
# $1 - the tree id (git rev-parse 'HEAD^{tree}'). Run in a clone with full history, the code to build checked out.
# Needs gh, GH_TOKEN (actions: read) and GITHUB_REPOSITORY.
# Prints run=<id of the run that built it> or run= (build it). FORCE_BUILD=true - always run=.
# A run is trusted only if it is of this repository (not a fork), of pr.yml or branch.yml, and its head commit is
# part of the history of the checked-out code (so another branch cannot offer a build for code it is not part of).
# Any problem means "build it".
case "$1" in ''|*[!0-9a-f]*) echo "find-build: bad tree id" >&2; exit 2 ;; esac
none() { echo "find-build: $1" >&2; echo "run="; exit 0; }
[ "${FORCE_BUILD:-}" != true ] || none "a new build is requested"
list=$(gh api "repos/$GITHUB_REPOSITORY/actions/artifacts?name=build-$1&per_page=30" \
  --jq '.artifacts[] | "\(.workflow_run.id) \(.expired) \(.workflow_run.repository_id) \(.workflow_run.head_repository_id) \(.workflow_run.head_sha)"') \
  || none "cannot list the artifacts"
while read -r run expired repo head sha; do
  [ -n "$run" ] && [ "$expired" = false ] && [ "$repo" = "$head" ] || continue
  git merge-base --is-ancestor "$sha" HEAD 2>/dev/null || continue
  path=$(gh api "repos/$GITHUB_REPOSITORY/actions/runs/$run" --jq .path) || continue
  case "${path%%@*}" in
    .github/workflows/pr.yml|.github/workflows/branch.yml)
      echo "find-build: this code was already built and tested in run $run" >&2; echo "run=$run"; exit 0 ;;
  esac
done <<LIST
$list
LIST
none "no earlier build of this code"
