# SLua facts for AI assistants

Every statement below names where it was read, on 2026-12-23:

- *(guide: PAGE)*: Linden Lab's SLua guide, `create.secondlife.com/script/learn-lua/PAGE`.
- *(definitions)*: Linden Lab's `lsl-definitions`, the data behind
  `sluaint --doc` and the type checker.
- *(VM: FILE)*: the sources of the SLua virtual machine, `secondlife/slua`.
- *(Luau)*: the Luau language reference, `luau.org`.

What none of them states is listed at the end and must not be presented as
true. Read this once before writing SLua. The first two sections are the ones
that break code written by people, and models, who know LSL or another Lua.

## 1. What is not like LSL

- Functions are members of the `ll` table: `ll.Say(0, "Hi")`. *(guide: from-lsl)*
- Indexes start at 1, in tables and in strings. *(guide: from-lsl)* The index
  parameters of `ll` functions count from 1 too, and passing 0 raises
  "passed 0 when a 1-based index was expected"; negative indexes are
  unchanged, -1 is the last element. *(VM: llsl.cpp, `luaSL_checkindexlike`)*
  `sluaint --doc NAME` says which parameters are indexes.
- The functions that answered -1 for "not found" answer `nil`:
  `ll.ListFindList`, `ll.SubStringIndex` and the like return `number?`.
  *(definitions)*
- The functions that answered TRUE or FALSE return a `boolean`.
  *(definitions)* `TRUE` and `FALSE` do not exist. *(definitions: removed)*
- Only `nil` and `false` are false: a number, 0 included, and a string, ""
  included, are true. *(Luau)* `bit32.band` returns a number, which is always
  true in an `if`; `bit32.btest` returns a boolean. *(guide: from-lsl)* A
  `uuid` is true even when it is `NULL_KEY`; its `istruthy` property gives the
  LSL meaning. *(VM: llsl.cpp)*
- Operators: `~=` for not equal, `and` `or` `not`, `..` to join strings, `#`
  for a length, `//` for integer division, `^` for a power. There is no `++`,
  no `--`, and no bitwise operator: `bit32.band`, `bor`, `bnot`, `bxor`,
  `lshift`, `arshift`. *(guide: from-lsl)*
- Numbers are 64-bit floats: `0x80000000` is positive. `bit32.s32` wraps a
  number into the signed 32-bit range of LSL integers. *(guide: from-lsl)*
- A cast that fails gives `nil` where LSL gave zero: `tonumber("abc")`,
  `tovector("x")`, `toquaternion("x")`, `uuid("x")`. Write
  `tonumber(s) or 0`. *(guide: from-lsl)*
- Types: `number`, `string`, `boolean`, `vector` (`vector(x, y, z)`),
  `quaternion` or its alias `rotation` (`quaternion(x, y, z, s)`), `uuid`
  (`uuid("...")`), and tables instead of lists. *(guide: from-lsl,
  definitions)* A string is accepted where an `ll` function expects a uuid.
  *(VM: llsl.cpp, `luaSL_checkuuid`)*
- There are no states and no `state_entry`: the top-level code of the script
  runs when it starts. *(guide: from-lsl; definitions: removed)*
- `ll.SetTimerEvent`, `ll.ResetTime`, `ll.GetAndResetTime` and
  `ll.SetMemoryLimit` do not exist. *(definitions: removed)*
- `llcompat` holds every LSL function with its LSL behaviour: indexes from 0,
  -1 for "not found", integers for booleans. All of it is deprecated.
  *(definitions)*
- Comments are `-- to the end of the line` and `--[[ several lines ]]`.
  Semicolons are optional. *(guide: from-lsl)*

## 2. Events and timers

- A handler is registered: `LLEvents:on(name, handler)` adds one,
  `LLEvents:once(name, handler)` one that runs a single time,
  `LLEvents:off(name, handler)` removes it and returns whether it was there.
  `on` returns the handler, to remove it later. Several handlers of one event
  run in the order they were registered. *(guide: events)*
- `function LLEvents.name(...) ... end` and `LLEvents.name = handler` register
  too. *(definitions: the fields of LLEvents)* Defined with `:`, the handler
  is refused: "Event handler defined with ':' syntax; use '.' instead".
  *(VM: lllevents.cpp)*
