---
name: slua-dev
description: Write, port, fix, review and lint Second Life SLua scripts (Server Lua, the Luau-based language of Second Life). Use whenever a task involves an SLua or Luau script for Second Life, an object, HUD, vendor, door, menu or any in-world scripting question in SLua, or the conversion of an LSL script to SLua. Provides the sluaint checker, its offline reference, the verified facts that differ from LSL and from plain Lua, and templates that pass the checker.
---

# SLua development with sluaint

SLua is Luau with the Second Life library. It is not LSL with another syntax,
and it is not the Lua of other platforms: indexes start at 1, `0` and `""`
are true, events are registered, timers are objects, and a dozen LSL habits
compile and then fail in-world. This skill gives you a checker and the facts
you need. Follow the loop, every time.

Words used here: a *diagnostic* is one line of the checker. An *error*
(`E....`) means the script cannot work as written: Second Life refuses to
save it, or the line fails when it runs. A *warning* (`W....`) means it
compiles and runs but very likely does not do what was meant.

## The loop

1. **Read `references/slua-for-ai.md` once per session** before writing SLua.
   Every line of it names where it was verified.
2. **Look up, never guess.** `sluaint --doc NAME` prints the signature, the
   parameters, the delay and the replacement of anything deprecated, offline:
   `sluaint --doc ll.HTTPRequest`, `sluaint --doc llSetTimerEvent` (the LSL
   name works, and says what replaced it), `sluaint --doc listen` (an event
   and the parameters of its handler), `sluaint --doc PRIM_` (a prefix lists
   the names), `sluaint --doc lljson.` (a library). Before using a function
   you have not used yet, read `sluaint --doc NAME --examples` (real uses,
   from published scripts) and `sluaint --doc NAME --notes` (its caveats:
   throttles, limits, what fails silently). The notes were written for LSL:
   keep what they say about the function, not about counting from 0.
3. **Write the script** following the rules below. Start from a file of
   `templates/` when one fits, and from the blocks of
   `references/patterns.md` for its parts. Put `--!strict` on the first line and annotate
   the parameters of your functions: without it, a local that has no
   annotation is not type checked at all.
4. **Lint it**: `sluaint --strict path/to/script.luau`, with `sluaint`
   installed, or without installing anything:
   `uvx --from git+https://github.com/MrWENS69/DARK_SLUA_AI_LLM sluaint --strict path/to/script.luau`.
   The output is one line per diagnostic,
   `file:line:col: error: [E1101] message`, then a summary. `--json` gives
   the same as data.
5. **Fix every error. Read every warning** and either fix it or explain in one
   sentence why it is intended. `--strict` makes warnings fail on purpose.
   `references/error-codes.md` says what to do about each code.
6. **Test what can be tested without the grid.** Write `NAME.test.luau` next
   to the script, one `test.case` per behaviour that was asked for, and run
   `sluaint --test NAME.test.luau`: the script runs in Linden Lab's SLua
   machine, the `ll` functions are simulated, time is virtual.
   `references/testing.md`, section 1b, has the functions of a test, and
   `templates/tests/` a test for each template.
7. **Repeat until the summary says `0 error(s), 0 warning(s)`**, then give
   the script to the human together with that line and what to test in-world:
   each behaviour they asked for, as the steps to see it (touch as the owner,
   touch as someone else, reset the script, wait for the timer), and say
   which of them your tests already cover.
   `references/testing.md` has the questions to ask the script first and the
   shape of that test plan.

If `sluaint` exits with status 2 it could not check: read the message on
standard error (a path that does not exist, no binary for this platform). Do
not hand over a script you have not linted.

## Rules that are not negotiable

- **Everything counts from 1**: arrays, `string.sub`, and every index
  parameter of an `ll` function. `ll.GetSubString(s, 0, 2)` raises an error in
  SLua; the first character is 1, the last is -1. Walk an array with
  `for index, value in items do`, never with `for i = 0, #items - 1`.
  (`E1104`, `W4005`)
- **Only `nil` and `false` are false.** `0`, `""`, `NULL_KEY` and
  `ZERO_VECTOR` are true: `if ll.GetAgentInfo(id) then` always runs. Compare:
  `~= 0`, `~= ""`, `id.istruthy`, and for a flag
  `bit32.btest(value, FLAG)`. (`W4004`)
- **A function that finds nothing answers `nil`**, where LSL answered -1:
  `ll.ListFindList`, `ll.SubStringIndex`, `tonumber`, `tovector`, `uuid`.
  Test the result before using it, or give a default with `or`.
- **Events are registered, not named.** `LLEvents:on("touch_start", handler)`
  or `function LLEvents.touch_start(events) ... end`, with a dot. A function
  merely called `touch_start` is never called; a handler defined with `:` is
  refused; an unknown event name is an error. There is no `state_entry`: the
  top-level code of the script runs when it starts. (`E1106`, `E1107`,
  `W4006`)
