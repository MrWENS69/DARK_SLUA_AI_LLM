#!/bin/sh
# Starts again the release that stopped only because GitHub had no machine for one of its builds.
#
#   sh .github/retry-release.sh
#
# Called by retry-release.yml when a release run ends, and every hour. A release publishes nothing
# until its five binaries are built and tested, and the macOS runners of GitHub are often missing
# for hours: the build then ends with "The job was not acquired by Runner", and the tag stays
# without its release. The jobs that did not run are started again, the others are kept.
#
# A run with one job that failed for another reason is a real failure: it is named and left alone.
#
# Environment: GH_TOKEN, GH_REPO (owner/name), SINCE (the runs created before that date are over),
# MOST (attempts of one run before giving up, 45 by default: GitHub refuses the 51st).
set -e
since="${SINCE:?the date from which the runs are looked at}"
most="${MOST:-45}"
runs=$(gh api "repos/$GH_REPO/actions/workflows/release.yml/runs?status=completed&created=>=$since&per_page=50" \
  --jq '.workflow_runs[] | select(.conclusion == "failure" or .conclusion == "cancelled") | "\(.id) \(.run_attempt)"')
if [ -z "$runs" ]; then
  echo "no release stopped since $since"
  exit 0
fi
echo "$runs" | while read -r run attempt; do
  jobs=$(gh api "repos/$GH_REPO/actions/runs/$run/jobs?per_page=100" \
    --jq '.jobs[] | select(.conclusion == "failure" or .conclusion == "cancelled" or .conclusion == "timed_out") | "\(.id) \(.name)"')
  missing=""
  real=""
  while read -r job name; do
    if [ -z "$job" ]; then
      continue
    fi
    if gh api "repos/$GH_REPO/check-runs/$job/annotations" --jq '.[].message' | grep -q "not acquired by Runner"; then
      missing="$missing $name,"
    else
      real="$real $name,"
    fi
  done <<JOBS
$jobs
JOBS
  if [ -n "$real" ]; then
    echo "::warning::release run $run failed, and not for lack of a machine:${real%,}"
  elif [ -z "$missing" ]; then
    echo "run $run: no job to start again"
  elif [ "$attempt" -ge "$most" ]; then
    echo "::error::release run $run found no machine in $attempt attempts:${missing%,}"
  else
    gh api -X POST "repos/$GH_REPO/actions/runs/$run/rerun-failed-jobs" >/dev/null
    echo "release run $run started again, attempt $((attempt + 1)):${missing%,}"
  fi
done