- A name that is no event raises "is not a supported event name".
  *(VM: lllevents.cpp)* `sluaint --doc LLSingleEventName LLMultiEventName`
  lists the names.
- `touch_start`, `touch`, `touch_end`, `collision_start`, `collision`,
  `collision_end`, `sensor`, `on_damage` and `final_damage` pass one table of
  `DetectedEvent`; the other events pass their values as arguments.
  *(definitions; guide: events)*
- A `DetectedEvent` has `getKey()`, `getName()`, `getOwner()`, `getPos()`,
  `getRot()`, `getVel()`, `getGroup()`, `getLinkNumber()`, `getTouchFace()`,
  `getTouchPos()` and the other LSL "detected" values as methods, and the
  properties `index` and `valid`. *(definitions)* It stops being valid when
  the handler returns: using it later raises "DetectedEvent is no longer
  valid". *(VM: lllevents.cpp)*
- `LLTimers:every(seconds, handler)` repeats, `LLTimers:once(seconds, handler)`
  fires one time, `LLTimers:off(handler)` stops a timer and returns whether it
  existed. Both return the handler. The handler receives the time it was
  scheduled for and, for `every`, the interval. An interval of 0 fires on the
  next frame. A timer that is more than 2 seconds late fires once and resumes
  its schedule instead of catching up. *(guide: timers)*
- A script may have several timers at once. *(guide: timers)*
- `LLEvents:on` and `LLTimers:every` add to a list, whatever it holds already:
  called inside a handler, they add one more each time it runs, and a function
  written on the spot whose value was not kept can never be removed. *(VM:
  lllevents.cpp, llltimers.cpp; guides: events, timers, "Common Pitfalls")*
- `ll.MessageLinked` to `LINK_THIS` or `LINK_SET` reaches the script that
  sends: from a `link_message` handler, without a test, it never ends.
  *(guide: events, "Infinite Loops")*
- A request whose answer is an event needs a handler for it: `ll.Listen` and
  `listen`, `ll.Sensor` or `ll.SensorRepeat` and `sensor` or `no_sensor`,
  `ll.RequestURL` and `http_request`, `ll.HTTPRequest` and `http_response`,
  `ll.GetNotecardLine` and `dataserver`. *(definitions: the tooltips of these
  functions)*

## 3. The language

- SLua is Luau: `local` variables, `local function`, closures, tables as
  arrays and dictionaries, `for index, value in table do`, `continue`,
  compound assignment (`+=`, `..=`), `if a then b else c` as an expression,
  string interpolation with backticks (`` `Hello {name}` ``), optional type
  annotations. *(Luau; guide: from-lsl)*
- A variable assigned without `local` is a global of the script.
  *(guide: from-lsl)* Top-level statements run in order, so a global read
  above its assignment is `nil`. *(Luau)*
- `--!strict` on the first line asks for full type checking; without it a
  local that has no annotation has the type `any` and is not checked.
  `--!nolint NAME` silences a lint. *(Luau)*
- A function has at most 200 local variables and 255 registers, a closure at
  most 200 upvalues. *(VM: Compiler/BytecodeBuilder, the limits behind
  "Out of local registers")*
- Libraries: `string`, `table`, `math`, `bit32`, `buffer`, `utf8`, `os`,
  `coroutine`, `vector`, `quaternion`, and Second Life's `ll`, `lljson`,
  `llbase64`, `llprim`, `LLEvents`, `LLTimers`. `sluaint --doc string.` lists
  a library. `getfenv`, `setfenv` and `loadstring` do not exist.
  *(definitions)*
- `lljson.encode(value)` and `lljson.decode(text)` convert to and from JSON;
  both raise an error on what they cannot convert. `lljson.null` stands for a
  JSON null, `lljson.empty_array` and `lljson.empty_object` for the two empty
  collections. *(definitions)*

- `require("helper.luau")` is not a feature of the simulator: the VS Code
  extension of Linden Lab writes the modules into the script before upload. A
  module is loaded once and shared. It has globals of its own: hand values over
  with what it returns, never with a global. Without that extension, a script
  is one file. *(sl-vscode-plugin: sl-script-preprocessor; VM: lcorolib.cpp,
  `dangerouslyexecuterequiredmodule`)*
