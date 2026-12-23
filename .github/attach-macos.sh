#!/bin/sh
# Adds the macOS binaries that are ready to a release that is already out.
#
#   sh .github/attach-macos.sh v1.2.3 DIR      DIR holds sluaint_<tag>_macos-arm64.zip, _macos-x64.zip,
#                                              or one of the two
#
# Called by release.yml after the macOS builds. The binaries come first, then the checksums with
# their lines added, then, when both are there, the Homebrew formula, which names the four archives
# it installs: whoever finds one of these files finds what it refers to. Can be run again, for the
# second binary or for the same ones.
#
# Environment: GH_TOKEN, GH_REPO (owner/name), WAITING (the line of the notes to take out when both
# binaries are there).
set -e
tag="${1:?the tag of the release}"
dir="${2:?the folder of the archives}"
work=$(mktemp -d)
new=""
for suffix in macos-arm64 macos-x64; do
  if [ -f "$dir/sluaint_${tag}_$suffix.zip" ]; then
    new="$new sluaint_${tag}_$suffix.zip"
  fi
done
if [ -z "$new" ]; then
  echo "no macOS binary is ready for $tag"
  exit 0
fi
gh release download "$tag" --pattern SHA256SUMS.txt --dir "$work"
cp "$work/SHA256SUMS.txt" "$work/sums"
for name in $new; do
  grep -vF "  $name" "$work/sums" > "$work/kept" || true
  (cd "$dir" && sha256sum "$name") >> "$work/kept"
  mv "$work/kept" "$work/sums"
done
mv "$work/sums" "$work/SHA256SUMS.txt"
sh "$(dirname "$0")/packaging.sh" "$tag" "$work/SHA256SUMS.txt" "$work"
for name in $new; do
  gh release upload "$tag" "$dir/$name" --clobber
done
gh release upload "$tag" "$work/SHA256SUMS.txt" --clobber
if [ -f "$work/sluaint-llm.rb" ]; then
  gh release upload "$tag" "$work/sluaint-llm.rb" --clobber
  gh release view "$tag" --json body --jq .body > "$work/notes"
  if [ -n "$WAITING" ] && grep -qF "$WAITING" "$work/notes"; then
    grep -vF "$WAITING" "$work/notes" > "$work/notes.md"
    gh release edit "$tag" --notes-file "$work/notes.md"
  fi
fi
rm -rf "$work"
echo "joined $tag:$new"
