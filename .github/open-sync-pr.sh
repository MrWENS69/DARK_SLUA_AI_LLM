#!/bin/sh
# Opens the pull request of an automatic sync, from the changes present in the working tree.
#
#   sh .github/open-sync-pr.sh PREFIX ID TITLE BODY_FILE PATH...
#
# The branch is PREFIX/ID (definitions/1a2b3c4d5e6f): one sync, one branch, so a sync that already
# has a pull request, open or closed, is not proposed twice. Each sync is a full regeneration, so
# the new pull request supersedes the older open ones of the same PREFIX, which are closed; only a
# branch that still holds the bot's single commit is closed, one somebody pushed a fix on is left
# alone. The PATHs are what is committed.
#
# Environment: GH_TOKEN (the token gh uses), GITHUB_REF_NAME (the base branch), GITHUB_OUTPUT.
# A pull request opened with the token of a workflow starts no workflow by itself: CI is dispatched
# on the branch.
set -e
if [ "$#" -lt 5 ]; then
  echo "usage: sh .github/open-sync-pr.sh PREFIX ID TITLE BODY_FILE PATH..." >&2
  exit 2
fi
prefix="$1"
id="$2"
title="$3"
body="$4"
shift 4
if ! echo "$prefix/$id" | grep -Eq '^[a-z]+/[0-9a-z.-]{4,40}$'; then
  echo "::error::unexpected branch name $prefix/$id"
  exit 1
fi
branch="$prefix/$id"
base="${GITHUB_REF_NAME:-main}"

if [ -n "$(gh pr list --head "$branch" --state all --json number --jq '.[].number')" ]; then
  echo "a pull request for $branch is open or was closed: nothing to do"
  exit 0
fi
olds=$(gh pr list --base "$base" --state open --limit 30 --json number,headRefName,isCrossRepository,commits \
  --jq ".[] | select(.isCrossRepository == false and (.headRefName | startswith(\"$prefix/\")) and (.commits | length) == 1) | .number")

git push origin --delete "$branch" 2>/dev/null || true   # a branch left by a run that failed before its pull request
git config user.name "github-actions[bot]"
git config user.email "41898282+github-actions[bot]@users.noreply.github.com"
git checkout -b "$branch"
git add -- "$@"
if git diff --cached --quiet; then
  echo "nothing to commit"
  exit 0
fi
git commit -m "$title"
git push origin "$branch"
url=$(gh pr create --base "$base" --head "$branch" --title "$title" --body-file "$body")
echo "opened $url"
if [ -n "$GITHUB_OUTPUT" ]; then
  echo "url=$url" >> "$GITHUB_OUTPUT"
fi
gh workflow run ci.yml --ref "$branch" || echo "::warning::could not dispatch ci.yml on $branch, run it by hand"
for old in $olds; do
  gh pr close "$old" --delete-branch --comment "Superseded by $url." ||
    echo "::warning::could not close #$old or delete its branch, check it by hand"
done
