#!/bin/sh
# Starts again the release that stopped only because GitHub had no machine for one of its builds.
#
#   sh .github/retry-release.sh
#
# Called by retry-release.yml when a release run ends, and every hour. The macOS runners of GitHub
# are often missing for hours: the build then ends with "The job was not acquired by Runner", and
# the release stays without that binary. The jobs that did not run are started again, the others are
# kept.
#
# A job that failed for another reason is a real failure, such as a test that does not pass on one
# platform: the release is out without it. It is not started again, and an issue says so, once. The
# platforms are independent, so the ones that found no machine are started again all the same, one
# at a time: GitHub starts either every job that failed, or one.
# A run that somebody cancelled is over: GitHub ends one that found no machine as a failure.
#
# Environment: GH_TOKEN, GH_REPO (owner/name), SINCE (the runs created before that date are over),
# MOST (attempts of one run before giving up, 45 by default: GitHub refuses the 51st).
set -e
since="${SINCE:?the date from which the runs are looked at}"
most="${MOST:-45}"
runs=$(gh api "repos/$GH_REPO/actions/workflows/release.yml/runs?status=completed&created=>=$since&per_page=50" \
  --jq '.workflow_runs[] | select(.conclusion == "failure") | "\(.id) \(.run_attempt)"')
if [ -z "$runs" ]; then
  echo "no release stopped since $since"
  exit 0
fi
echo "$runs" | while read -r run attempt; do
  jobs=$(gh api "repos/$GH_REPO/actions/runs/$run/jobs?per_page=100" \
    --jq '.jobs[] | select(.conclusion == "failure" or .conclusion == "cancelled" or .conclusion == "timed_out") | "\(.id) \(.name)"')
  missing=""
  waiting=""
  real=""
  while read -r job name; do
    if [ -z "$job" ]; then
      continue
    fi
    if gh api "repos/$GH_REPO/check-runs/$job/annotations" --jq '.[].message' | grep -q "not acquired by Runner"; then
      missing="$missing $name,"
      waiting="$waiting $job"
    else
      real="$real $name,"
    fi
  done <<JOBS
$jobs
JOBS
  if [ -n "$real" ]; then
    echo "::warning::release run $run failed, and not for lack of a machine:${real%,}"
    title="Release run $run failed:${real%,}"
    if ! gh api "repos/$GH_REPO/issues?state=all&per_page=100" --jq '.[].title' | grep -qF "Release run $run failed:"; then
      gh api "repos/$GH_REPO/issues" -f title="$title" -f body="What did not come out is named in the title; the other platforms are published all the same, and the notes of the release say which ones are missing.

The logs: https://github.com/$GH_REPO/actions/runs/$run

When the cause was a passing one, start the failed jobs of that run again. Otherwise fix it and release the next version." > /dev/null
      echo "an issue was opened"
    fi
  fi
  if [ -z "$missing" ]; then
    echo "run $run: no job to start again"
  elif [ "$attempt" -ge "$most" ]; then
    echo "::error::release run $run found no machine in $attempt attempts:${missing%,}"
  elif [ -n "$real" ]; then
    # one after the other, so that a platform that never finds a machine does not keep the next one out
    set -- $waiting
    shift $((attempt % $#))
    gh api -X POST "repos/$GH_REPO/actions/jobs/$1/rerun" >/dev/null
    echo "release run $run: job $1 started again, attempt $((attempt + 1))"
  else
    gh api -X POST "repos/$GH_REPO/actions/runs/$run/rerun-failed-jobs" >/dev/null
    echo "release run $run started again, attempt $((attempt + 1)):${missing%,}"
  fi
done
