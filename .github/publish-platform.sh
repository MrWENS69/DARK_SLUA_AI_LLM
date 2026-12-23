#!/bin/sh
# Adds the binary of one platform to a release, which the first platform that is ready creates.
#
#   sh .github/publish-platform.sh v1.2.3 DIST      DIST holds one sluaint_<tag>_<platform>.zip
#
# Called by release-platform.yml when the binary of a platform is built and tested. The five
# platforms publish when they are ready, in any order and maybe at the same time, so nothing here
# belongs to one of them: the checksums, the Homebrew formula, the Scoop manifest and the line of
# the notes that names what is missing are written from the archives the release holds. Whoever
# writes one of them looks at the release again afterwards, until twice in a row nothing had to be
# written: the last one to write saw every archive.
#
# Environment: GH_TOKEN, GH_REPO (owner/name), KIND and PREVIOUS (from next-release.sh), SETTLE
# (seconds before looking again, 6 by default). Can be run again.
set -e
tag="${1:?the tag of the release}"
dist="${2:?the folder of the archive}"
here=$(dirname "$0")
work=$(mktemp -d)
name=$(cd "$dist" && ls | grep -E "^sluaint_${tag}_[a-z0-9-]+\.zip$" | head -n 1)
if [ -z "$name" ]; then
  echo "no sluaint_${tag}_<platform>.zip in $dist" >&2
  exit 2
fi
own=$(sha256sum "$dist/$name" | cut -d' ' -f1)
not_here="> **Not here yet:**"

# an error is an answer on the standard output too: only the status tells
release() { gh api "repos/$GH_REPO/releases/tags/$tag" --jq "$1"; }
is_out() { [ "$(release .tag_name 2>/dev/null)" = "$tag" ]; }

# --- the release itself, by whoever comes first ------------------------------------------------
if ! is_out; then
  if [ "$KIND" = sync ]; then
    sh "$here/release-notes.sh" --sync "${tag#v}" "$PREVIOUS" > "$work/notes"
  else
    sh "$here/release-notes.sh" "${tag#v}" > "$work/notes"
  fi
  gh api "repos/$GH_REPO/releases?per_page=100" --jq '.[] | select(.draft == false) | .tag_name' > "$work/published"
  latest=$(sh "$here/is-latest.sh" "$tag" < "$work/published")
  if gh release create "$tag" --verify-tag --title "$tag" --notes-file "$work/notes" --generate-notes --latest="$latest"; then
    echo "created $tag with $name"
  elif ! is_out; then
    echo "::error::the release $tag could not be created" >&2
    exit 1
  fi                                    # otherwise another platform created it at the same moment
fi
gh release upload "$tag" "$dist/$name" --clobber

# --- what depends on all the archives ------------------------------------------------------------
label() {
  case "$1" in
    linux64) echo "Linux x64" ;;
    linux-arm64) echo "Linux arm64" ;;
    win64) echo "Windows x64" ;;
    macos-arm64) echo "macOS Apple Silicon" ;;
    macos-x64) echo "macOS Intel" ;;
  esac
}

# publishes a file when the release does not hold the same one; says whether it did
put() {
  if grep -qxF "$(sha256sum "$1" | cut -d' ' -f1)  $(basename "$1")" "$work/assets"; then
    return 1
  fi
  gh release upload "$tag" "$1" --clobber || true      # another platform may be writing it: looked at again
}

# one look at the release: writes what is not right in it, and fails when it wrote something or
# could not read everything
look() {
  release '.assets[] | select(.digest != null) | "\(.digest | ltrimstr("sha256:"))  \(.name)"' > "$work/assets" || return 1
  release .body > "$work/body.raw" || return 1
  if [ ! -s "$work/body.raw" ]; then
    return 1                            # never write notes from an answer that is empty
  fi
  sums="$work/SHA256SUMS.txt"
  rm -f "$work"/sluaint-llm.*
  { grep "\.zip$" "$work/assets" || true; } | LC_ALL=C sort -k 2 > "$sums"
  if ! grep -qxF "$own  $name" "$sums"; then
    if grep -qF "  $name" "$sums"; then
      echo "::error::$name in the release is not the file that was tested" >&2
      exit 1
    fi
    return 1                            # GitHub does not list it yet
  fi
  wrote=1
  if put "$sums"; then wrote=0; fi
  sh "$here/packaging.sh" "$tag" "$sums" "$work" > /dev/null || return 1
  for file in "$work/sluaint-llm.json" "$work/sluaint-llm.rb"; do
    if [ -f "$file" ] && put "$file"; then wrote=0; fi
  done
  missing=""
  for platform in linux64 linux-arm64 win64 macos-arm64 macos-x64; do
    if ! grep -qF "  sluaint_${tag}_$platform.zip" "$sums"; then
      missing="$missing${missing:+, }$(label "$platform")"
    fi
  done
  # the line goes under the title, and away when nothing is missing
  tr -d '\r' < "$work/body.raw" > "$work/body"
  awk -v prefix="$not_here" -v missing="$missing" '
    index($0, prefix) == 1 { skip = 1; next }
    skip && $0 == "" { skip = 0; next }
    { skip = 0; print }
    NR == 1 && missing != "" {
      print ""
      print prefix " " missing ". Each file joins this release once its tests pass; until then the launcher takes the version before."
    }
  ' "$work/body" > "$work/wanted"
  if ! cmp -s "$work/body" "$work/wanted"; then
    gh release edit "$tag" --notes-file "$work/wanted" > /dev/null || true
    wrote=0
  fi
  [ "$wrote" = 1 ]
}

calm=0
turn=0
while [ "$turn" -lt 40 ]; do
  turn=$((turn + 1))
  if look; then calm=$((calm + 1)); else calm=0; fi
  if [ "$calm" -ge 2 ]; then
    rm -rf "$work"
    echo "$tag holds $name${missing:+; not there yet: $missing}"
    exit 0
  fi
  sleep "${SETTLE:-6}"
done
echo "::error::$name does not show in $tag, or its files keep changing" >&2
exit 1
