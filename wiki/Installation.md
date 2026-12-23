# Installation

`sluaint` is one self-contained program. There are three ways to get it.

## With uv or pipx (recommended)

[uv](https://docs.astral.sh/uv/) is a Python tool runner, installed with one
line on every platform. Nothing else is needed, no compiler:

```sh
uvx --from git+https://github.com/MrWENS69/DARK_SLUA_AI_LLM sluaint script.luau
```

The first run downloads the binary published for your platform from the
latest release, verifies its SHA-256 and caches it. After that it runs
offline. At most once a day it looks for a new release and replaces the
cached binary when there is one, so you follow the changes of SLua without
doing anything.

`pipx` works the same way:

```sh
pipx run --spec git+https://github.com/MrWENS69/DARK_SLUA_AI_LLM sluaint script.luau
```

Three environment variables change what the launcher does:

| Variable | Effect |
| --- | --- |
| `SLUAINT_BINARY` | run this binary instead of a downloaded one |
| `SLUAINT_NO_DOWNLOAD` | never use the network: run the cached binary, or fail when there is none. The option `--no-download` does the same for one run |
| `SLUAINT_REPO` | take the releases from another repository (`owner/name`), for a fork |

## The binary itself

Each [release](https://github.com/MrWENS69/DARK_SLUA_AI_LLM/releases) has one
archive per platform, with a single file to put anywhere on your `PATH`:

| Platform | Archive |
| --- | --- |
| Linux x64 | `sluaint_<version>_linux64.zip` |
| Linux arm64 | `sluaint_<version>_linux-arm64.zip` |
| macOS Apple Silicon | `sluaint_<version>_macos-arm64.zip` |
| macOS Intel | `sluaint_<version>_macos-x64.zip` |
| Windows x64 | `sluaint_<version>_win64.zip` |

The Linux binaries are fully static: they run on any distribution and in any
container. `SHA256SUMS.txt` holds the checksums. Every release also carries a
Homebrew formula (`sluaint-llm.rb`) and a Scoop manifest (`sluaint-llm.json`).

Each binary joins a release as soon as it is built and tested, without waiting
for the others: the macOS ones sometimes come hours later, when GitHub has a
machine to build them on. The notes of the release name what is not there yet;
until then the launcher takes the version before. The manifest comes with the
Windows binary, the formula with the last of the Linux and macOS ones.

## From the sources

A C++17 compiler and CMake 3.20 or later:

```sh
git clone https://github.com/MrWENS69/DARK_SLUA_AI_LLM
cd DARK_SLUA_AI_LLM
cmake -B build -DCMAKE_BUILD_TYPE=Release
cmake --build build --config Release --target sluaint --parallel
```

CMake downloads Linden Lab's SLua sources at the commit pinned in
`engine/VERSION.txt` and checks their SHA-256. The first build takes a few
minutes; the binary is `build/sluaint` (`build/Release/sluaint.exe` on
Windows).

## Check that it works

```sh
sluaint --version
sluaint --doc ll.Say
```

Next: [Using sluaint](Using-sluaint).
