# From LSL to SLua

SLua is Luau with the Second Life library. It is not LSL with another
syntax: several LSL habits compile, or almost, and then fail in-world.
`sluaint` reports each of them; the code is in the last column.

## What changes

| LSL habit | In SLua | Code |
| --- | --- | --- |
| `llSay(0, "Hi");` | functions live in the `ll` table: `ll.Say(0, "Hi")` | `E1101` |
| `TRUE`, `FALSE` | `true`, `false` | `E1101` |
| `llGetSubString(s, 0, 2)`: indexes from 0 | everything counts from 1; 0 raises an error, -1 is the last | `E1104` |
| `for (i = 0; i < n; i++)` over a list | `for index, value in items do` | `W4005` |
| `if (llGetNumberOfPrims())`, `if (llGetObjectName())` | only `nil` and `false` are false, 0 and `""` are true: write `~= 0`, `~= ""` | `W4004` |
| `if (llGetOwner())` on a key | a uuid is always true: write `if id.istruthy then` | `W4004` |
| `if (flags & FLAG)` | `if bit32.btest(flags, FLAG) then` | `W4004` |
| `touch_start(integer n) { ... }`, `timer() { ... }` | a function is not called because of its name: `LLEvents:on("touch_start", handler)` | `W4006` |
| `state_entry()` | it is no SLua event: the top-level code of the script runs when it starts | `E1106` |
| `for (i = 0; i < n; i++)` on the count of a touch | the handler receives the touches themselves: `for _, event in events do` | `W4007` |
| `for (f = 0; f < llGetNumberOfSides(); f++)` | faces still count from 0, unlike the rest: `for face = 0, ll.GetNumberOfSides() - 1 do` | `W4009` |
| `llSetPrimitiveParams([PRIM_COLOR, 0, color, 1.0])` | the same list in a table, each flag with all its values: `{ PRIM_COLOR, 0, color, 1 }` | `W4008` |
| `llDetectedKey(0)` | ask the touch: `events[1]:getKey()` | `E1104`, `W3022` |
| `llSetTimerEvent(5.0);` | `LLTimers:every(5, handler)`, `LLTimers:once`, `LLTimers:off` | `E1103` |
| `llListen(...)` without a `listen` event | every request needs its handler: `LLEvents:on("listen", handler)` | `W4003` |
| `llListFindList(l, [x]) != -1` | "not found" is `nil`: `table.find(l, x) ~= nil` | `W3022` |
| `a != b`, `a && b`, `a \|\| b`, `!a`, `x++` | `a ~= b`, `a and b`, `a or b`, `not a`, `x += 1` | `E1001` |
| `// comment` | `-- comment` | `E1001` |
| `"a" + "b"` | `"a" .. "b"` | `W2001` |
| `llOwnerSay(s);` | `print(s)` | `W3022` |
| `llJsonGetValue`, `llList2Json`... | `lljson.decode`, `lljson.encode` | `W3022` |

`W4004` looks at a test made directly on the result of a call or of an
operator. A variable is left alone: it may hold `nil` on purpose.

Some more things have no LSL equivalent and are easy to get wrong:

- **A dictionary of options is read option by option.** A misspelt key in the
  options of `ll.HTTPRequest` is ignored without an error (`W4002`).
- **Top-level code runs in order.** A global or a function read above the
  line that defines it is `nil` there (`E1105`).
- **An event handler is written with a dot**, `function LLEvents.touch_start(events)`:
  with a colon it is refused (`E1107`).
- **Handlers and timers add up.** `LLEvents:on` and `LLTimers:every` never
  replace the one before, as `llSetTimerEvent` did: called inside a handler,
  they leave one more at each event (`W4010`).
- **The library cannot be changed.** `ll.Say = ...` and `_G.count = 1` always
  raise an error: put your functions in a table of your own (`E1108`).

And one trap is the same as in LSL: a link message sent to `LINK_THIS` or
`LINK_SET` comes back to the script that sent it, and a handler that answers
every message never ends (`W4011`).

## The same script, both ways

LSL:

```lsl
default
{
    touch_start(integer total)
    {
        if (llDetectedKey(0) == llGetOwner())
            llSay(0, "Hello, owner.");
    }
}
```

SLua:

```luau
--!strict
LLEvents:on("touch_start", function(events: { DetectedEvent })
    for _, event in events do
        if event:getKey() == ll.GetOwner() then
            ll.Say(PUBLIC_CHANNEL, "Hello, owner.")
        end
    end
end)
```

## Porting a script

Port by meaning, not line by line, then run `sluaint --strict` on the result:
the errors are the LSL habits left behind, and each message names the SLua
spelling. `sluaint --doc llSomething` finds a function by its LSL name and
says what replaced it when SLua removed it.

While porting, `ll = llcompat` at the top of a script gives the LSL behaviour
back (indexes from 0, -1 for "not found"). Every function of `llcompat` is
deprecated: it is a step of a port, not something to keep or to use in a new
script.

The complete list of what was verified, each line with its source, is in
[`slua-for-ai.md`](https://github.com/MrWENS69/DARK_SLUA_AI_LLM/blob/main/skills/slua-dev/references/slua-for-ai.md).
The LSL original can be checked with `lslint`, from
[DARK_LSL_AI_LLM](https://github.com/MrWENS69/DARK_LSL_AI_LLM).
