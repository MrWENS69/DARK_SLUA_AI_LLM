# Testing and debugging SLua scripts

A linter reads a script; Second Life runs it. This page says what each of the
two can tell you, and what to hand to the human who will try the script.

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
