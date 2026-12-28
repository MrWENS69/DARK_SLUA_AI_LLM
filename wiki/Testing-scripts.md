# Testing scripts

`sluaint --test` runs a script outside Second Life and checks what it does:
what it says, which functions it calls, what happens when it is touched, when
a timer fires, when an answer comes back.

```sh
sluaint --test tests/              # every NAME.test.luau under tests/
sluaint --test door.test.luau      # one file
sluaint --run door.luau            # no test: start the script and say what it did
```

## What is real, what is played

The script runs in **Linden Lab's own SLua machine**: the executor and the
harness of the SLua sources `sluaint` is built from. The compiler, `LLEvents`,
`LLTimers`, the 128 KiB memory limit, the scheduler that interrupts a script,
the error messages: all of it is the real code.

What a simulator supplies around the machine is **played** by a library of
`sluaint`: every `ll` function is recorded and answered, by a small model of
the world or by a default of the right type (`0`, `""`, `false`, `NULL_KEY`,
a zero vector, an empty list), and a test replaces any answer.

Time is virtual: `test.advance(3600)` takes no hour, and a year of hourly
timers a fraction of a second.

A passing test says the logic of the script is right. It does not replace a
try in-world: permissions dialogs, physics, what other objects answer, lag.

## A first test

`door.test.luau`, next to `door.luau`:

```luau
test.case("the owner opens the door, and it closes by itself", function()
    local door = test.load("door.luau")
    door:touch(test.OWNER)
    test.equal(#door:calls("SetLocalRot"), 1, "opened")
    test.advance(11)
    test.equal(#door:calls("SetLocalRot"), 2, "closed after 10 seconds")
end)

test.case("a stranger is told no", function()
    local door = test.load("door.luau")
    door:touch(test.AVATAR)
    test.equal(door:chat()[1].text, "This door is for group members.")
end)
```

```
$ sluaint --test door.test.luau
door.test.luau: the owner opens the door, and it closes by itself: passed
door.test.luau: a stranger is told no: passed
2 test(s), 0 failure(s)
```

A failure names the test and the line of the test file:

```
door.test.luau: a stranger is told no: FAILED: door.test.luau:12: expected "No.", got "This door is for group members."
```

Exit status: 0 every test passed, 1 at least one failed, 2 nothing could be
run. `-q` shows only the failures and the summary. What a test prints is shown
under its file. `--json` gives the results as data:
`{"files": [{"path", "tests": [{"name", "passed", "message"}], "output", "error"}], "total": {"tests", "failures"}, "ok"}`.

