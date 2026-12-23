#!/bin/sh
# Decides whether the pull request of an automatic sync is merged, and merges it.
#
#   sh .github/sync-automerge.sh BRANCH SHA
#
# Called by sync-automerge.yml when CI passed on BRANCH at the commit SHA. The pull request is
# approved and merged only when all of this holds; anything else is left to a maintainer, and the
# script says why:
#   - BRANCH is a sync branch (definitions/, engine/, corpus/) of this repository, not of a fork;
#   - the pull request was opened by a GitHub App that is not the workflow's own identity: the
#     sync app. One opened by a person is never merged here, whatever its branch and its labels;
#   - it carries the label automerge, which a sync puts on what is safe;
#   - it is one commit, the one CI ran on;
#   - it only changes what a sync writes: definitions/, engine/VERSION.txt, tests/corpus/,
#     examples/ and the two generated tables of codes. A pull request that touches code, a workflow, a tool or a test
#     is never merged here.
#
# Environment: GH_TOKEN (the token of the workflow), GH_REPO (owner/name), BASE (the default branch).
# "Left to a maintainer" is not a failure: the exit status is 0 unless the script is misused.
set -e
if [ "$#" -ne 2 ]; then
  echo "usage: sh .github/sync-automerge.sh BRANCH SHA" >&2
  exit 2
fi
branch="$1"
sha="$2"
base="${BASE:-main}"
left() {
  echo "left to a maintainer: $1"
  exit 0
}

case "$branch" in
  definitions/* | engine/* | corpus/*) ;;
  *) left "$branch is not the branch of a sync" ;;
esac
number=$(gh pr list --head "$branch" --base "$base" --state open --limit 1 --json number --jq '.[0].number // empty')
if [ -z "$number" ]; then
  echo "no open pull request for $branch"
  exit 0
fi
# fork, head commit, number of commits, labelled automerge, author
facts=$(gh pr view "$number" --json isCrossRepository,headRefOid,commits,labels,author \
  --jq '"\(.isCrossRepository) \(.headRefOid) \(.commits | length) \([.labels[].name] | index("automerge") != null) \(.author.login)"')
set -- $facts
if [ "$#" -ne 5 ]; then
  left "#$number: unexpected answer about the pull request"
fi
if [ "$1" != false ]; then
  left "#$number comes from a fork"
fi
if [ "$2" != "$sha" ] || [ "$3" != 1 ]; then
  left "#$number is not the single commit CI ran on"
fi
if [ "$4" != true ]; then
  left "#$number is not labelled automerge"
fi
case "$5" in
  app/github-actions | github-actions | "github-actions[bot]")
    left "#$number was opened by the workflow's own identity, which cannot approve it. With the sync app configured (SYNC_APP_ID, SYNC_APP_PRIVATE_KEY) the syncs open theirs as the app" ;;
  app/*) ;;
  *) left "#$number was opened by $5, not by the sync app" ;;
esac

# every file it changes, page by page: a sync can rewrite hundreds of reports
page=1
while [ "$page" -le 30 ]; do
  files=$(gh api "repos/$GH_REPO/pulls/$number/files?per_page=100&page=$page" --jq '.[].filename')
  if [ -z "$files" ]; then
    break
  fi
  outside=$(printf '%s\n' "$files" | grep -v -E '^(definitions/|tests/corpus/|examples/|engine/VERSION\.txt$|skills/slua-dev/references/error-codes\.md$|wiki/Diagnostic-codes\.md$)' | head -n 1 || true)
  if [ -n "$outside" ]; then
    left "#$number changes $outside, which no sync writes"
  fi
  page=$((page + 1))
done
if [ "$page" -eq 1 ]; then
  left "#$number: the list of its files could not be read"
fi
if [ "$page" -gt 30 ]; then
  left "#$number changes too many files to be checked"
fi

if ! gh pr review "$number" --approve --body "Automatic sync: built and tested before it was opened, and CI passed on $sha."; then
  left "#$number could not be approved"
fi
if ! gh pr merge "$number" --rebase; then
  # the usual reason: another pull request was merged first, and the branch must be up to date
  if gh pr update-branch "$number" --rebase && [ "$(gh pr view "$number" --json headRefOid --jq .headRefOid)" != "$sha" ]; then
    gh workflow run ci.yml --ref "$branch"
    echo "#$number was behind $base: brought up to date, CI runs again on it and this script after it"
    exit 0
  fi
  left "#$number could not be merged"
fi
echo "merged #$number"
# a merge made with the token of a workflow starts no workflow: start what a push to the default branch starts
for workflow in release.yml ci.yml macos.yml wiki.yml prune-branches.yml; do
  gh workflow run "$workflow" --ref "$base" || echo "::warning::could not start $workflow on $base"
done
