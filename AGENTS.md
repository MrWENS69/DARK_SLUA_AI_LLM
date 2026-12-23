# Working on this repository (guide for agents and contributors)

This is `sluaint`, a linter for Second Life SLua scripts. The checker is a
C++17 program built on Linden Lab's SLua sources; Python scripts keep its data
current, import its test corpus and launch it for `uvx`. The repository is
public: never commit personal data, credentials, or anything that belongs to a
private project.

## Layout

| Path | Role |
| --- | --- |
| `CMakeLists.txt`, `cmake/embed.cmake` | The build. Downloads secondlife/slua at the pinned commit (SHA-256 checked), embeds the files of `definitions/` in the binary as byte arrays. |
| `engine/VERSION.txt` | The pin of the engine: commit of secondlife/slua, SHA-256 of its source archive, Luau version. Written by `tools/update_engine.py`. |
| `engine/FACTS.json` | The facts of the SLua runtime that the rules and the skill rely on, each with the source file and the text that states it. Checked against the pinned sources by the tests. |
| `definitions/` | Linden Lab's definitions. `secondlife.d.luau` and `secondlife_newsolver.d.luau` are verbatim; `slua_doc.json` is generated (the reference of `--doc` and the data of the rules); `VERSION.txt` names the commit. Never hand-edited. |
| `src/main.cpp` | The command line: options, files and directories, exit status. |
| `src/engine.cpp`, `engine.h` | One script through the SLua front end: syntax, compilation, types, lints. Turns the checker's findings into diagnostics (`convert`), with the messages for LSL habits. |
| `src/rules.cpp`, `rules.h` | The Second Life specific rules, on the syntax tree and the inferred types. One comment per rule names the fact and its source. |
| `src/bytecode.cpp` | Loads the compiled script in a VM and reads the line table of each function (`W4001`). |
| `src/diagnostics.cpp` | The table of codes: code, name, severity, one-line meaning. |
| `src/definitions.cpp` | The definitions in use: the embedded ones, or the files of the directory given with `--definitions`. |
| `src/reference.cpp`, `json.cpp` | `slua_doc.json`, parsed on first use: index parameters, option tables, event names. |
| `src/doc.cpp` | `sluaint --doc`. |
| `src/report.cpp` | Text and JSON reports, the assertion markers of `-A`. |
| `sluaint/` | The Python launcher (`launcher.py`) and the version (`_version.py`, read by CMake and by `pyproject.toml`). Standard library only. |
| `tools/update_definitions.py`, `miniyaml.py` | Refresh `definitions/` from secondlife/lsl-definitions. `miniyaml.py` reads the YAML subset those files use and refuses anything else. |
| `tools/update_engine.py` | Moves `engine/VERSION.txt` to a commit of secondlife/slua (read with git, the archive hashed) and checks `engine/FACTS.json` against the new sources. |
| `tools/import_examples.py` | Refreshes `tests/corpus/` from the commit pinned in the `SOURCE.txt` of each folder (`--latest`: from the head of each repository, when a script changed there), and rewrites the `.expected` files (`--refresh-expected` only does that). |
| `tools/gen_error_codes.py` | Regenerates the table of codes, `skills/slua-dev/references/error-codes.md` and `wiki/Diagnostic-codes.md`, from `sluaint --codes --json`; holds the "what to do" of each code. |
| `tests/scripts/` | The corpus with assertion markers. One folder per area: `core/`, `rules/`, `cli/`. |
| `tests/corpus/` | Third-party scripts, byte for byte, with `.expected` reports. Generated, never hand-edited. |
| `tests/test_*.py` | `unittest` suites: the binary (`test_sluaint.py`), the corpus, the skill, the launcher, the tools. |
| `skills/slua-dev/` | Installable skill for Claude Code, readable by any assistant: the loop (`SKILL.md`), the verified facts (`slua-for-ai.md`), the patterns and the testing guide, whose every SLua block is linted by the tests, the code table, templates. |
| `wiki/` | The pages of the GitHub wiki, one Markdown file per page, published by `wiki.yml` when they change on main or when a page is saved in the wiki itself. The folder is the whole wiki: an edit made in the web interface is replaced. `tests/test_wiki.py` checks the links, that every option is documented and that each code a page names is the one the checker reports. |
| `.github/workflows/` | `ci.yml` (hygiene, Python 3.8 and 3.13, build and tests on Linux and Windows), `macos.yml` (the same build and tests on macOS, apart: its runners are often missing for hours), the syncs `update-definitions.yml` and `update-engine.yml` (daily) and `update-corpus.yml` (weekly), `sync-automerge.yml` (merges a safe sync once CI passed), `release.yml` (tags and publishes a version that reached main, or the next patch version when a sync did), `wiki.yml` (publishes `wiki/`), `prune-branches.yml` (removes the branch of a pull request that is over), `dependabot-auto-merge.yml`. |
| `.github/*.sh` | What the workflows share, so that it can be tested: `sync-check.sh` (builds and tests with what a sync changed, and says whether the reports changed), `open-sync-pr.sh` (one branch and one pull request per sync), `sync-automerge.sh` (which pull request is merged by itself: only one opened by the sync app, that changes nothing but what a sync writes), `next-release.sh` (which tag a commit of main gets), `prune-branches.sh` (which branches go), `release-notes.sh`, `packaging.sh`. Their tests are `tests/test_sync_scripts.py` and `tests/test_release.py`. |

