# Installation

`sluaint` is one self-contained program. The ways to get it:

| You have | Command | Updates |
| --- | --- | --- |
| [uv](https://docs.astral.sh/uv/), any system | `uv tool install git+https://github.com/MrWENS69/DARK_SLUA_AI_LLM` | by themselves |
| pipx, any system | `pipx install git+https://github.com/MrWENS69/DARK_SLUA_AI_LLM` | by themselves |
| Homebrew, on macOS or Linux | `brew install MrWENS69/tap/sluaint-llm` | `brew upgrade` |
| Scoop, on Windows | see below | `scoop update sluaint-llm` |
| nothing | [the binary itself](Installation#the-binary-itself) | by hand |

## With uv or pipx (recommended)

[uv](https://docs.astral.sh/uv/) is a Python tool runner, installed with one
line on every platform. Nothing else is needed, no compiler. To run `sluaint`
without installing it:

```sh
uvx --from git+https://github.com/MrWENS69/DARK_SLUA_AI_LLM sluaint script.luau
```

To have the command `sluaint` for good:

```sh
uv tool install git+https://github.com/MrWENS69/DARK_SLUA_AI_LLM
sluaint script.luau
```

The first run downloads the binary published for your platform from the
latest release, verifies its SHA-256 and caches it. After that it runs
offline. At most once a day it looks for a new release and replaces the
cached binary when there is one, so you follow the changes of SLua without
doing anything.

`pipx` works the same way:

```sh
pipx run --spec git+https://github.com/MrWENS69/DARK_SLUA_AI_LLM sluaint script.luau
pipx install git+https://github.com/MrWENS69/DARK_SLUA_AI_LLM
```

Three environment variables change what the launcher does:

| Variable | Effect |
| --- | --- |
| `SLUAINT_BINARY` | run this binary instead of a downloaded one |
| `SLUAINT_NO_DOWNLOAD` | never use the network: run the cached binary, or fail when there is none. The option `--no-download` does the same for one run |
| `SLUAINT_REPO` | take the releases from another repository (`owner/name`), for a fork |

## With Homebrew or Scoop

On macOS and Linux, with [Homebrew](https://brew.sh):

```sh
brew install MrWENS69/tap/sluaint-llm
```

On Windows, with [Scoop](https://scoop.sh):

```sh
scoop bucket add mrwens69 https://github.com/MrWENS69/scoop-bucket
scoop install mrwens69/sluaint-llm
```

The package is named `sluaint-llm`, the command is `sluaint`. Both are brought
up to date every six hours. Homebrew gets a version once its macOS binaries
are out, which can take longer: see below.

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
container. `SHA256SUMS.txt` holds the checksums. The other two files of a
release, `sluaint-llm.rb` and `sluaint-llm.json`, are what Homebrew and Scoop
install from.

Each binary joins a release as soon as it is built and tested, without waiting
for the others: the macOS ones sometimes come hours later, when GitHub has a
machine to build them on. The notes of the release name what is not there yet;
until then the launcher takes the version before. The manifest comes with the
Windows binary, the formula with the last of the Linux and macOS ones.

## From the sources

You need CMake 3.20 or later and a C++17 compiler: GCC, Clang, or Visual Studio
2019 or later with "Desktop development with C++".

```sh
git clone https://github.com/MrWENS69/DARK_SLUA_AI_LLM
cd DARK_SLUA_AI_LLM
cmake -B build -DCMAKE_BUILD_TYPE=Release
cmake --build build --config Release --target sluaint --parallel
```

CMake downloads Linden Lab's SLua sources at the commit pinned in
`engine/VERSION.txt` and checks their SHA-256. The first build takes about ten
minutes; the binary is `build/sluaint` (`build/Release/sluaint.exe` on
Windows).

Two options: `-DSLUA_SOURCE_DIR=<folder>` builds from a local copy of
secondlife/slua, and `-DSLUAINT_STATIC=OFF` links the Linux binary dynamically.

## Check that it works

```sh
sluaint --version
sluaint --doc ll.Say
```

Next: [Using sluaint](Using-sluaint).
