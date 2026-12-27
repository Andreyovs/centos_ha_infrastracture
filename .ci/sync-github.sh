#!/usr/bin/env bash
# Push everything that exists in GitLab (all branches + tags) back to the
# GitHub mirror. Runs only on the default branch or from scheduled pipelines.
set -uo pipefail

: "${GITHUB_TOKEN:?group CI variable GITHUB_TOKEN missing}"
: "${GITHUB_OWNER:-Andreyovs}"
REMOTE="https://x-access-token:${GITHUB_TOKEN}@github.com/${GITHUB_OWNER}/${CI_PROJECT_NAME}.git"

echo "=== sync GitLab -> GitHub (${GITHUB_OWNER}/${CI_PROJECT_NAME}) ==="

# Make sure ALL branches are fetched (runner only fetches the active ref by default)
git fetch origin --prune '+refs/heads/*:refs/mirror/*' 2>&1 | sed 's/^/  fetch: /' || true
git fetch origin --prune '+refs/tags/*:refs/tags/*' 2>&1 | sed 's/^/  fetch: /' || true

count=0
for ref in $(git for-each-ref --format='%(refname)' refs/mirror/); do
  branch="${ref#refs/mirror/}"
  echo "pushing branch: $branch"
  if git push "$REMOTE" "${ref}:refs/heads/${branch}" 2>&1 | sed 's/^/  push: /'; then
    count=$((count+1))
  else
    echo "WARNING: branch $branch not pushed (diverged or gone on GitHub)"
  fi
done

if git push "$REMOTE" --tags 2>&1 | sed 's/^/  tags: /'; then
  echo "tags: OK"
else
  echo "WARNING: some tags not pushed"
fi

echo "=== synced $count branches + tags to GitHub ==="