## Build and test

```sh
cmake -B build -DCMAKE_BUILD_TYPE=Release
cmake --build build --config Release --target sluaint --parallel
python -m unittest discover -s tests -p 'test_*.py'
```

The first build compiles the SLua libraries (about ten minutes); afterwards
only the files of `src/` are rebuilt. Every test must pass before a commit.
`SLUAINT=<path>` points the tests at another binary; `SLUAINT_REQUIRED=1`
makes a missing binary a failure instead of a skip.

## Words used here

- *diagnostic*: one finding. An *error* (`E1xxx`) means the script cannot work
  as written; a *warning* (`W2xxx` type checker, `W30NN` Luau lint, `W4xxx`
  Second Life rule) that it very likely does not do what was meant.
- *engine*: the pinned SLua sources. *definitions*: Linden Lab's description
  of the Second Life library.
- *corpus*: the scripts under `tests/scripts/`, with markers. *third-party
  corpus*: `tests/corpus/`.
- *assertion marker*: a `$[E1104]` in a comment of a corpus script, naming the
  diagnostic expected on that line; `sluaint -A` checks them.
- *expected file*: `NAME.expected` next to a third-party script, the exact
  report of `sluaint` on it.

## Adding a diagnostic

1. Append the code to the table of `src/diagnostics.cpp`, in its series.
   Never renumber or reuse a code: programs read them.
2. Implement it: in `src/rules.cpp` for a check on the syntax tree, in
   `convert` of `src/engine.cpp` to say a finding of the type checker better.
3. A rule about Second Life states a **fact**, and a comment above it names
   where the fact was read: the file and function of secondlife/slua, or the
   field of lsl-definitions. "It is said that" is not a source. When the fact
   cannot be verified, there is no rule.
4. Prefer silence to a doubtful report: a rule that can be wrong on correct
   code is narrowed until it is not (see how `W4004` leaves variables alone).
5. Add `tests/scripts/<area>/<name>.luau` with a marker on every line where
   the diagnostic must fire, and the cases where it must **not** fire, without
   a marker. `-A` fails on unexpected diagnostics too.
6. Run `python tools/gen_error_codes.py` after adding its "what to do" to
   `FIXES`, and `python tools/import_examples.py --refresh-expected`; read the
   diff of the `.expected` files: each new line on real code must be right.
7. Mention it in the tables of `README.md`; if it enforces a rule of the
   language, state the rule in `skills/slua-dev/SKILL.md` and source it in
   `skills/slua-dev/references/slua-for-ai.md`. A new option goes in
   `wiki/Using-sluaint.md`, an LSL habit the code catches in
   `wiki/From-LSL-to-SLua.md` and in `HABITS` of `tests/test_wiki.py`.

## Style

- C++17, four-space indentation, the brace style of the surrounding code.
  The Luau headers are the only dependency; no other library.
- One line per diagnostic, always: messages go through `oneLine()`. A message
  says what is wrong and what to write instead, in one sentence.
- Output is the same bytes on every platform (LF, forward slashes for scanned
  directories): reports are compared in tests.
- Python: standard library only, Python 3.8+, no third-party package.
- Line endings are LF in the repository (`.gitattributes`); `tests/corpus/` is
  never normalized.

## Definitions and engine

Never edit `definitions/` by hand. Run `python tools/update_definitions.py`,
rebuild, run the tests, and commit the files that changed with a message that
names the lsl-definitions commit. The daily workflow does it and opens the
pull request. The script refuses to write definitions that hold much less
than the current ones (exit status 3): read what changed upstream, fix the
script, and only use `--force` when the loss is real.

The engine moves the same way: `python tools/update_engine.py` (or
`--ref <sha>`) rewrites `engine/VERSION.txt`, then rebuild, run the tests,
refresh the `.expected` files and read their diff. The daily workflow does it
and says in its pull request whether anything `sluaint` reports changed.

