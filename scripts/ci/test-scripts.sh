#!/bin/sh
# Tests of the CI scripts (shell only, seconds). CI runs them on Linux; scripts/ci/lint.ps1 runs them locally.
# The changelog test needs git-cliff or npx.
cd "$(dirname "$0")/.." || exit 1
failed=0
for t in ci/*-test.sh release/test-changelog.sh; do
  sh "$t" || { echo "FAILED: scripts/$t"; failed=1; }
done
exit $failed
