#!/bin/sh
# Release notes of one version, in Markdown, then how to get the binaries.
# The release workflow puts them above the list of pull requests GitHub generates.
#
#   sh .github/release-notes.sh 0.1.0 [ChangeLog]      the ChangeLog entry of the version
#   sh .github/release-notes.sh --sync 0.1.1 [v0.1.0]  an automatic release: what Linden Lab's data is now
#
# Exit status 3 when the ChangeLog has no entry for the version.
set -e
field() { sed -n "s/^$1: *//p" "$2" | head -n 1; }
if [ "$1" = --sync ]; then
  version="$2"
  previous="$3"
  if [ -z "$version" ]; then
    echo "usage: sh .github/release-notes.sh --sync VERSION [PREVIOUS_TAG]" >&2
    exit 2
  fi
  before() {    # the commit the VERSION.txt of a folder named at the previous tag, empty when that cannot be told
    if [ -n "$previous" ]; then
      git show "$previous:$1/VERSION.txt" 2>/dev/null | sed -n 's/^Commit: *//p' | head -n 1
    fi
  }
  moved() {     # FOLDER FILE...: what happened to the files since the previous tag, when that can be told
    folder="$1"
    shift
    if [ -n "$previous" ] && git rev-parse -q --verify "refs/tags/$previous" >/dev/null 2>&1 &&
       ! git diff --quiet -I'^"commit":' -I'^"date":' "$previous" HEAD -- "$@" 2>/dev/null; then
      if [ "$(before "$folder")" = "$(field Commit "$folder/VERSION.txt")" ]; then
        printf ' **(regenerated from the same commit)**'
      else
        printf ' **(moved)**'
      fi
    fi
  }
  printf '## sluaint %s\n\n' "$version"
  # Linden Lab did not always change something: a better generator writes another reference from the same files
  if [ "$(before definitions)" = "$(field Commit definitions/VERSION.txt)" ] && [ "$(before engine)" = "$(field Commit engine/VERSION.txt)" ]; then
    printf 'Automatic release: `sluaint` takes more from the same definitions of Linden Lab. It is built from:\n\n'
  else
    printf 'Automatic release: Linden Lab changed SLua, and `sluaint` follows. It is built from:\n\n'
  fi
  printf -- '- the definitions of [secondlife/lsl-definitions](https://github.com/secondlife/lsl-definitions) at `%s` (%s)%s;\n' \
    "$(field Commit definitions/VERSION.txt | cut -c1-12)" "$(field Date definitions/VERSION.txt)" \
    "$(moved definitions definitions/secondlife.d.luau definitions/secondlife_newsolver.d.luau definitions/slua_doc.json)"
  printf -- '- the SLua sources of [secondlife/slua](https://github.com/secondlife/slua) at `%s` (%s), Luau %s%s.\n\n' \
    "$(field Commit engine/VERSION.txt | cut -c1-12)" "$(field Date engine/VERSION.txt)" "$(field Luau engine/VERSION.txt)" \
    "$(moved engine engine/VERSION.txt)"
  if [ -n "$previous" ]; then
    printf 'It carries everything merged since %s: the list is below.\n\n' "$previous"
  fi
else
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
fi
printf '### Downloads\n\n'
printf 'One self-contained binary per platform: Linux x64 and arm64 (static), macOS Apple Silicon and\n'
printf 'Intel, Windows x64. `SHA256SUMS.txt` holds their checksums; the Python launcher\n'
printf '(`uvx --from git+https://github.com/MrWENS69/DARK_SLUA_AI_LLM sluaint`) uses it to verify what it\n'
printf 'downloads, and picks up a new release on its own, at most once a day. `sluaint-llm.rb` and\n'
printf '`sluaint-llm.json` are the Homebrew formula and the Scoop manifest of this release.\n'
