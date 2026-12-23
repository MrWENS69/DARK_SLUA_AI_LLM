#!/bin/sh
# The Homebrew formula and the Scoop manifest of a release, from its SHA256SUMS.txt.
# Usage: sh .github/packaging.sh v0.1.0 dist/SHA256SUMS.txt dist
# Writes sluaint-llm.json into the output folder, and sluaint-llm.rb when both macOS archives are in
# the checksums: the formula names the four archives of Linux and macOS, and a release is out before
# its macOS binaries are (release.yml).
set -e
tag="$1"
sums="$2"
out="${3:-.}"
if [ -z "$tag" ] || [ ! -f "$sums" ]; then
  echo "usage: sh .github/packaging.sh TAG SHA256SUMS.txt [OUTPUT_DIR]" >&2
  exit 2
fi
version="${tag#v}"
base="https://github.com/MrWENS69/DARK_SLUA_AI_LLM/releases/download/${tag}"

sum() {
  value=$(awk -v f="sluaint_${tag}_$1.zip" '$2 == f { print $1 }' "$sums")
  if ! echo "$value" | grep -Eq '^[0-9a-f]{64}$'; then
    echo "no checksum for sluaint_${tag}_$1.zip in $sums" >&2
    exit 3
  fi
  echo "$value"
}

linux_x64=$(sum linux64)
linux_arm=$(sum linux-arm64)
win=$(sum win64)

if [ "$(grep -c '_macos-' "$sums")" -ge 2 ]; then
  mac_arm=$(sum macos-arm64)
  mac_x64=$(sum macos-x64)
  cat > "$out/sluaint-llm.rb" <<FORMULA
class SluaintLlm < Formula
  desc "Linter for Second Life SLua scripts, built on Linden Lab's SLua front end"
  homepage "https://github.com/MrWENS69/DARK_SLUA_AI_LLM"
  version "${version}"
  license "Apache-2.0"

  on_macos do
    on_arm do
      url "${base}/sluaint_${tag}_macos-arm64.zip"
      sha256 "${mac_arm}"
    end

    on_intel do
      url "${base}/sluaint_${tag}_macos-x64.zip"
      sha256 "${mac_x64}"
    end
  end

  on_linux do
    on_arm do
      url "${base}/sluaint_${tag}_linux-arm64.zip"
      sha256 "${linux_arm}"
    end

    on_intel do
      url "${base}/sluaint_${tag}_linux64.zip"
      sha256 "${linux_x64}"
    end
  end

  def install
    bin.install "sluaint"
    doc.install "NOTICE.md", "LICENSE"
  end

  test do
    (testpath/"hello.luau").write <<~SLUA
      ll.Say(PUBLIC_CHANNEL, "Hello")
    SLUA
    system bin/"sluaint", "--strict", testpath/"hello.luau"
  end
end
FORMULA
else
  echo "a macOS archive is not there yet: no formula"
fi

cat > "$out/sluaint-llm.json" <<MANIFEST
{
    "version": "${version}",
    "description": "Linter for Second Life SLua scripts, built on Linden Lab's SLua front end",
    "homepage": "https://github.com/MrWENS69/DARK_SLUA_AI_LLM",
    "license": "Apache-2.0",
    "architecture": {
        "64bit": {
            "url": "${base}/sluaint_${tag}_win64.zip",
            "hash": "${win}"
        }
    },
    "bin": "sluaint.exe",
    "checkver": {
        "github": "https://github.com/MrWENS69/DARK_SLUA_AI_LLM"
    },
    "autoupdate": {
        "architecture": {
            "64bit": {
                "url": "https://github.com/MrWENS69/DARK_SLUA_AI_LLM/releases/download/v\$version/sluaint_v\$version_win64.zip",
                "hash": {
                    "url": "https://github.com/MrWENS69/DARK_SLUA_AI_LLM/releases/download/v\$version/SHA256SUMS.txt"
                }
            }
        }
    }
}
MANIFEST
