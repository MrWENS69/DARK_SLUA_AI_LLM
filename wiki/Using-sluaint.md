# Using sluaint

```sh
sluaint script.luau                 # one script
sluaint src/                        # every .luau, .slua and .lua under src/
sluaint --strict script.luau        # warnings fail too (CI, assistants)
sluaint --json src/ > report.json   # the report as data
cat script.luau | sluaint -         # from standard input
sluaint --doc ll.HTTPRequest        # the offline reference
sluaint --test tests/               # run the tests of your scripts
sluaint --run script.luau           # start a script and see what it does
```

## The report

One line per finding, then a summary:

```
path:line:col: error|warning: [CODE] message
N file(s), E error(s), W warning(s)
```

The summary ends with ` -> FAIL` when the run fails. Lines and columns count
from 1; a column is a position in bytes.

- An **error** (`E....`) means the script cannot work as written: Second Life
  refuses to save it, or the line fails when it runs.
- A **warning** (`W....`) means it compiles and runs but very likely does not
  do what was meant.

Every code is explained in [Diagnostic codes](Diagnostic-codes).

## Exit status

| Status | Meaning |
| --- | --- |
| 0 | clean |
| 1 | at least one error, or a warning with `--strict` |
| 2 | the check could not be done: unknown option, a path that does not exist, no script found |

With `--doc`, 1 means that a name matched nothing. With `--test`, 1 means that
a test failed, and 2 that nothing could be run.

## Options

| Option | Effect |
| --- | --- |
| `--strict` | warnings fail too |
| `--json` | JSON on standard output instead of text |
| `-q`, `--quiet` | only the summary line |
| `--mode=MODE` | type checking of a script that does not choose: `nonstrict` (default), `strict` or `nocheck` |
| `--solver=NAME` | Luau type solver: `old` (default, as in the official editor tooling) or `new` |
| `--no-lint` | skip the Luau lints (codes `W30xx`) |
| `--no-rules` | skip the Second Life specific checks (codes `W40xx`, `E1104`, `E1106`, `E1107`, `E1108`) |
| `--disable=CODE,...` | never report these codes |
| `--stdin-name=NAME` | the name shown for the script read from `-` |
| `--definitions=DIR` | check against the definitions of a directory instead of the built-in ones, to try what Linden Lab has not released yet: the files that `tools/update_definitions.py --out DIR` writes |
| `-A`, `--assert` | check the `$[CODE]` markers written in the comments of the scripts (tests) |
| `--examples` | with `--doc`: real uses of the name, taken from published scripts |
| `--notes` | with `--doc`: the caveats and notes of Linden Lab's reference page |
| `--codes` | list every diagnostic code |
| `--doc NAME...` | the offline reference, see below |
| `--test PATH...` | run test files (`NAME.test.luau`) in the SLua machine: see [Testing scripts](Testing-scripts) |
| `--run SCRIPT` | start one script in the SLua machine, every `ll` function simulated, and say what it did |
| `-V`, `--version` | the version, with the sources it was built from |
| `-h`, `--help` | the options and the exit status |

## Type checking: put `--!strict` on the first line

A script chooses its own type checking with a comment on its first line:

| First line | Effect |
| --- | --- |
| `--!strict` | every inferred type must fit |
| `--!nonstrict` | the default: a local without an annotation is not checked |
| `--!nocheck` | no type checking |

A new script should start with `--!strict`. `--mode` only sets the default of
the scripts that say nothing. `--!nolint NAME` silences one Luau lint by its
name.

## The offline reference

`sluaint --doc NAME` prints what Linden Lab's definitions say about a
function, an event, a constant or a type, without any network:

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

| Command | Shows |
| --- | --- |
| `sluaint --doc ll.Say` | a function, as SLua spells it |
| `sluaint --doc llSetTimerEvent` | the LSL name works too, and says what replaced a removed function |
| `sluaint --doc listen` | an event and the parameters of its handler |
| `sluaint --doc PRIM_COLOR` | a constant; for a flag, what must follow it in a list: `face: number, color: vector, alpha: number (0 to 1)` |
| `sluaint --doc HttpRequestParams` | a type, with its fields |
| `sluaint --doc PRIM_` | every name that starts with a prefix, sixty at most |
| `sluaint --doc lljson.` | a library |

Put `--doc` last: every argument after it is a name. `--json --doc NAME`
gives the same as data.

The card of a function gives its parameters, the options of its dictionary
parameters, which parameters count from 1, its forced delay and its energy, the
permissions it needs, and what replaces it when it is deprecated.

A card ends with what more there is to read:

| Command | Adds |
| --- | --- |
| `sluaint --doc ll.HTTPRequest --examples` | up to three real uses, from published scripts, each with its source and its license |
| `sluaint --doc ll.HTTPRequest --notes` | the caveats and notes of Linden Lab's page: throttles, limits, what fails silently |

More than 200 functions and events have examples, and some 400 have notes. The
examples are only taken from lines `sluaint` reports nothing about.
Linden Lab has not written the SLua pages of its reference yet: the notes
are those of the LSL page of the same function, and say so. The function is
the same in the simulator; what the page says about counting from 0, `TRUE`
and `-1` is LSL's.

## In continuous integration

```sh
sluaint --strict src/
```

fails the job on any error or warning.

## Reports for programs

`sluaint --json PATH...` writes the report as JSON. `ok` is true exactly when the
exit status is 0.

```json
{
  "sluaint": "version",
  "engine": {"source": "", "commit": "", "luau": ""},
  "definitions": {"source": "", "commit": ""},
  "options": {"mode": "", "solver": "", "lint": true, "rules": true, "strict": false, "disabled": []},
  "files": [
    {
      "path": "", "errors": 0, "warnings": 0,
      "messages": [
        {"level": "error", "code": "", "name": "", "line": 1, "col": 1, "end_line": 1, "end_col": 1, "message": ""}
      ]
    }
  ],
  "failures": [{"path": "", "error": ""}],
  "total": {"files": 0, "errors": 0, "warnings": 0},
  "ok": true
}
```

`sluaint --json --doc NAME...` writes
`{"source", "commit", "date", "results": [{"query", "exact", "matches": [...]}]}`.
Each match has a `name`, a `kind` (`function`, `event`, `constant`, `type` or
`removed`) and the fields that
[`slua_doc.json`](https://github.com/MrWENS69/DARK_SLUA_AI_LLM/blob/main/definitions/slua_doc.json)
has for it. For a function:

| Field | What it is |
| --- | --- |
| `signature`, `return`, `tooltip` | the signature, the type of the result, the description |
| `args` | a list of `[name, type, description]` |
| `index-args`, `index-return` | the parameters that count from 1 (their positions, from 0), and whether the result does |
| `sleep`, `energy` | the forced delay in seconds, and the energy |
| `deprecated` | `{"use", "reason"}` |
| `requires-permission`, `experience`, `god-mode`, `must-use`, `pure`, `overloads`, `lsl`, `url` | when they apply |

With `--examples`, a match can have `examples`, a list of `{"source", "file",
"line", "code", "repository", "commit", "license", "copyright"}`. With
`--notes`, it can have `notes`: `{"page", "language", "license", "sections":
[{"heading", "text"}]}`, and the report then has `notes_source`, which says where
the notes come from.

The report of `--test` is described in [Testing scripts](Testing-scripts).

## Words used in these pages

- **Definitions**: Linden Lab's description of the functions, events, constants
  and types of Second Life.
- **Engine**: the SLua sources `sluaint` is built from.
- **In-world**: inside Second Life.
