#!/usr/bin/env bash
# Push everything that exists in GitLab (all branches + tags) back to the
# GitHub mirror. Runs only on the default branch or from scheduled pipelines.
#
# Divergence handling (user works on GitHub in parallel):
#   - GitHub ahead of GitLab        -> adopt GitHub state locally (nothing to push)
#   - GitLab ahead of GitHub        -> normal push
#   - truly diverged                -> merge GitHub side into the GitLab branch,
#                                      push the merge to GitLab, then to GitHub
#   - merge conflict                -> skip branch with WARNING (never force)
set -uo pipefail

: "${GITHUB_TOKEN:?group CI variable GITHUB_TOKEN missing}"
: "${GITHUB_OWNER:-Andreyovs}"
REMOTE="${GITHUB_REMOTE_URL:-https://x-access-token:${GITHUB_TOKEN}@github.com/${GITHUB_OWNER}/${CI_PROJECT_NAME}.git}"

git config user.name "GitLab CI Mirror"
git config user.email "ci@faex2.local"

echo "=== sync GitLab -> GitHub (${GITHUB_OWNER}/${CI_PROJECT_NAME}) ==="

# Make sure ALL branches are fetched (runner only fetches the active ref by default)
git fetch origin --prune '+refs/heads/*:refs/mirror/*' 2>&1 | sed 's/^/  fetch: /' || true
git fetch origin --prune '+refs/tags/*:refs/tags/*' 2>&1 | sed 's/^/  fetch: /' || true

count=0
skipped=0
for ref in $(git for-each-ref --format='%(refname)' refs/mirror/); do
  branch="${ref#refs/mirror/}"
  echo "pushing branch: $branch"

  if git push "$REMOTE" "${ref}:refs/heads/${branch}" 2>&1 | sed 's/^/  push: /'; then
    count=$((count+1)); continue
  fi

  # Push failed: is the branch (and repo) still there on GitHub?
  if ! git ls-remote --exit-code "$REMOTE" "refs/heads/${branch}" >/dev/null 2>&1; then
    echo "WARNING: branch $branch not found on GitHub (repo deleted or branch gone) - skipped"
    skipped=$((skipped+1)); continue
  fi

  # Fetch the GitHub side of this branch
  ghref="refs/gh/${branch}"
  git fetch "$REMOTE" "refs/heads/${branch}:${ghref}" 2>&1 | sed 's/^/  fetch-gh: /' || { skipped=$((skipped+1)); continue; }

  if git merge-base --is-ancestor "$ghref" "$ref" 2>/dev/null; then
    # GitHub is behind GitLab: push with force-with-lease (GitHub side has no
    # unique work, so this cannot destroy anything).
    if git push "$REMOTE" "${ref}:refs/heads/${branch}" --force-with-lease 2>&1 | sed 's/^/  push(fwl): /'; then
      count=$((count+1))
    else
      echo "WARNING: force-with-lease push failed for $branch - skipped"
      skipped=$((skipped+1))
    fi
    continue
  fi

  if git merge-base --is-ancestor "$ref" "$ghref" 2>/dev/null; then
    # GitHub is ahead (fresh work pushed directly to GitHub): adopt it locally.
    # The next mirror resync (migrate.sh) will bring it into GitLab proper.
    git update-ref "$ref" "$ghref"
    echo "  branch $branch: GitHub is ahead - local mirror ref updated (awaiting GitHub->GitLab resync)"
    count=$((count+1))
    continue
  fi

  # True divergence: merge the GitHub side into the GitLab branch.
  echo "  branch $branch: diverged - merging GitHub side into GitLab branch"
  wt=$(mktemp -d /tmp/syncwt.XXXXXX)
  if git worktree add --detach "$wt" "$ref" >/dev/null 2>&1; then
    git -C "$wt" config user.name "GitLab CI Mirror"
    git -C "$wt" config user.email "ci@faex2.local"
    if git -C "$wt" merge "$ghref" -m "merge: adopt GitHub changes into ${branch} (auto-sync)" 2>&1 | sed 's/^/  merge: /'; then
      git -C "$wt" push origin "HEAD:refs/heads/${branch}" 2>&1 | sed 's/^/  push-gl: /' || true
      git -C "$wt" push "$REMOTE" "HEAD:refs/heads/${branch}" 2>&1 | sed 's/^/  push: /' && count=$((count+1))
    else
      git -C "$wt" merge --abort 2>/dev/null || true
      echo "WARNING: branch $branch has a merge conflict - needs manual resolution"
      skipped=$((skipped+1))
    fi
    git worktree remove --force "$wt" 2>/dev/null || true
  else
    echo "WARNING: could not create merge worktree for $branch - skipped"
    skipped=$((skipped+1))
  fi
done

if git push "$REMOTE" --tags 2>&1 | sed 's/^/  tags: /'; then
  echo "tags: OK"
else
  echo "WARNING: some tags not pushed"
fi

echo "=== synced $count branches (+ tags), skipped $skipped ==="
[ "$skipped" -eq 0 ] || true
