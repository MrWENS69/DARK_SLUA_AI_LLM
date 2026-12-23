#!/bin/sh
# Removes the branches whose pull request is over: merged, or closed without a merge.
#
#   sh .github/prune-branches.sh [--dry-run]
#
# The rule of the repository is one issue, one branch, one pull request, and the branch goes when
# the pull request does. GitHub deletes the branch of a pull request when it is merged; this
# script enforces the rest: a pull request closed without a merge, or one merged before that
# setting was on. A branch is removed only when all of this holds:
#   - it is not the default branch and not a protected one;
#   - no open pull request has it as its head;
#   - a pull request of this repository had it as its head, and the newest one is merged or closed;
#   - its tip is still the commit that pull request ended on: nobody pushed to it since.
# Anything else is somebody's work in progress and is left alone. A branch removed here can be
# restored from the page of its pull request.
#
# Environment: GH_TOKEN (the token gh uses), GITHUB_REPOSITORY, DEFAULT_BRANCH (default: main).
set -e
dry=""
if [ "$1" = --dry-run ]; then
  dry=1
fi
default="${DEFAULT_BRANCH:-main}"

git ls-remote --heads origin | while read -r tip ref; do
  branch="${ref#refs/heads/}"
  if [ "$branch" = "$default" ]; then
    continue
  fi
  if ! echo "$branch" | grep -Eq '^[A-Za-z0-9][A-Za-z0-9._/-]*$'; then
    echo "kept $branch: an unusual name, left to a person"
    continue
  fi
  if [ "$(gh api "repos/$GITHUB_REPOSITORY/branches/$branch" --jq .protected)" != false ]; then
    echo "kept $branch: protected"
    continue
  fi
  # the newest pull request of this repository that had the branch as its head
  last=$(gh pr list --head "$branch" --state all --limit 30 --json number,state,headRefOid,isCrossRepository \
    --jq '[.[] | select(.isCrossRepository == false)] | if length == 0 then "NONE" elif any(.state == "OPEN") then "OPEN" else (sort_by(.number) | last | "\(.state) \(.headRefOid) \(.number)") end')
  case "$last" in
    NONE) echo "kept $branch: no pull request yet" ;;
    OPEN) echo "kept $branch: its pull request is open" ;;
    "MERGED $tip "* | "CLOSED $tip "*)
      number="${last##* }"
      if [ -n "$dry" ]; then
        echo "would remove $branch: #$number is ${last%% *}"
      elif git push origin --delete "$branch"; then
        echo "removed $branch: #$number is ${last%% *}"
      else
        echo "::warning::could not remove $branch"
      fi ;;
    MERGED\ * | CLOSED\ *) echo "kept $branch: commits were pushed after #${last##* } ended" ;;
    *) echo "kept $branch: unexpected answer about its pull requests" ;;
  esac
done
