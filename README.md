# sluaint, a linter for Second Life SLua

One project, two names: the repository is `DARK_SLUA_AI_LLM`, the command it
builds is `sluaint`.

`sluaint` is a *linter* for Second Life SLua scripts (Server Lua, the
Luau-based language of Second Life): it reads a script without running it and
lists every mistake with its line, its column and a code. It runs offline, in
a few milliseconds, on Linux, macOS and Windows, with nothing to configure.
And when reading is not enough, `sluaint --test` runs the script, in Linden
Lab's own SLua virtual machine, under tests that send it events and check
what it does.

It is built from the sources of the SLua compiler and virtual machine that
Linden Lab publishes, with Linden Lab's own definitions of the Second Life
library embedded: it parses, compiles and type-checks a script the way Second
Life does, and then checks what only Second Life makes wrong.

It is the SLua companion of
[DARK_LSL_AI_LLM](https://github.com/MrWENS69/DARK_LSL_AI_LLM), which does the
same for classic LSL with `lslint`. Like it, it is made to be the reference
checker for **AI coding assistants** and for the people, beginners or experts,
who build Second Life content with them.

LLM-oriented development by **Wens Darkheart**. Licensed under the Apache
License 2.0, see the License section.

The [wiki](https://github.com/MrWENS69/DARK_SLUA_AI_LLM/wiki) is the short
path: installation, the command line, every diagnostic code, how to test a
script, the LSL habits that fail in SLua, and how to set up an AI assistant.

A script that somebody ported from LSL too fast:

```luau
-- ported from LSL by an assistant in a hurry
integer_open = FALSE

function touch_start(num_detected)
    llSay(0, "Touched by " .. ll.DetectedName(0))
    ll.SetTimerEvent(10.0)
end

LLEvents:on("touch_strat", function(events)
    if ll.GetAgentInfo(events[1]:getKey()) then
        ll.HTTPRequest("https://example.com/log", { methd = "POST" }, "")
    end
end)
```

What `sluaint` says about it:

```
$ sluaint door.luau
door.luau:2:16: error: [E1101] 'FALSE' is not defined: SLua has no TRUE and FALSE, write true or false
door.luau:4:10: warning: [W4006] function 'touch_start' is never called: SLua does not call a function because of its name. Register it: LLEvents:on("touch_start", touch_start)
door.luau:5:5: error: [E1101] 'llSay' is not defined: SLua functions live in the ll table, write ll.Say
door.luau:5:31: warning: [W3022] Member 'll.DetectedName' is deprecated, use 'getName' instead
door.luau:5:47: error: [E1104] index 0 does not exist: ll.DetectedName counts from 1 in SLua (1 is the first element, -1 the last)
door.luau:6:5: error: [E1103] ll.SetTimerEvent was removed from SLua: use LLTimers:every(seconds, handler) or LLTimers:once(seconds, handler) (llcompat.SetTimerEvent keeps the LSL behaviour)
door.luau:9:13: error: [E1106] 'touch_strat' is not an SLua event; did you mean 'touch_start'?
door.luau:10:8: warning: [W4004] this test is always true: a number is never false in Lua, 0 included: compare it, `~= 0`
door.luau:11:53: warning: [W4002] 'methd' is not an option of ll.HTTPRequest (HttpRequestParams): it is ignored without an error; did you mean 'method'?
1 file(s), 5 error(s), 4 warning(s) -> FAIL
```

## Why

SLua looks like Lua, and Second Life scripters come from LSL. Both habits
break scripts. An assistant trained on mainstream Lua does not know that
`ll.GetSubString(s, 0, 2)` raises an error, that a misspelt option of
`ll.HTTPRequest` is ignored in silence, or that three hundred lines of
comments at the top of a script cost five kilobytes of its memory. An LSL
scripter writes `if (llGetAgentInfo(id) & AGENT_FLYING)`, ports it word for
word, and gets a test that is always true. None of this stops the script from
being saved: it fails, or misbehaves, in-world.

The idea is the one of `lslint`:

- **The linter says what is wrong**, exactly, with a code and a position, in a
  format a program can read, and says what to write instead.
- **The reference says what exists**: `sluaint --doc` prints the signature of
  any function, event or constant from Linden Lab's own data, offline.
- **The skill says how to work**: look up, write, lint, fix, repeat, and only
  then hand the script to the human.

A novice who opens an AI assistant and says "make my door open when a group
member touches it" should get a script that compiles and behaves the first
time. An experienced scripter gets the same tool in CI, with a JSON report and
exit codes. Both get definitions that match the live grid.

## Words used here

- **Diagnostic**: one finding. An **error** (`E....`) means the script cannot
  work as written: Second Life refuses to save it, or the line fails when it
  runs. A **warning** (`W....`) means it compiles and runs but very likely
  does not do what you meant.
- **SLua**: Server Lua, Second Life's fork of [Luau](https://luau.org), the
  typed Lua dialect. **LSL** is the classic Second Life language.
- **Definitions**: the functions, events, constants and types Second Life
  provides (`ll.Say`, `touch_start`, `PUBLIC_CHANNEL`), as Linden Lab
  publishes them in `lsl-definitions`.
- **Engine**: the SLua sources `sluaint` is built from (parser, compiler, type
  checker, virtual machine), pinned to one commit.
- **Skill**: a ready-made instruction set for an AI assistant (Claude Code
  reads `skills/*/SKILL.md`; any assistant can read it as a checklist).
- **In-world**: inside Second Life, on the live servers (the "grid").

## What it checks

**Errors: the script cannot work as written.**

| Code | What |
| --- | --- |
| `E1001` | A syntax error, as the SLua compiler reports it: Second Life refuses to save the script. LSL habits are named (`!=` is `~=`). |
| `E1002` | The script parses but the compiler rejects it (more than 200 local variables in a function, for instance). |
| `E1101` | A name that nothing defines. The message names the fix for the common ones: `llSay` is `ll.Say`, `TRUE` is `true`, a misspelt constant has a suggestion. |
| `E1102` | A member that a Second Life library does not have: `ll.Sayy`, `string.trim`, `lljson.stringify`. |
| `E1103` | An LSL function that SLua removed (`ll.SetTimerEvent`), with what replaces it. |
| `E1104` | `0` passed where an `ll` function takes an index. They count from 1 in SLua, and 0 raises an error. |
| `E1105` | Top-level code that reads a global above the line that assigns it. |
| `E1106` | A name that is no event, given to `LLEvents`. |
| `E1107` | An event handler defined with `:` instead of `.`: `LLEvents` refuses it. |
| `E1108` | A field of a library table is assigned (`ll.Say = ...`, `_G.count = 1`): these tables are read-only, it raises an error. |

**Warnings: it runs, but very likely not as meant.**

| Code | What |
| --- | --- |
| `W2xxx` | What the Luau type checker finds against Linden Lab's definitions: a value of the wrong type, a wrong number of arguments, a value that can be `nil` used as if it never were. |
| `W30NN` | The Luau lints, NN being Luau's own lint number: unused variable, shadowing, unreachable code, duplicate key, deprecated function with its replacement (`W3022`). |
| `W4001` | The line-number memory trap: a gap of more than 255 lines inside a function inflates its line table. The message gives the cost in bytes. |
| `W4002` | A key that is no option of a dictionary parameter (`ll.HTTPRequest`, `ll.SetCameraParams`...): it is ignored without an error. |
| `W4003` | A request whose event has no handler: `ll.Listen` without `listen`, a sensor, a URL, a target. |
| `W4004` | A test on a number, a string, a uuid or a vector: always true in Lua. |
| `W4005` | An array read at index 0, or walked with `for i = 0, #t - 1`. |
| `W4006` | A function named like an event that nothing registers: it is never called. |
| `W4007` | The parameter of a touch, collision, sensor or damage handler used as a count: it is a table of `DetectedEvent`. |
| `W4008` | A list of flags and values (`ll.SetLinkPrimitiveParamsFast`, `ll.ParticleSystem`, `ll.GetObjectDetails`...) that does not follow Linden Lab's definitions: a value is missing or has another type, or the flag belongs to another function. |
| `W4009` | A loop over the faces of a prim that starts at 1: faces count from 0, in SLua too. |
| `W4010` | A handler or a timer added every time an event comes, that nothing can remove. |
| `W4011` | A `link_message` handler that sends a link message to itself, without end. |

`sluaint --codes` lists every code;
[`skills/slua-dev/references/error-codes.md`](skills/slua-dev/references/error-codes.md)
says what to do about each one.

Every rule of the 4xxx series, and `E1104`, `E1106`, `E1107` and `E1108`, states a
fact read in the sources of the SLua virtual machine, in Linden Lab's
definitions or in its guides. The comment above the rule, in
[`src/rules.cpp`](src/rules.cpp), [`src/rulelists.cpp`](src/rulelists.cpp) or
[`src/bytecode.cpp`](src/bytecode.cpp), names where.

### The line-number memory trap, measured

The SLua compiler keeps the source line of every instruction: one byte per
instruction, plus one 4-byte base line per group of instructions. A group
cannot span more than 255 lines, and the group size is the same for a whole
function. So when two consecutive instructions of a function are more than
255 lines apart (a long comment, a long string, a nested function), every
instruction of that function gets a base line of its own.
[Suzanna Linn's SLua guide](https://suzanna-linn.github.io/slua/linenumbers)
documented it first, with an example script that loses 5,364 bytes in-world.

`sluaint` does not guess: it compiles the script, loads the bytecode as the
virtual machine does and reads the line table of each function. On that same
example it reports a table of 5,368 bytes instead of 4: 5,364 bytes, to the
byte.

### What it does not report, on purpose

- A string given where an `ll` function expects a `uuid`: the type checker
  objects, the virtual machine converts it (`luaSL_checkuuid`).
- A global of the script used by a function defined above its assignment: the
  type checker only knows the order of the text, the function may well run
  later. Only top-level code that reads the global too early is an error.
- A test on a variable or a table field whose type is a number or a string
  (`if cache[key] then`): it can be `nil` whatever its type says. `W4004` only
  speaks of what is computed on the spot.
- A missing handler when the script registers handlers under names that are
  computed, or for a request whose answer other scripts of the prim may
  handle (`ll.HTTPRequest`, `ll.GetNotecardLine`).

## Quick start

No compiler needed. [uv](https://docs.astral.sh/uv/) is a Python tool runner
(one-line install on every platform, see its site). To try `sluaint` without
installing it:

```sh
uvx --from git+https://github.com/MrWENS69/DARK_SLUA_AI_LLM sluaint script.luau
```

To have the command `sluaint` for good, one of these:

```sh
uv tool install git+https://github.com/MrWENS69/DARK_SLUA_AI_LLM    # Linux, macOS, Windows
pipx install git+https://github.com/MrWENS69/DARK_SLUA_AI_LLM       # the same with pipx
brew install MrWENS69/tap/sluaint-llm                               # Homebrew: macOS, Linux
scoop bucket add mrwens69 https://github.com/MrWENS69/scoop-bucket  # Scoop: Windows
scoop install mrwens69/sluaint-llm
```

With `uv` and `pipx`, the launcher downloads the binary published for your
platform (Linux x64 and arm64, macOS Apple Silicon and Intel, Windows x64)
from the latest release, verifies its SHA-256 and caches it. At most once a
day it looks for a new release and replaces the cached binary when there is
one: nothing to update by hand. Homebrew and Scoop follow a release within a
few hours, then `brew upgrade` and `scoop update sluaint-llm` install it. The
Linux binaries are fully static: they run on any distribution, in any
container.

Or take the binary itself from the
[releases](https://github.com/MrWENS69/DARK_SLUA_AI_LLM/releases): one file,
no runtime to install, with its checksum in `SHA256SUMS.txt`. The page
[Installation](https://github.com/MrWENS69/DARK_SLUA_AI_LLM/wiki/Installation)
of the wiki has the details.

```sh
sluaint script.luau                 # one script
sluaint src/                        # every .luau, .slua and .lua under src/
sluaint --strict script.luau        # warnings fail too (CI, assistants)
sluaint --json src/ > report.json   # the report as data
cat script.luau | sluaint -         # from standard input
sluaint --doc ll.HTTPRequest        # the offline reference
sluaint --run script.luau           # start it in the SLua machine and see what it does
sluaint --test tests/               # run the tests of your scripts there
```

AI assistants:

1. Claude Code: copy `skills/slua-dev/` into `.claude/skills/` of the project
   (or `~/.claude/skills/` for every project). Other assistants: paste
   `skills/slua-dev/SKILL.md` and
   `skills/slua-dev/references/slua-for-ai.md` into the context, and
   `references/patterns.md` when it writes a whole script: thirteen shapes
   that work in-world (a dialog menu, a notecard reader, HTTP both ways, link
   messages, stored state...), each one linted by the tests of this
   repository.
2. Every script goes through `sluaint --strict script.luau` before it is
   shown to a human. Zero errors, every warning read.
3. A new script starts with `--!strict`: without it the type checker does not
   look at the local variables that have no annotation.

## Reference

```
sluaint [options] PATH...     check SLua scripts: files, directories (scanned for
                              *.luau, *.slua and *.lua), or - for standard input
sluaint --doc NAME...         the reference of functions, events, constants and types
sluaint --doc NAME --examples the same, with real uses taken from published scripts
sluaint --doc NAME --notes    the same, with the caveats and notes of Linden Lab's page
sluaint --test PATH...        run test files (NAME.test.luau) in the SLua virtual machine
sluaint --run SCRIPT          start one script that way and say what it did

  --strict              warnings fail too
  --json                JSON on standard output instead of text (reports, --doc, --codes)
  -q, --quiet           only the summary line
  --mode=MODE           type checking of a script that has no --!strict, --!nonstrict or
                        --!nocheck comment: nonstrict (default), strict or nocheck
  --solver=NAME         Luau type solver: old (default, as in the official editor tooling) or new
  --no-lint             skip the Luau lints (codes W30xx)
  --no-rules            skip the Second Life specific checks (codes W40xx, E1104, E1106 to E1108)
  --disable=CODE,...    never report these codes
  --stdin-name=NAME     the name shown for the script read from - (default: stdin.luau)
  --definitions=DIR     check against the definitions of DIR instead of the built-in ones
  -A, --assert          check the $[CODE] markers written in the scripts' comments (tests)
  --examples            with --doc: real uses of the name, taken from published scripts
  --notes               with --doc: the caveats and notes of Linden Lab's reference page
  --codes               list every diagnostic code
  -V, --version         version, with the pinned sources (--version alone: the number)
  -h, --help            the options and the exit status
```

Output: one line per finding, `path:line:col: error|warning: [CODE] message`,
then `N file(s), E error(s), W warning(s)`, followed by ` -> FAIL` when the
run fails. Lines and columns count from 1; a column is a byte offset.

Exit status: 0 clean, 1 at least one error (or a warning with `--strict`), 2
the check could not be done (unknown option, a path that does not exist, no
script found). With `--doc`: 0 every name found, 1 at least one name matched
nothing. With `--test`: 0 every test passed, 1 at least one failed, 2 nothing
could be run.

A script chooses its own type checking with a comment on its first line:
`--!strict` (every inferred type must fit), `--!nonstrict` (the default) or
`--!nocheck`; `--!nolint NAME` silences a lint by its Luau name. `--mode`
only sets the default of the scripts that say nothing.

JSON report: `{"sluaint": version, "engine": {"source", "commit", "luau"},
"definitions": {"source", "commit"}, "options": {"mode", "solver", "lint",
"rules", "strict", "disabled"}, "files": [{"path", "errors", "warnings",
"messages": [{"level": "error"|"warning", "code", "name", "line", "col",
"end_line", "end_col", "message"}]}], "failures": [{"path", "error"}],
"total": {"files", "errors", "warnings"}, "ok": bool}`. `ok` is true exactly
when the exit status is 0.

### sluaint --doc

```
$ sluaint --doc ll.GetSubString
ll.GetSubString(src: string, start_index: number, end_index: number): string
  Returns a copy of the substring from src within the inclusive codepoint range start_index..end_index. ...
  src: string - Source string to slice.
  start_index: number - Starting codepoint index (inclusive). Supports negative indexing.
  end_index: number - Ending codepoint index (inclusive). Supports negative indexing.
  index: start_index, end_index count from 1 (0 is an error, -1 is the last)
  energy: 10
  the result must be used: the call has no other effect
  LSL: llGetSubString
  https://wiki.secondlife.com/wiki/LlGetSubString
```

A name is found as SLua spells it (`ll.Say`), as LSL does (`llSay`), as a
bare member (`Say`), whatever its case. The card of a function gives its
signature, what it does, each parameter, the options of its dictionary
parameters, which parameters count from 1, its forced delay and energy, the
permissions it needs, what replaces it when it is deprecated, its LSL name
and its page. An event shows the parameters of its handler
(`sluaint --doc listen`), a constant its value, a type its definition. A flag
such as `PRIM_COLOR` says what must follow it in a list, with the limits:

```
$ sluaint --doc PRIM_COLOR
PRIM_COLOR: number = 18 (constant)
...
  followed in a list by face: number, color: vector, alpha: number (0 to 1)
```

A name
SLua removed says what to use instead (`sluaint --doc llSetTimerEvent`).
Without an exact match, a prefix lists the matching names, sixty at most:
`sluaint --doc PRIM_`, `sluaint --doc lljson.`. Put `--doc` last: every
argument after it is a name.

Two options add to a card what a signature does not say, and the card
itself tells when there is something to show:

- `--examples`: real uses of the name, up to three, taken from published
  scripts (the examples of Linden Lab's SLua guide, Suzanna Linn's scripts,
  community projects). Only lines `sluaint` reports nothing about are
  taken, and each comes with its script, its repository and its license.
  More than 200 functions and events have some.
- `--notes`: the introduction, the caveats and the notes of the page of Linden
  Lab's reference: throttles, limits, what fails silently. Linden Lab has not
  written the SLua pages yet, so the notes are those of the LSL page of the
  same function, and say so: the function is the same in the simulator, the
  way LSL counts and answers is not. Some 400 pages have some. The SLua page
  takes over as soon as it says something.

```
$ sluaint --doc ll.HTTPRequest --examples
...
  examples, from published scripts (lines sluaint reports nothing about):
    suzanna-linn/CLOCK.luau:77 (Suzanna-Linn/slua, MIT)
      http_request_id = ll.HTTPRequest(url .. timeZone, {}, "")
```

JSON of `--doc`: `{"source", "commit", "date", "results": [{"query",
"exact": bool, "matches": [ENTRY...]}]}`. An `ENTRY` has `name`, `kind`
(`function`, `event`, `constant`, `type` or `removed`) and the fields of its
entry in [`definitions/slua_doc.json`](definitions/slua_doc.json): for a
function `signature`, `args` (a list of `[name, type, tooltip]`), `return`,
`tooltip`, and when they apply `overloads`, `url`, `lsl`, `sleep`, `energy`,
`index-args` (positions from 0 of the parameters that count from 1),
`index-return`, `deprecated` (`{"use", "reason"}`), `must-use`, `pure`,
`requires-permission`, `experience`, `god-mode`. With `--examples`, a name
that has some also has `examples`: a list of `{"source", "file", "line",
"code", "repository", "commit", "license", "copyright"}`. With `--notes`, a
name whose page has some also has `notes`: `{"page", "language" ("SLua" or
"LSL"), "license", "sections": [{"heading", "text"}]}`, and the report has
`notes_source`: `{"repository", "commit", "date", "attribution"}`.

### sluaint --test

A linter reads a script; `sluaint --test` runs it. A test is a Luau file
named `NAME.test.luau` that loads scripts, sends them events, lets time pass
and checks what they did:

```luau
test.case("the owner opens the door, and it closes by itself", function()
    local door = test.load("door.luau")
    door:touch(test.OWNER)
    test.equal(#door:calls("SetLocalRot"), 1, "opened")
    test.advance(11)
    test.equal(#door:calls("SetLocalRot"), 2, "closed after 10 seconds")
end)
```

```
$ sluaint --test door.test.luau
door.test.luau: the owner opens the door, and it closes by itself: passed
1 test(s), 0 failure(s)
```

The script runs in **Linden Lab's own SLua machine**, the executor of the SLua
sources `sluaint` is built from, on their test bench: the real compiler,
`LLEvents`, `LLTimers`, the 128 KiB memory limit, the real error messages.
A script that passes 0 to `ll.GetSubString` fails there with "passed 0 when a
1-based index was expected", the very error `E1104` warns about, and one that
takes too much memory is stopped by the machine.

What a simulator supplies around the machine is played by a library of
`sluaint`, the files of [`runner/`](runner): every `ll` function is recorded
and answered. A model of the world plays the objects and the avatars around
the script, what they say and how far it carries, dialogs, sensors, link
messages, the inventory, rezzing, HTTP both ways, permissions, attachments and
the linkset data, with the limits and the forced delays of the simulator; the
functions that compute (strings, lists, JSON, hashes...) give the right
result; the others answer a default of the type they return, and a test
replaces any answer with `test.stub`. Time is virtual: the clock goes from one
timer to the next, so each fires at the time it was set for and a year of
hourly timers takes a fraction of a second.

What a prim looks like is played too: its color, its texture, its text, its
place and every `PRIM_*` parameter, prim by prim and face by face, whichever
function wrote it. A test reads and changes it:

```luau
test.case("the lamp turns red", function()
    test.object().prims = 2                      -- before the script runs
    local lamp = test.load("lamp.luau")
    lamp:touch()
    test.equal(test.prim(2).faces[0].color, vector(1, 0, 0))   -- faces count from 0
end)
```

A script split in several files runs as it is: `--test` and `--run` put the
modules it asks for with `require` in place, the way Linden Lab's editor
extension does before the upload, and the checker reads their types.

`sluaint --run script.luau` starts one script that way, without a test, and
says what it printed, which functions it called and the memory it uses. The
nine templates of the skill ship with their tests, in
`skills/slua-dev/templates/tests/`. The whole library is described in the
[wiki](https://github.com/MrWENS69/DARK_SLUA_AI_LLM/wiki/Testing-scripts).
`--json` gives the results as data: `{"files": [{"path", "tests": [{"name",
"passed", "message"}], "output", "error"}], "total": {"tests", "failures"},
"ok": bool}`.

A passing test says the logic is right. It does not replace a try in-world:
there is no physics, no land and no lag, and nothing is drawn.

## Building

CMake 3.20 or later and a C++17 compiler (GCC, Clang, or Visual Studio 2019
or later with the "Desktop development with C++" workload).

```sh
cmake -B build -DCMAKE_BUILD_TYPE=Release
cmake --build build --config Release --target sluaint --parallel
```

The binary is `build/sluaint` (`build\Release\sluaint.exe` with Visual
Studio). CMake downloads the SLua sources at the commit pinned in
`engine/VERSION.txt` and checks them against the SHA-256 recorded there; the
first build compiles them, which takes about ten minutes.
`-DSLUA_SOURCE_DIR=<checkout>` builds from a local copy of secondlife/slua
instead, `-DSLUAINT_STATIC=OFF` links the Linux binary dynamically.

## Tests

```sh
python -m unittest discover -s tests -p 'test_*.py'
```

The tests find the binary in `build/` or in `SLUAINT`; without one, the tests
of the binary are skipped and the Python tools are tested alone.

- `tests/scripts/` is the corpus. A script declares the diagnostics it
  expects with markers in comments, `$[E1104]` for instance, on the line
  where each must appear, and `sluaint -A` fails on any missing or unexpected
  one. Every code that is `sluaint`'s own has a script.
- `tests/corpus/` holds real-world code, kept byte for byte, more than 200
  scripts under MIT or CC0: the code examples of Linden Lab's SLua guide, the
  example scripts of Suzanna Linn's guide, the SLua conformance scripts of the
  runtime and five community projects (see its
  [README](tests/corpus/README.md)). Each script comes with a `.expected`
  file, the exact report of `sluaint` on it, so a change to a rule shows what
  it does to real code. A weekly job moves each source to the head of its
  repository: when SLua changes, the examples of the two guides change, and
  the diff of the reports shows it.
- The skill's templates must pass `sluaint --strict`, and the code table of
  the skill must be the binary's.

CI builds and runs all of it on Linux and Windows for every pull request, and
runs the Python tools on Python 3.8, the oldest supported version. macOS has
a workflow of its own, once a night. In a release the five binaries are
independent: each one is built, tested, and published as soon as it is ready.
The notes of the release name the ones that are not there yet, and the
launcher keeps the version before on those platforms.

## Keeping up with Second Life

SLua is still in beta: Linden Lab adds functions, renames things and changes
the runtime every few weeks. `sluaint` is built from Linden Lab's own files,
so it follows them, and it does so without anyone watching the repository:

| What moves | Checked | What happens |
| --- | --- | --- |
| The definitions of the Second Life library ([lsl-definitions](https://github.com/secondlife/lsl-definitions)) | every day | `definitions/` is regenerated, `sluaint` rebuilt and tested with it, a pull request opened |
| The compiler, the type checker and the VM ([slua](https://github.com/secondlife/slua)) | every day | the pin of `engine/VERSION.txt` moves, `sluaint` is rebuilt from the new sources and tested, a pull request opened |
| The examples of the two SLua guides and the community scripts | every week | `tests/corpus/` is refreshed and the reports of `sluaint` on it rewritten, a pull request opened |

Each pull request says what the update does: nothing `sluaint` reports
changed, the reports changed (with their diff), or it needs work. Once an
update that follows a change at Linden Lab is on `main`, for the definitions
or for the engine, a release is published by itself as the next patch version
(`0.4.2`, then `0.4.3`...), and the launcher picks it up within a day: nobody
has to reinstall anything. What `sluaint` itself brings comes in the same
series of versions, described in the [`ChangeLog`](ChangeLog).

Four things keep this safe:

- **The facts behind the rules are checked.** Every fact a rule states about
  the runtime (0 as an index is an error, an unknown event name is refused...)
  is recorded in [`engine/FACTS.json`](engine/FACTS.json) with the source file
  and the lines that say so, and the tests check them against the pinned
  sources: an engine update that changes one fails with the name of the rule
  to review, and is never merged by itself.
- **What is not the language does not get in the way.** `sluaint --test` runs
  scripts on the test bench of the SLua sources, which Linden Lab rewrites
  often. [`src/harness/`](src/harness) is the copy it was tested with: the
  compiler, the virtual machine and the library move, the bench stays.
- **A gutted refresh is refused.** `update_definitions.py` writes nothing when
  the new definitions hold much less than the current ones (a tenth of the
  functions gone, no index parameter left...): that is a change of format,
  to be read by a person.
- **Real code is the witness.** The reports of `sluaint` on the scripts of the
  corpus are part of the tests: an update that changes one shows it.

By hand:

```sh
python tools/update_definitions.py            # the definitions, from the main branch of lsl-definitions
python tools/update_definitions.py --check    # exit 1 when the copy is stale
python tools/update_engine.py                 # the pin of the engine, from the main branch of slua
python tools/update_engine.py --check         # exit 1 when the pin is behind
python tools/import_examples.py --latest      # the corpus, from the head of each repository
```

Each takes `--ref` to go to a given commit.

To check scripts against definitions that are not released yet, a branch of
lsl-definitions for instance, write them to a directory and name it:

```sh
python tools/update_definitions.py --ref some-branch --out /tmp/next
sluaint --definitions=/tmp/next script.luau
sluaint --definitions=/tmp/next --doc ll.SomethingNew
```

`sluaint -V` and the JSON report then say which definitions were used. The
directory must be in the layout this `sluaint` reads: a reference in a newer
format is refused rather than misread.

The safe syncs are merged without anyone: every refresh of the definitions
and of the corpus that passes the tests, and the engine updates that change
nothing `sluaint` reports. `main` requires an approval, and nobody approves
their own pull request, so two identities share the work: the syncs open
their pull requests as the sync app of the repository, a GitHub App that may
open pull requests here and nothing else (the secrets `SYNC_APP_ID` and
`SYNC_APP_PRIVATE_KEY`), and `sync-automerge.yml` approves and merges them
with the workflow's own identity once CI passed. The protection of `main`
stays whole. An engine update that changes a report is never merged that
way: it waits for someone to read it. In a fork, without the app, every sync
pull request waits for a maintainer.

## Sources and related projects

What `sluaint` is built from:

- [secondlife/slua](https://github.com/secondlife/slua): Linden Lab's SLua
  runtime, a fork of Luau (MIT). Its parser, compiler, type checker and
  virtual machine are the engine of `sluaint`; its conformance scripts are in
  the corpus; every runtime fact behind a rule was read in its `VM/src`. This
  repository is not a fork of it: the build downloads it, at a pinned commit.
  The one part of its code that is copied here is its test bench, the two files
  of [`src/harness/`](src/harness).
- [secondlife/lsl-definitions](https://github.com/secondlife/lsl-definitions):
  Linden Lab's canonical description of the LSL and SLua libraries (MIT).
  Everything `sluaint` knows about functions, events, constants and types
  comes from there.
- [luau-lang/luau](https://github.com/luau-lang/luau) and
  [luau.org](https://luau.org): the language SLua is a fork of. The lints
  `W30NN` are Luau's.

What the facts were read in:

- [create.secondlife.com](https://create.secondlife.com/script/learn-lua/),
  Linden Lab's SLua guide and reference
  ([secondlife/create](https://github.com/secondlife/create)): the migration
  guide from LSL, events, timers.
- [Suzanna Linn's SLua guide](https://suzanna-linn.github.io/slua/): the most
  complete community resource on SLua, which Linden Lab's own guide points
  to. Its page on
  [line number storage](https://suzanna-linn.github.io/slua/linenumbers)
  described the memory trap that `W4001` measures.
- [Second Life wiki, LSL Portal](https://wiki.secondlife.com/wiki/LSL_Portal):
  the page of each function, linked from `sluaint --doc`.

The tools around, which `sluaint` complements rather than replaces:

- [secondlife/sl-vscode-plugin](https://github.com/secondlife/sl-vscode-plugin):
  Linden Lab's Visual Studio Code extension (MIT). `sluaint` uses the same
  definitions and, by default, the same type solver as the editor tooling it
  sets up, and writes a script with its `require` modules in the form this
  extension does.
- [JohnnyMorganz/luau-lsp](https://github.com/JohnnyMorganz/luau-lsp) and
  [Kampfkarren/selene](https://github.com/Kampfkarren/selene): the language
  server and the linter the official tooling relies on, for any Luau code.
  `sluaint` needs neither: the type checker is the one of the SLua sources,
  the lints are Luau's own, and the deprecations come from the definitions.
- [Sekkmer/slua-lsp](https://github.com/Sekkmer/slua-lsp): a language server
  and a JSON command line for SLua, written in TypeScript.
- [MdONeilsl/tree-sitter-lsl-slua](https://github.com/MdONeilsl/tree-sitter-lsl-slua):
  Tree-sitter grammars for LSL and SLua.
- [i-doll/rezless](https://github.com/i-doll/rezless): a test framework that
  runs LSL and SLua scripts outside Second Life.
- [slua-playground](https://slua-playground.wlf.io)
  ([WolfGangS/slua-playground](https://github.com/WolfGangS/slua-playground)):
  SLua in the browser.

The code in the corpus, each under its own license (see `NOTICE.md`): the
examples of the two guides above,
[Martin-Pitt/NexiiText5](https://github.com/Martin-Pitt/NexiiText5),
[LiamHoffen/slua-text-on-prim](https://github.com/LiamHoffen/slua-text-on-prim),
[A-Salyx/SLua-Read-Notecard-Sync-Prototype](https://github.com/A-Salyx/SLua-Read-Notecard-Sync-Prototype),
[beachsoft02/read_from_notebook_slua](https://github.com/beachsoft02/read_from_notebook_slua)
and [i-doll/rezless](https://github.com/i-doll/rezless).

The sibling project:
[MrWENS69/DARK_LSL_AI_LLM](https://github.com/MrWENS69/DARK_LSL_AI_LLM),
`lslint` for classic LSL, with `lslcheck` and `lsltest`. An LSL script that
runs on the Luau virtual machine ("LSL on Lua") is still LSL: `lslint` checks
it.

## Contributing

Fixes and checks that help everybody are welcome as pull requests to `main`.
A new diagnostic comes with a corpus script carrying assertion markers, and a
rule about Second Life names the source of the fact it enforces. Never edit
`definitions/` or `tests/corpus/` by hand. See [`AGENTS.md`](AGENTS.md) for
the full checklist, [`CONTRIBUTING.md`](CONTRIBUTING.md) and
[`SECURITY.md`](SECURITY.md).

## Credits

`sluaint` by Wens Darkheart, written with AI coding assistants.

It stands on the work of Linden Lab (SLua, the definitions, the
documentation), of Roblox and the Luau contributors (the language, its
compiler and its type checker), of the Lua team at PUC-Rio, and of the authors
of `lslint`, the model of this project.

## Special thanks

To the people whose scripts, guides and ideas are in `sluaint`:

- **Suzanna Linn**, for [the SLua guide](https://suzanna-linn.github.io/slua/),
  the most complete there is; for its
  [example scripts](https://github.com/Suzanna-Linn/slua), which are in the
  tests and in `sluaint --doc --examples`; and for documenting the line-number
  memory trap that `W4001` measures.
- **Harold Cindy** and the SLua team at Linden Lab, for
  [SLua](https://github.com/secondlife/slua) itself, developed in the open:
  without its sources there would be no `sluaint`, nor `sluaint --test`.
- **Everybody who writes
  [lsl-definitions](https://github.com/secondlife/lsl-definitions)**: Tapple
  Gao, Suzanna Linn, Rider Linden, Harold Cindy, WolfGang, Martin "Nexii" Pitt,
  gwigz and [the others](https://github.com/secondlife/lsl-definitions/graphs/contributors).
  All that `sluaint` knows of the functions, the events and the constants of
  Second Life is their work.
- **Janet Rossini**, for [the articles](https://janetrossini.github.io/) on
  programming in SLua, which showed two things `sluaint` missed: functions
  added to the `ll` table (`E1108`), and scripts split in several files
  (`require` in `sluaint --test`). The ideas come from there; no code does.
- **Martin "Nexii" Pitt**, for
  [NexiiText5](https://github.com/Martin-Pitt/NexiiText5), a library that writes
  text on prims.
- **Liam Hoffen**, for
  [slua-text-on-prim](https://github.com/LiamHoffen/slua-text-on-prim), text on
  mesh prims.
- **A-Salyx**, for
  [a notecard reader](https://github.com/A-Salyx/SLua-Read-Notecard-Sync-Prototype)
  written with coroutines, given to the public domain.
- **beachsoft02**, for
  [another notecard reader](https://github.com/beachsoft02/read_from_notebook_slua),
  written another way.
- **Five**, for [rezless](https://github.com/i-doll/rezless), a test framework
  for Second Life scripts, and its examples.
- **The authors of the Second Life Wiki**, whose notes on the functions of LSL
  are what `sluaint --doc --notes` shows, all of them today.
- **Mark Pulford** (Lua CJSON), **Florian Nuecke** (Eris), the **Apache Portable
  Runtime** and **Mono**, whose code is inside Linden Lab's virtual machine and
  so inside every binary, and **Raffaello Giulietti**, whose Schubfach algorithm
  Luau writes numbers with.

[`NOTICE.md`](NOTICE.md) says what is used, from where and under which license.
Somebody is missing, or would rather not be here?
[Open an issue](https://github.com/MrWENS69/DARK_SLUA_AI_LLM/issues).

## License

The code of this repository is licensed under the Apache License, Version 2.0
(see `LICENSE`), except what comes from others and keeps its own license:

- [`src/harness/`](src/harness) is code of Linden Lab, copied from
  secondlife/slua (MIT);
- [`definitions/`](definitions) holds Linden Lab's definitions, copied from
  lsl-definitions (MIT);
- [`examples/`](examples) holds excerpts of published scripts (MIT, CC0 1.0)
  and of Linden Lab's reference pages, each with its source and its license;
- the scripts of [`tests/corpus/`](tests/corpus) belong to their authors (MIT,
  CC0 1.0).

The binaries are built from Linden Lab's SLua sources (MIT), which hold Luau
(MIT) and Lua (MIT), and embed the definitions and the examples. The Linux ones
also hold the GNU C Library (LGPL 2.1 or later). `NOTICE.md` carries the notices
of all this material; every release archive ships it.

Second Life and Linden Lab are trademarks of Linden Research, Inc. This
project is not affiliated with or sponsored by Linden Research.
