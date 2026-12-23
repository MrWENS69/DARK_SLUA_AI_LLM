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
# Environment: GH_TOKEN (the token of the workflow), GITHUB_REF_NAME (the base branch), GITHUB_OUTPUT.
#   AUTOMERGE=true   the sync is safe to merge once CI passed: the pull request gets the label
#                    `automerge`, which sync-automerge.yml acts on
#   AUTHOR_TOKEN     optional, the token of another identity than the workflow's (the sync app of
#                    the repository): the pull request is opened under that identity, so that the
#                    workflow's own can approve it, which nobody can do for a pull request of
#                    their own. Without it the pull request waits for a maintainer.
#   CI_START_WAIT    seconds left to GitHub to start CI on such a pull request (default 30)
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

# One sync, one pull request. An open one that conflicts with the base branch (another sync was
# merged first) and still holds the bot's single commit is proposed again from the current base;
# any other one, open, merged or closed by a maintainer, is left as it is.
refresh=""
existing=$(gh pr list --head "$branch" --state all --limit 1 --json number,state,mergeable,commits \
  --jq '.[0] | select(. != null) | "\(.number) \(.state) \(.mergeable) \(.commits | length)"')
if [ -n "$existing" ]; then
  number=$(echo "$existing" | cut -d' ' -f1)
  if [ "$(echo "$existing" | cut -d' ' -f2-)" = "OPEN CONFLICTING 1" ]; then
    refresh="$number"
    echo "#$refresh conflicts with $base: proposed again from the current $base"
  else
    echo "a pull request for $branch exists (#$number): nothing to do"
    exit 0
  fi
fi
olds=$(gh pr list --base "$base" --state open --limit 30 --json number,headRefName,isCrossRepository,commits \
  --jq ".[] | select(.isCrossRepository == false and (.headRefName | startswith(\"$prefix/\")) and .headRefName != \"$branch\" and (.commits | length) == 1) | .number")

git config user.name "github-actions[bot]"
git config user.email "41898282+github-actions[bot]@users.noreply.github.com"
git checkout -b "$branch"
git add -- "$@"
if git diff --cached --quiet; then
  echo "nothing to commit"
  exit 0
fi
git commit -m "$title"
if [ -n "$refresh" ]; then
  git push --force origin "$branch"
  gh pr edit "$refresh" --title "$title" --body-file "$body"
  url=$(gh pr view "$refresh" --json url --jq .url)
  gh workflow run ci.yml --ref "$branch" || echo "::warning::could not dispatch ci.yml on $branch, run it by hand"
else
  git push origin --delete "$branch" 2>/dev/null || true   # a branch left by a run that failed before its pull request
  git push origin "$branch"
  if [ -n "$AUTHOR_TOKEN" ]; then
    url=$(GH_TOKEN="$AUTHOR_TOKEN" gh pr create --base "$base" --head "$branch" --title "$title" --body-file "$body")
    # A pull request of another identity starts CI by itself. Should GitHub hold that run back, as
    # it does for a pull request of the workflow's own token, CI is started on the branch: a sync
    # never waits for somebody to press a button.
    sleep "${CI_START_WAIT:-30}"
    running=$(gh run list --workflow ci.yml --commit "$(git rev-parse HEAD)" --limit 10 --json status,conclusion \
      --jq '[.[] | select(.status != "completed" or .conclusion == "success" or .conclusion == "failure")] | length') || running=0
    if [ "$running" = 0 ]; then
      gh workflow run ci.yml --ref "$branch" || echo "::warning::could not dispatch ci.yml on $branch, run it by hand"
    fi
  else
    echo "::warning::the pull request is opened by the workflow itself, which cannot approve it: it waits for a maintainer"
    url=$(gh pr create --base "$base" --head "$branch" --title "$title" --body-file "$body")
    gh workflow run ci.yml --ref "$branch" || echo "::warning::could not dispatch ci.yml on $branch, run it by hand"
  fi
fi
echo "proposed in $url"
if [ -n "$GITHUB_OUTPUT" ]; then
  echo "url=$url" >> "$GITHUB_OUTPUT"
fi
if [ "$AUTOMERGE" = true ]; then
  gh label create automerge --color 0e8a16 --description "An automatic sync that is safe to merge once CI passed" 2>/dev/null || true
  gh pr edit "$url" --add-label automerge || echo "::warning::could not label $url, it will wait for a maintainer"
fi
for old in $olds; do
  gh pr close "$old" --delete-branch --comment "Superseded by $url." ||
    echo "::warning::could not close #$old or delete its branch, check it by hand"
done
# a pull request of this kind that a maintainer closed leaves its branch behind: remove those
for stale in $(gh pr list --base "$base" --state closed --limit 30 --json headRefName,isCrossRepository \
  --jq ".[] | select(.isCrossRepository == false and (.headRefName | startswith(\"$prefix/\")) and .headRefName != \"$branch\") | .headRefName"); do
  if echo "$stale" | grep -Eq "^$prefix/[0-9a-z.-]{4,40}\$" && git ls-remote --exit-code --heads origin "$stale" >/dev/null 2>&1; then
    git push origin --delete "$stale" || echo "::warning::could not delete the branch $stale"
  fi
done