The nine templates of the skill come with their tests, in
[`skills/slua-dev/templates/tests`](https://github.com/MrWENS69/DARK_SLUA_AI_LLM/tree/main/skills/slua-dev/templates/tests):
they are the examples to start from.

## The library

A test file is a Luau script. It has what a script has (`lljson`, `vector`,
`uuid`, every constant) and the table `test`.

**Who**: where a function takes `who`, it is an avatar of `test.avatar`, a key
(`test.OWNER`, or `test.AVATAR` for somebody else), fields such as
`{ key =, name =, group = true }`, or nothing for the owner.

### Tests

| Function | What it does |
| --- | --- |
| `test.case(name, action)` | one test. Each starts from an empty world, at the same time of the clock, and the others run whatever happens to it |
| `test.equal(actual, expected, what)` | fails unless the two are the same; tables are compared in depth, a uuid equals its text |
| `test.ok(condition, what)` | fails when the condition is false |
| `test.fails(action, text)` | the function must raise an error, whose message must contain `text` if given |
| `test.strict()` | until the end of the case, a function that returns something and that nobody plays is an error, not a default |
| `test.patience(seconds)` | how long, in real seconds, a script may take before the test says it never ends (5 by default) |
| `test.limit(seconds)` | how long, in real seconds, a test case may take before it is stopped (60 by default): the next ones still run |

### Scripts

| Function | What it does |
| --- | --- |
| `test.load(path, options)` | loads a script, named from the folder of the test file, and runs its top-level code. Options: `object` (of `test.object`), `name`, `link` (its link number, 1 by default), `memory_limit`, `expect_fault` (the top-level code is expected to fail) |
| `script:reset()` | resets it as the owner would: variables, listeners and timers are gone, the linkset data stays |
| `script:expect_fault()` | the script is expected to fail: the test goes on, and `script.fault` (`kind`, `text`) tells why |
| `script:memory()` | the bytes the script uses, as the machine counts them |
| `script.printed` | what it printed, line by line |
| `script.dead` | true after `ll.Die()` |
| `script.resets` | how many times it was reset |

### Events

| Function | What it does |
| --- | --- |
| `script:touch(who)` | a click: `touch_start`, `touch`, `touch_end`. Fields: `face`, `st`, `uv`, `pos`, `link`... Several arguments, several people at once |
| `script:collide(who)` | `collision_start`, `collision`, `collision_end` |
| `script:detected(event, who)` | one event that carries who did it |
| `script:hear(channel, message, who)` | something said on a channel, for this script. Delivered only if it listens for it, as in-world; returns whether it was |
| `test.say(channel, message, who)` | the same for every script, twenty metres around the avatar; returns how many heard it |
| `test.click(button, who)` | a button of the dialog the avatar has on the screen. It must be one of its buttons; returns whether a script was still listening |
| `test.enter(text, who)` | the text box the avatar has on the screen, filled in |
| `script:grant(permissions)` | answers a permission request: what was asked for, or the mask given |
| `test.permissions(answer)` | answers them all from here on: `true`, `false`, or a function of the agent and the mask |
| `script:attach(who, point)` | worn by the avatar |
| `script:detach()` | taken off |
| `script:rez(parameter, text)` | rezzed again, with a start parameter and a start string |
| `script:changed(flags)` | `script:changed(CHANGED_INVENTORY)`; a new region or its restart takes the URLs away |
| `script:pay(amount, who)` | the object is paid |
| `script:request(method, body, options)` | a request to the URL the script asked for. Options: `path`, `query`, `headers`. Returns the key of the request, and the answer: `status`, `body`, `content_type` |
| `script:post(event, ...)` | any event, with the arguments of its handler: `script:post("control", test.OWNER, CONTROL_FWD, CONTROL_FWD)`. The name and the arguments are checked |
| `test.advance(seconds)` | lets time pass: the clock goes from one timer to the next, each fires at the time it was set for |
| `test.time()` | the virtual clock |
| `test.respond(request, status, body, metadata)` | the answer to an HTTP request the script made |
| `test.http(handler)` | answers them all from here on: a function of the request that returns the status and the body |

`attach`, `rez`, `changed` and `pay` reach every script of the object.

### What a script did, checked

A check that fails says what happened instead: `door.luau did not say
"open"; it said OwnerSay "locked"`.

| Function | What it checks |
| --- | --- |
| `script:expect_said(text, options)` | it said something that contains the text. Options: `channel`, `to`, `how` (`"Say"`, `"OwnerSay"`, `"debug"`...), `exact = true` |
| `script:expect_not_said(text, options)` | it did not |
| `script:expect_dialog(options)` | an avatar has a dialog of the script on the screen. Options: `to`, `text`, `buttons`. Returns the dialog |
| `script:expect_no_dialog(who)` | the avatar has none |
| `script:expect_call(name, ...)` | it called an `ll` function, with these first arguments if they are given. Returns the call |
| `script:expect_no_call(name)` | it never did |
| `script:expect_listening(channel)` | it has a listener, on that channel if it is given |
| `script:expect_no_listener()` | it has none left |
| `script:expect_request(options)` | it sent an HTTP request. Options: `url`, `method`, `body`. Returns the request |
| `script:expect_no_request()` | it sent none |
| `script:expect_message(options)` | it sent a link message. Options: `num`, `text`, `id`, `link` |

### What a script did, read

| Function | What it gives |
| --- | --- |
| `script:calls(name)` | its calls to an `ll` function, oldest first: `script:calls("SetText")[1].args` |
| `test.calls(name)` | the same for every script |
| `script:chat()` | what it said: `{ how = "Say", channel = 0, text = "...", to = key }`. What the simulator shouts about a wrong call is there too, with `how = "debug"` |
| `test.chat()` | the same for every script |
| `test.dialog(who)` | the dialog on the screen of an avatar: `script`, `text`, `buttons`, `channel`, `textbox`, or `nil` |
| `test.requests()` | the HTTP requests: `script`, `id`, `url`, `method`, `headers`, `mimetype`, `body`, `response`, and `parameters`, what the script wrote |
| `test.data(object)` | the linkset data, by name; a test may write to it before loading a script |

### The world

| Function | What it does |
| --- | --- |
| `test.avatar(name, fields)` | somebody in the region: `test.avatar("Jane Doe", { pos = vector(130, 128, 25) })`. Fields: `key`, `username`, `display_name`, `group`, `pos`, `online` |
| `test.object(fields)` | another object, for `test.load`. Fields: `key`, `name`, `desc`, `owner`, `group`, `pos`, `rot`, `scale`, `prims`. Without fields, the object the scripts are in by default: `test.object().desc = "debug"` |
| `test.objects()` | every object, with the ones the scripts rezzed |
| `test.prim(link, object)` | a prim of an object: what it looks like, read and changed. The root of the default object without arguments. The object must have that many prims: `test.object().prims = 2`. Fields: see below |
| `prim:set(rules)` | writes parameters, with the lists of `ll.SetLinkPrimitiveParamsFast`: `test.prim(2):set({ PRIM_GLOW, 0, 0.5 })` |
| `prim:get(params)` | reads parameters, as `ll.GetLinkPrimitiveParams` does: `test.prim(2):get({ PRIM_POINT_LIGHT })` |
| `test.notecard(name, content, options)` | puts a notecard in the object: text, or a table of lines. Options: `object`, `cached` |
| `test.item(name, kind, options)` | puts another item in it: `test.item("ball", INVENTORY_OBJECT)` |
| `test.stub(name, answer)` | the answer of an `ll` function, for every script: a value, or a function of the script and of the arguments. A function the machine computes itself cannot be replaced, and the test is told so |
| `script:stub(name, answer)` | the same for one script |

### What a prim looks like

`test.prim(link)` has the fields `key`, `name`, `desc`, `pos` and `rot` (from
the root for a child prim, in the region for the root), `scale`, `text`,
`text_color`, `text_alpha`, `sides` and `faces`. The faces count **from 0**, in
SLua too: `faces[0]` is the first one, with `color`, `alpha`, `texture`,
`repeats`, `offsets`, `rotation`, `fullbright`, `glow`, `shiny` and `bump`.
Every other parameter goes through `prim:set` and `prim:get`.

```luau
test.case("the lamp turns red when it is off", function()
    test.object().prims = 2
    local lamp = test.load("lamp.luau")
    lamp:touch()
    test.equal(test.prim().faces[0].color, vector(1, 0, 0))
    test.equal(test.prim(2):get({ PRIM_FULLBRIGHT, 0 }), { false })
end)
```

- **One state**, whichever function wrote it: `ll.SetColor`, `ll.SetLinkAlpha`,
  `ll.SetText`, `ll.SetScale`, `ll.SetPrimitiveParams`, `llprim.ParamSetter`...
- **Kept as in-world**: values are clamped to the limits of Linden Lab's
  definitions; a color, an alpha and a glow are stored on 8 bits, so 0.5 comes
  back as 128/255; `ALL_SIDES` reads the mean of a color or of an alpha;
  physics, phantom and temporary belong to the whole object, and a physical
  prim keeps its size.
- **A new prim** is a wooden box of half a metre with six white faces and the
  default texture, as the viewer of Linden Lab makes it, and an empty white
  hover text. For a mesh or another shape, say how many faces it has:
  `test.object().sides = 8`.
- **A list that is not right** stops the script, with the number of the rule
  and what it lacks: `rule 1, PRIM_COLOR, lacks its alpha, a number`.
- **What nobody can know** stops it too, with its name: the light of a prim
  that nothing lit, `PRIM_ROTATION` written on a child prim (Linden Lab calls
  it broken), one value for faces that differ. The test gives the answer with
  `prim:set`.

## What the world plays by itself

| Area | What happens |
| --- | --- |
| Chat | heard by the scripts of the other objects that listen for it, 10, 20 or 100 metres around, never by the object that speaks. 65 listeners at most; the same filter twice is one listener |
| Dialogs | shown to the avatar, and refused with the message of the simulator when the text is empty or too long, with more than 12 buttons, or with a label over 24 bytes |
| Timers | `LLTimers` on the virtual clock, each timer at the time it was set for, and a script gets its timer event once a frame at most (45 frames a second); `llcompat.SetTimerEvent` for ported scripts |
| Clock | `os.time`, `os.date`, `os.clock` and the `ll` functions read the virtual clock. `ll.Sleep` moves it, and so does a function that makes the script wait: `ll.SetPos` 0.2 second, `ll.InstantMessage` 2, as the definitions say |
| Objects | name, description, position, rotation and size, which a script changes and reads back, prim by prim; `ll.GetObjectDetails`, `ll.SetStatus` |
| Look | color, texture, glow, hover text and the `PRIM_*` parameters of each prim and each face, with the link numbers and the `LINK_*` flags |
| Avatars | names, group, position and presence, `ll.RequestAgentData` and the other lookups |
| Scripts of one object | `ll.MessageLinked` by link number, `ll.ResetOtherScript`, `ll.SetScriptState`; `ll.ResetScript` runs the script again, `ll.Die` ends every script of the object. The link number is 0 in an object of one prim |
| Inventory | counted, named, removed. `ll.GetNotecardLineSync` answers `NAK` for a notecard no script has read yet, unless it was put there with `cached = true` |
| Rezzing | `ll.RezObject` and `ll.RezObjectWithParams` create the object when it is in the inventory, with its start parameter |
| Sensors | avatars and objects in range and in the arc, nearest first, eight at most |
| HTTP | 25 requests in 20 seconds for an object, then `NULL_KEY`; a body cut at 2048 bytes or at the length asked for; the answer reaches every script of the prim. A URL is granted through `http_request`, with its headers and its content type |
| Permissions and attachments | asked, granted by the test, read back |
| Linkset data | shared by the scripts and kept across a reset, protected entries, 128 KiB, regular expressions, a `linkset_data` event for every change |
| Indexes | `ll` counts from 1, refuses 0 with the error of the machine and answers `nil` when nothing is found; `llcompat` counts from 0 and answers -1 |
| Random numbers | drawn, and the same at every run |

A function that only computes a result gives the right one. Part of them is
the real code of the machine (`ll.GetSubString`, `ll.ListFindList`,
`ll.ParseString2List`, `ll.VecDist`...); the others (`ll.SubStringIndex`,
`ll.ListSort`, the JSON, base64 and hash functions...) are computed by the
library, and a few that nobody describes well enough (`ll.XorBase64Strings`)
fail with their name until the test gives the answer.
The order of `ll.ListSort` on a list that mixes types is a best guess.

Every other function is recorded and answers a default of its type, `0`, `""`,
`false`, `NULL_KEY`, until a test says otherwise. There is no physics, no
land, no money, and nothing is drawn: a test reads that a face is red, not
that it can be seen. Particles, texture animations and media are recorded
only.
`test.strict()` turns these defaults into errors.

## Scripts split in several files

SLua has no `require` in-world: the VS Code extension of Linden Lab writes the
modules into the script before upload. `--test` and `--run` do the same, with
what that extension writes, so a script that uses `require` runs as it is.

- The path is relative to the file that requires: `require("helper.luau")`,
  with or without `./` and the extension; a folder stands for its `init.luau`;
  `@name/...` is an alias of a `.luaurc`, in the folder of the file or above.
- A module is loaded once and shared by the files that require it.
- A module has globals of its own: what it assigns without `local` is not seen
  by the script, nor the other way round.
- Five levels at most, and no circle. An error names the module and its line.

The checker follows the same paths, with the types of the modules.

## When a script goes wrong

The machine stops it, and the test fails with its message:

| What happened | What the test sees |
| --- | --- |
| a runtime error | `door.luau failed: ... passed 0 when a 1-based index was expected`, with the traceback |
| too much memory | a fault of kind `out_of_memory` |
| a loop that never ends | `door.luau is still running after 5 seconds: a loop that never ends?` |
| a script that does not compile | the message of the compiler, with the line |

With `script:expect_fault()`, the fault is read instead of failing the test.
