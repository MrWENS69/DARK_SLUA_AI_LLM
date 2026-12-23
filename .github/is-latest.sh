#!/bin/sh
# Whether a release becomes the latest one: true or false.
#
#   gh api .../releases --jq '.[].tag_name' | sh .github/is-latest.sh v1.2.3
#
# The launcher, the Homebrew formula and the Scoop manifest follow the latest release. A release can
# wait for a machine for hours (retry-release.sh) and come out after a newer one: it must not take
# its place. Reads the tags already published, one a line, and compares versions, not dates.
set -e
tag="${1:?the tag that is released}"
newest=$( (cat; echo "$tag") | grep -E '^v[0-9]+(\.[0-9]+){1,3}$' | sort -V | tail -n 1)
if [ "$newest" = "$tag" ]; then echo true; else echo false; fi