- The tables of the library (`ll`, `llcompat`, `lljson`, `string`, `math`...)
  and `_G` are read-only: assigning a field, a new one or one that exists,
  raises "attempt to modify a readonly table", and so do `rawset` and
  `table.insert`. A global is assigned by its name, `count = 1`.
  *(VM: linit.cpp, `luaL_sandbox`)*

## 4. Memory

- The compiler keeps the source line of every instruction, per function: one
  byte per instruction, plus one 4-byte base line per group of instructions.
  A group cannot span more than 255 lines and the group size is the same for
  the whole function. *(VM: Bytecode/BytecodeBuilder.cpp, `writeLineInfo`)*
- Two consecutive instructions of a function more than 255 lines apart
  therefore give every instruction of that function its own 4-byte base line.
  The gap can be a long comment, blank lines, a long string, or a nested
  function: its code belongs to its own function, the one around it only sees
  a hole. Everything outside a function is one function, the top level.
  *(VM, same place; first described in Suzanna Linn's SLua guide, "line
  number storage")*
- A script of fewer than 256 lines is never concerned. In a longer one, keep
  the top-level code short: definitions, then a few calls. `sluaint` measures
  the cost on the compiled script and reports it as `W4001`.

## 5. Dictionary parameters

- Several `ll` functions take, where LSL took a list of flags and values, a
  table of named options as well: `ll.HTTPRequest(url, { method = "POST" },
  body)`. `sluaint --doc ll.HTTPRequest` lists the options. *(definitions)*
- The options are read one by one, by name: a key that is no option is never
  looked at, and no error is raised. *(VM: llruleset_builder.cpp,
  `slua_ruleset_serialize`)* `sluaint` reports it as `W4002`.

## From LSL

| LSL | SLua |
| --- | --- |
| `llSay(0, "Hi");` | `ll.Say(0, "Hi")` |
| `integer n = 5;` `string s = "a";` | `local n = 5` `local s = "a"` (or `local n: number = 5`) |
| `vector v = <1, 2, 3>;` | `local v = vector(1, 2, 3)` |
| `rotation r = <0, 0, 0, 1>;` | `local r = quaternion(0, 0, 0, 1)` |
| `key k = NULL_KEY;` | `local k = NULL_KEY` (a `uuid`) |
| `list l = [1, "a"];` | `local l = { 1, "a" }` |
| `llList2String(l, 0)` | `l[1]` |
| `llGetListLength(l)` | `#l` |
| `l += [x];` | `table.insert(l, x)` |
| `"a" + "b"` | `"a" .. "b"` |
| `(string)n` `(integer)s` `(float)s` | `tostring(n)` `(math.modf(tonumber(s) or 0))` `tonumber(s) or 0` |
| `a != b` `a && b` `a \|\| b` `!a` | `a ~= b` `a and b` `a or b` `not a` |
| `x++;` | `x += 1` |
| `flags & FLAG` in an `if` | `bit32.btest(flags, FLAG)` |
| `if (x) ...` on an integer or a string | `if x ~= 0 then` `if x ~= "" then` |
| `if (id) ...` on a key | `if id.istruthy then` |
| `default { state_entry() { ... } }` | the top-level code of the script |
| `touch_start(integer n) { llDetectedKey(0) }` | `LLEvents:on("touch_start", function(events) events[1]:getKey() end)` |
| `llSetTimerEvent(5.0);` and `timer() { ... }` | `LLTimers:every(5, function() ... end)` |
| `llSetTimerEvent(0.0);` | `LLTimers:off(handler)` |
| `state other;` | a variable that names the state, tested in the handlers, or handlers swapped with `LLEvents:off` and `LLEvents:on` |
| `llOwnerSay(s);` | `print(s)` |
| `llJsonGetValue`, `llList2Json`... | `lljson.decode`, `lljson.encode` |
| `llListFindList(l, [x]) != -1` | `table.find(l, x) ~= nil` |

## Not verified

Do not state these as facts; say that they need a test in-world.

- The memory a script is allowed, and what `ll.GetFreeMemory` counts.
- The order in which the handlers of different events run when several events
  are pending.
- Whether `http_response` and `dataserver` events reach the other scripts of
  the prim, as they do in LSL.
- The forced delays of `ll` functions under SLua: `sluaint --doc` prints the
  delay the definitions give, which is LSL's, and both when they give another
  one for LSL compiled to Mono.
