# Testing and debugging SLua scripts

A linter reads a script; a test runs it in the SLua machine; Second Life runs
it in the world. This page says what each of the three can tell you, and what
to hand to the human who will try the script.

## 1. Lint, every time

```sh
sluaint --strict path/to/script.luau
```

Zero errors, every warning read. `--strict` makes a warning fail the run on
purpose: a warning is a line that compiles and very likely does not do what
was meant. `references/error-codes.md` says what to do about each code.

What a clean report means: the script parses and compiles with the compiler
Second Life uses, every name it uses exists in Linden Lab's definitions, the
types fit where they are checked, and none of the known Second Life mistakes
is in it. What it does not mean: that the script does what was asked.

## 1b. Run it: tests in the SLua machine

```sh
sluaint --run path/to/script.luau        # start it: what it prints, what it calls, its memory
sluaint --test path/to/tests             # every NAME.test.luau there
```

`sluaint --test` runs the script in Linden Lab's own SLua machine (the real
compiler, `LLEvents`, `LLTimers`, memory limit and error messages) and plays
the simulator around it: every `ll` function is recorded and answered, time
is virtual. Write the test next to the script, one case per behaviour that
was asked for:

```luau
test.case("a stranger is told no, a member of the group gets in", function()
    local door = test.load("door.luau")
    door:touch(test.AVATAR)
    test.equal(#door:calls("SetLocalRot"), 0)
    test.equal(door:chat()[1].text, "This door is for group members.")
    door:touch({ key = test.AVATAR, group = true })
    test.equal(#door:calls("SetLocalRot"), 1)
end)
```

What a test uses most:

| To do this | Write |
| --- | --- |
| load a script and run its top-level code | `local s = test.load("name.luau")` |
| a touch by the owner, by somebody else, by a group member | `s:touch()`, `s:touch(test.AVATAR)`, `s:touch({ key = test.AVATAR, group = true })` |
| something said on a channel (heard only if the script listens) | `test.say(channel, "text", test.AVATAR)` |
| the answer to a dialog, to a text box | `test.click("Open", test.AVATAR)`, `test.enter("Bob")` |
| a collision, a payment, a rez, a change | `s:collide()`, `s:pay(10, test.AVATAR)`, `s:rez(1)`, `s:changed(CHANGED_INVENTORY)` |
| any other event | `s:post("control", test.OWNER, CONTROL_FWD, CONTROL_FWD)` |
| check what it did, and read what it did instead | `s:expect_said("open")`, `s:expect_dialog({ to = test.AVATAR })`, `s:expect_call("SetText", "on")`, `s:expect_no_listener()` |
| let time pass, timers fire | `test.advance(seconds)` |
| what the script called | `s:calls("SetText")[1].args` |
| what it said, what it printed | `s:chat()[1].text`, `s.printed` |
| the answer of an `ll` function | `test.stub("GetObjectDesc", "debug")` |
| a notecard, an HTTP answer | `test.notecard("config", "a = 1")`, `test.respond(test.requests()[1], 200, body)` |
| what a prim looks like: color, texture, any `PRIM_*` | `test.prim(2).faces[0].color` (faces count from 0), `test.prim(2):get({ PRIM_GLOW, 0 })` |
| somebody else, another object | `test.avatar("Jane Doe", { pos = ... })`, `test.load("b.luau", { object = test.object({ name = "Lamp" }) })` |
| no default answer, only what is played or given | `test.strict()` |
| permissions, attachment | `s:grant()`, `s:attach()`, `s:detach()` |
| a failure that is expected | `test.fails(function() ... end, "text")`, `s:expect_fault()` |

Each template of `../templates/` has its tests in `../templates/tests/`:
start from the one that looks like your script. A passing test says the
logic is right; it does not replace the in-world plan of section 5: no
physics, no land, no lag, and nothing is drawn.

## 2. Make the type checker see everything

- Put `--!strict` on the first line. Without it a local that has no
  annotation is not checked at all.
- Annotate the parameters of your functions and of your handlers:
  `function(events: { DetectedEvent })`, `function(channel: number, name: string, id: uuid, message: string)`.
  `sluaint --doc listen` prints the parameters of the handler of an event.
- Give a type to what you store: `type Session = { handle: number }`, then
  `local sessions: { [string]: Session } = {}`.
- A value that may be `nil` is written `uuid?`, `string?`: the checker then
  makes you test it before use.

## 3. Read it like the runtime does

Before handing a script over, walk through it once with these questions.
Each one is a fact of `slua-for-ai.md`.

- **Top to bottom.** Is everything the top-level code calls defined above
  the call?
- **Every test.** Is the tested value `nil` or `false` when the test must
  fail? `0`, `""` and `NULL_KEY` are true.
- **Every index.** Does it count from 1? Is "not found" handled as `nil`?
- **Every request.** Is the handler of its answer registered, and does it
  ignore the answers to other requests?
- **Everything from outside.** Chat, HTTP, notecards, link messages: is the
  speaker checked, is the JSON decoded through `pcall`, is the shape of the
  result tested?
- **Every `DetectedEvent`.** Is it only used inside the handler that
  received it?

## 4. Make the script testable in-world

- One `print` per decision, behind a switch the owner controls, is the
  debugger: `print` is what replaces `ll.OwnerSay`.
- Keep the logic in functions that take values and return values, apart
  from the handlers that call `ll` functions: they can be read, and
  reasoned about, without the grid.
- Give the script a way back to a known state: a reset on rez, a "reset"
  entry in the owner's menu.

```luau
--!strict
local DEBUG = string.find(ll.GetObjectDesc(), "debug", 1, true) ~= nil

local function debug(message: string)
    if DEBUG then
        print(`[door] {message}`)
    end
end

local function mayOpen(avatar: uuid, owner: uuid, inGroup: boolean): boolean
    return avatar == owner or inGroup
end

LLEvents:on("touch_start", function(events: { DetectedEvent })
    for _, event in events do
        local allowed = mayOpen(event:getKey(), ll.GetOwner(), event:getGroup())
        debug(`{event:getName()} touched: {if allowed then "allowed" else "refused"}`)
    end
end)
```

## 5. The test plan to hand to the human

A script is delivered with the steps that show each behaviour that was asked
for. Write them as actions and what must be seen:

1. Rez the object: what it says or shows when it starts.
2. Touch it as the owner: what happens.
3. Touch it as someone else, and as a member of the group if the script
   cares: what happens.
4. Each menu entry, each command: what it does.
5. Wait for each timer: what changes, after how long.
6. Reset the script, take the object and rez it again, and, when the script
   has a URL or stored data, check what survived.
7. What must not happen: a stranger who speaks on the channel, a wrong
   answer from the web service.

## 6. Reading a runtime error

When a line fails in-world, the message of the error says what happened. The
errors the linter looks for, when they still happen, read like this:

| Message | What happened |
| --- | --- |
| `passed 0 when a 1-based index was expected` | an index that counts from 0 reached an `ll` function |
| `is not a supported event name` | `LLEvents:on` was given a name that is no event |
| `Event handler defined with ':' syntax; use '.' instead` | `function LLEvents:name` instead of `function LLEvents.name` |
| `DetectedEvent is no longer valid` | a `DetectedEvent` was used after its handler returned |
| `attempt to call a nil value` | a name that nothing defines, or defined below the line that calls it |
| `attempt to index nil` | the result of a lookup that found nothing was used without a test |

When what Second Life does differs from what `sluaint` says, trust Second
Life, and report it: SLua is still changing, and the checker follows it.
