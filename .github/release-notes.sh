#!/bin/sh
# Release notes of one version, in Markdown: its ChangeLog entry, then how to get the binaries.
# The release workflow puts them above the list of pull requests GitHub generates.
# Usage: sh .github/release-notes.sh 0.1.0 [ChangeLog]
# Exit status 3 when the ChangeLog has no entry for the version.
set -e
version="$1"
changelog="${2:-ChangeLog}"
if [ -z "$version" ]; then
  echo "usage: sh .github/release-notes.sh VERSION [ChangeLog]" >&2
  exit 2
fi
body=$(awk -v v="$version" '
  /^[0-9]+\.[0-9]+(\.[0-9]+)*: / { if (found) exit; if (index($0, v ": ") == 1) found = 1; next }
  !found { next }
  /^\t- / { if (item != "") print item; item = "- " substr($0, 4); next }
  /^\t  / { item = item " " substr($0, 4); next }
  END { if (item != "") print item; if (!found) exit 3 }
' "$changelog") || exit 3
printf '## sluaint %s\n\n%s\n\n' "$version" "$body"
printf '### Downloads\n\n'
printf 'One self-contained binary per platform: Linux x64 and arm64 (static), macOS Apple Silicon and\n'
printf 'Intel, Windows x64. `SHA256SUMS.txt` holds their checksums; the Python launcher\n'
printf '(`uvx --from git+https://github.com/MrWENS69/DARK_SLUA_AI_LLM sluaint`) uses it to verify what it\n'
printf 'downloads, and picks up a new release on its own, at most once a day. `sluaint-llm.rb` and\n'
printf '`sluaint-llm.json` are the Homebrew formula and the Scoop manifest of this release.\n'