`engine/FACTS.json` is what makes an engine update safe: every rule that
states something about the runtime (0 as an index is an error, an unknown
event name is refused, a dictionary parameter is read option by option...)
has an entry there with the source file and the lines that say so, and
`tests/test_update_engine.py` checks them against the pinned sources. When
an update changes one, the test fails with `FACT CHANGED: <id> (used by
<code>)`: read the new source, then change the rule, its message, its corpus
script and the skill, or the fact, so that they say what the runtime now
does. A new rule about the runtime adds its fact.

## The automatic syncs

SLua is still changing, so the syncs are what keeps `sluaint` right; treat a
failure of one as a bug of the first order.

- Each sync workflow regenerates its files, runs `.github/sync-check.sh`
  (build, tests as they are, then with the `.expected` files and the code
  table regenerated) and opens its pull request through
  `.github/open-sync-pr.sh`: branch `definitions/<commit>`, `engine/<commit>`
  or `corpus/<id>`, title ending in `(reports changed)` or `(needs work)`
  when that is the case, the older pull request of the same kind closed.
- A pull request titled `(needs work)` is where the fix goes: push to its
  branch. The sync leaves a branch somebody pushed to alone.
- A sync is labelled `automerge` when it is safe: a refresh of the
  definitions or of the corpus that passes the tests, an engine update that
  changes no report and no fact. `sync-automerge.yml` merges those once CI
  passed. `main` requires an approval and nobody approves their own pull
  request, so the syncs open theirs as the sync app of the repository (the
  secrets `SYNC_APP_ID` and `SYNC_APP_PRIVATE_KEY`; its token may open a pull
  request and nothing else) and the workflow approves with its own identity.
  Without the app they wait for a maintainer. `.github/sync-automerge.sh`
  never merges a pull request opened by a person, nor one that changes
  anything outside `definitions/`, `engine/VERSION.txt`, `tests/corpus/` and
  the two generated tables of codes. The daily `identity` job of
  `update-definitions.yml` fails when the app stopped working. An engine
  update that changes a report always waits: read the diff of the
  `.expected` files.
- When a sync of the definitions or of the engine reaches `main`,
  `release.yml` publishes the next patch version by itself
  (`.github/next-release.sh`). That release is `main` as it is, so `main`
  stays releasable at every commit: a feature that is not finished does not
  land.

## Third-party examples

Real-world code in `tests/corpus/` comes from public repositories under a
license that allows it (MIT, CC0, Apache-2.0), never from a private project
and never from a repository without an explicit license. The code stays as
published, with the `LICENSE` of its repository and a `SOURCE.txt` that pins
the commit. A new source is a new entry of `SOURCES` in
`tools/import_examples.py`, imported once with `--latest` or `--ref`, a row
in `tests/corpus/README.md` and in `NOTICE.md`.

A source lists its files by name: a script that stops parsing must show in
its report, not vanish from the corpus. `--latest` names the files that
appeared upstream next to them; add the ones that are SLua scripts to the
list. The weekly workflow runs `--latest` and opens the pull request: read
the diff of the `.expected` files before merging. A change there that comes
from the guides of Linden Lab or of Suzanna Linn usually means SLua itself
changed: check that the definitions and the engine followed.

## Commits and releases

- One topic per commit, imperative subject, body explains why.
- `main` is protected: every change lands through a pull request with a
  passing CI. One issue, one branch, one pull request.
- A branch goes when its pull request does. GitHub deletes it when the pull
  request is merged; `prune-branches.yml` removes the others after every
  change of `main` and every day: the branch of a pull request closed
  without a merge, or merged before that setting was on. A branch that has
  an open pull request, no pull request yet, or commits pushed after its pull
  request ended is never touched. No branch is left behind on purpose.
- A release is a pull request that sets `sluaint/_version.py` and adds the
  entry of the version at the top of `ChangeLog` (`X.Y.Z: YYYY-MM-DD`, then
  tab-indented `- ` items: they are the release notes). When it reaches
  `main`, `release.yml` tags `vX.Y.Z`, builds and tests the five binaries and
  publishes them with `SHA256SUMS.txt`. The launcher downloads from there, so
  the asset names (`sluaint_<tag>_<platform>.zip`) are a contract.
- The patch versions in between (`vX.Y.1`, `vX.Y.2`...) are the automatic
  releases of the syncs: they have no ChangeLog entry and do not change
  `_version.py`; the binaries report their tag. A release pull request
  therefore sets a version above every existing tag, usually the next minor
  one.

## Public repository rules

- No real names, UUIDs of people, region names, URLs of private services, API
  keys, or scripts from private projects, not even in tests or examples.
- Test scripts are self-contained and generic.
- Third-party code under an open license is kept as published; it never
  contains anything about the maintainers or their projects.
- Issues and commit messages describe the change, not the person.
