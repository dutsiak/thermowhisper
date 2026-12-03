#!/bin/sh
# Noise: the diff of a Pull Request into dev or stage may show files of other tasks (section 2 of GIT STRATEGY).
# Only a warning, never a failure: the merge itself is not affected by it.
# $1 - the target branch (for example origin/dev), $2 - the head of the Pull Request (commit or branch).
# With origin/main present the remote main is used, without it the local one.
if git rev-parse --verify -q origin/main >/dev/null; then main=origin/main; else main=main; fi
git rev-parse --verify -q "$1^{commit}" >/dev/null && git rev-parse --verify -q "$2^{commit}" >/dev/null \
  || { echo "check-noise: $1 or $2 not found" >&2; exit 2; }
warn() { echo "check-noise: $1"; [ -z "${GITHUB_ACTIONS:-}" ] || echo "::warning title=The diff may show files of other tasks::$1"; }
clean=yes
for base in $(git merge-base --all "$2" "$main"); do
  if ! git merge-base --is-ancestor "$base" "$1"; then
    warn "this branch has commits of main that ${1#origin/} does not have yet: the sync of main into ${1#origin/} is still running or has failed (see the last run of the branch main)."
    clean=no; break
  fi
done
if [ "$clean" = yes ] && [ "$(git merge-base --all "$1" "$2" | wc -l | tr -d ' ')" -ge 2 ]; then
  warn "there are several common commits with ${1#origin/} (usually: main was merged into this branch after the branch was already merged there). Read the commit list; the merge itself is correct."
  clean=no
fi
[ "$clean" = no ] || echo "check-noise: clean"
