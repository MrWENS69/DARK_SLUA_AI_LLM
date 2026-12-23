#!/bin/sh
# Says under which tag the checked-out commit of the default branch is released, if any.
#
#   sh .github/next-release.sh
#
# Prints lines for GITHUB_OUTPUT: release=true|false, and when true name=vX.Y.Z,
# kind=version|sync and previous=<the latest tag before it, possibly empty>.
#
# Two kinds of release:
#   version  sluaint/_version.py names a version that has no tag yet and the ChangeLog has its
#            entry: the release pull request of AGENTS.md. The tag is that version.
#   sync     the version of _version.py is already released, and what the binary is built from
#            (the definitions, the pin of the engine) differs from the latest tag: an automatic
#            sync with Linden Lab reached the branch. The tag is the latest one with its last
#            number raised by one.
# The tags must be there: check out with fetch-depth 0.
set -e
no() {
  echo "$1" >&2
  echo "release=false"
  exit 0
}
version=$(sed -n 's/^__version__ = "\(.*\)"$/\1/p' sluaint/_version.py)
if ! echo "$version" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$'; then
  echo "unexpected version in sluaint/_version.py: $version" >&2
  exit 1
fi
latest=$(git tag --list 'v[0-9]*' --sort=-v:refname | head -n 1)

if ! git rev-parse -q --verify "refs/tags/v$version" >/dev/null; then
  if [ ! -f ChangeLog ] || ! grep -q "^${version}: " ChangeLog; then
    no "ChangeLog has no entry for $version yet: nothing to release"
  fi
  echo "release=true"
  echo "name=v$version"
  echo "kind=version"
  echo "previous=$latest"
  exit 0
fi

# The number of a release pull request was taken by an automatic release while it was open: its
# entry of the ChangeLog is not in that tag, and nothing would ever release it.
if [ -f ChangeLog ] && grep -q "^${version}: " ChangeLog &&
   git merge-base --is-ancestor "v$version" HEAD && ! git show "v$version:ChangeLog" 2>/dev/null | grep -q "^${version}: "; then
  echo "::error::v$version was already taken by an automatic release: give this one the number after $latest, in sluaint/_version.py and in the ChangeLog" >&2
  exit 1
fi

if ! echo "$latest" | grep -Eq '^v[0-9]+\.[0-9]+\.[0-9]+$'; then
  no "the latest tag ($latest) is not of the form vX.Y.Z: nothing released automatically"
fi
if ! git merge-base --is-ancestor "$latest" HEAD; then
  no "$latest is not behind this commit: nothing to release"
fi
# the reference carries the commit and the date of lsl-definitions: alone, they are no change
if git diff --quiet -I'^"commit":' -I'^"date":' "$latest" HEAD -- \
     definitions/secondlife.d.luau definitions/secondlife_newsolver.d.luau definitions/slua_doc.json engine/VERSION.txt; then
  no "v$version is released and the definitions and the engine are those of $latest: nothing to release"
fi
# What this repository takes from the same files of Linden Lab is a feature: it waits for the release
# pull request that describes it, like any other.
if git diff --quiet "$latest" HEAD -- definitions/VERSION.txt engine/VERSION.txt; then
  no "the definitions were regenerated from the files $latest was built from: the next version brings them"
fi
next=$(echo "$latest" | awk -F. '{ printf "%s.%s.%d", $1, $2, $3 + 1 }')
echo "release=true"
echo "name=$next"
echo "kind=sync"
echo "previous=$latest"