- **Touch, collision, sensor and damage handlers receive a table of
  `DetectedEvent`**, not a count: `#events` is the count,
  `events[1]:getKey()` the first toucher. Do not keep a `DetectedEvent` after
  the handler returns: copy the values you need. (`W4007`)
- **Register handlers once, at the top level.** `LLEvents:on` and
  `LLTimers:every` add, they never replace: inside a handler they pile up, one
  more at each event. A timer that a handler starts is kept and stopped
  before the next one. (`W4010`)
- **A link message to `LINK_THIS` or `LINK_SET` comes back** to the script that
  sent it: test it before answering. (`W4011`)
- **Timers are `LLTimers`**: `LLTimers:every(seconds, handler)`,
  `LLTimers:once(seconds, handler)`, `LLTimers:off(handler)`. `ll.SetTimerEvent`
  does not exist. (`E1103`)
- **Every request needs its handler**: `ll.Listen` a `listen` handler,
  `ll.Sensor` a `sensor` or `no_sensor` one, `ll.RequestURL` an
  `http_request` one. (`W4003`)
- **Functions live in `ll`**: `ll.Say`, not `llSay` and not `ll.llSay`.
  Booleans are `true` and `false`; there is no `TRUE`. Operators are `~=`,
  `and`, `or`, `not`, `..` to join strings; there is no `++`, no `&`, `|`,
  `<<`: use `bit32`. Comments start with `--`. (`E1001`, `E1101`, `E1102`)
- **The library is read-only.** `ll.Name = ...`, `function string.trim()`,
  `_G.count = 1` always raise an error. Put your functions in a table of your
  own; `setmetatable({}, { __index = ll })` answers what `ll` does and takes
  new fields. (`E1108`)
- **A dictionary of options is read option by option**: a misspelt key in the
  options of `ll.HTTPRequest` is ignored without an error. (`W4002`)
- **A list of flags and values follows an order**: `PRIM_COLOR, face, color,
  alpha`. `sluaint --doc PRIM_COLOR` gives it; a missing value shifts all the
  rest. (`W4008`)
- **Faces are the exception to counting from 1**: they go from 0 to
  `ll.GetNumberOfSides() - 1`. (`W4009`)
- **Define before use at the top level.** Top-level code runs in order: a
  global or a function read above the line that defines it is `nil`. Prefer
  `local function`, declared above its first use. (`E1105`)
- **Keep long blocks out of busy functions.** A comment, a string or a nested
  function of more than 255 lines inside the top-level code (or any function)
  makes every instruction around it cost four more bytes of script memory.
  Keep the top level short: definitions, then a few calls. (`W4001`)
- **Do not use what is deprecated**: the message of `W3022` names the
  replacement (`print` for `ll.OwnerSay`, `lljson` for the LSL JSON functions,
  `table.find` for `ll.ListFindList`...).
- **Never trust the outside**: `lljson.decode` raises an error on invalid
  JSON, wrap it in `pcall` for anything that comes from HTTP, chat or a
  notecard. Check who is speaking in a `listen` handler.
- **`ll = llcompat` is for ported scripts only.** It gives the LSL behaviour
  back (indexes from 0, -1 for "not found", integers for booleans), and every
  function of `llcompat` is deprecated. Do not use it in a new script.

## Porting an LSL script

Port by meaning, not by syntax: `references/slua-for-ai.md`, section "From
LSL", lists what changes. Then lint: the errors are the LSL habits left
behind, each message names the SLua spelling. `lslint`, from the sibling
project [DARK_LSL_AI_LLM](https://github.com/MrWENS69/DARK_LSL_AI_LLM), checks
the LSL original.

## Files of this skill

- `references/slua-for-ai.md`: the verified facts.
- `references/patterns.md`: the shapes that work in-world, each a block that
  passes `sluaint --strict`: the skeleton of a script, who touched, modes
  without `state`, a dialog menu, timers, a notecard, HTTP both ways, link
  messages, permissions, stored state, tables, text. Read the pattern before
  writing the part of a script it covers.
- `references/testing.md`: what a clean report means and does not mean, how
  to read a script like the runtime does, the test plan to hand to the human,
  the runtime errors and what they say.
- `references/error-codes.md`: every diagnostic code, what it means, what to
  do. Generated from the checker.
- `templates/`: complete scripts that pass `sluaint --strict`: a door with
  access control and auto-close, a per-avatar dialog menu, a notecard reader,
  an HTTP client and an HTTP server, storage in the linkset data, a HUD that
  asks its wearer for permissions and takes the mouselook click, and two
  scripts that talk to each other through link messages (`link_core.luau`
  owns the state, `link_menu.luau` shows the dialog). `templates/tests/`
  holds a test file for each of them, run by `sluaint --test`.
