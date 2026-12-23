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
run. `--json` gives the results as data, `-q` only the failures and the
summary. What a test prints is shown under its file.

The nine templates of the skill come with their tests, in
[`skills/slua-dev/templates/tests`](https://github.com/MrWENS69/DARK_SLUA_AI_LLM/tree/main/skills/slua-dev/templates/tests):
they are the examples to start from.

## The library

A test file is a Luau script. It has what a script has (`lljson`, `vector`,
`uuid`, every constant) and the table `test`.

### Tests

| Function | What it does |
| --- | --- |
| `test.case(name, action)` | one test. Each starts from an empty world, and the others run whatever happens to it |
| `test.equal(actual, expected, what)` | fails unless the two are the same; tables are compared in depth, a uuid equals its text |
| `test.ok(condition, what)` | fails when the condition is false |
| `test.fails(action, text)` | the function must raise an error, whose message must contain `text` if given |
| `test.patience(seconds)` | how long, in real seconds, a script may take before the test says it never ends (5 by default) |
| `test.limit(seconds)` | how long, in real seconds, a test case may take before it is stopped (60 by default): the next ones still run |

### Scripts

| Function | What it does |
| --- | --- |
| `test.load(path, options)` | loads a script, named from the folder of the test file, and runs its top-level code. Options: `name`, `link` (its link number, 1 by default), `memory_limit`, `expect_fault` (the top-level code is expected to fail) |
| `script:reset()` | resets it as the owner would: variables, listeners and timers are gone, the linkset data stays |
| `script:expect_fault()` | the script is expected to fail: the test goes on, and `script.fault` (`kind`, `text`) tells why |
| `script:memory()` | the bytes the script uses, as the machine counts them |
| `script.printed` | what it printed, line by line |
| `script.dead` | true after `ll.Die()` |
| `script.resets` | how many times it was reset |

### Events

| Function | What it does |
| --- | --- |
| `script:touch(who)` | a `touch_start`. `who` is a key, or fields: `{ key =, name =, group = true, face = 2, pos =, link = }`. Several arguments, several touches |
| `script:detected(event, who)` | the same for any event that carries who did it: `collision_start`, `sensor`... |
| `script:hear(channel, message, from)` | something said on a channel. Delivered only if the script listens for it, as in-world; returns whether it was |
| `script:grant(permissions)` | answers a permission request: what was asked for, or the mask given |
| `script:attach(avatar, point)` | worn by the owner, or by the avatar given |
| `script:detach()` | taken off |
| `script:request(method, body)` | a request to the URL the script asked for; returns the key the script answers to |
| `script:post(event, ...)` | any event, with the arguments of its handler: `script:post("changed", CHANGED_OWNER)`. The name and the arguments are checked |
| `test.advance(seconds)` | lets time pass: the clock goes from one timer to the next, each fires at the time it was set for |
| `test.time()` | the virtual clock |
| `test.respond(request, status, body, metadata)` | the answer to an HTTP request the script made |

### What the script did

| Function | What it gives |
| --- | --- |
| `script:calls(name)` | its calls to an `ll` function, oldest first: `script:calls("SetText")[1].args` |
| `test.calls(name)` | the same for every script |
| `script:chat()` | what it said: `{ how = "Say", channel = 0, text = "...", to = key }` for `Say`, `Whisper`, `Shout`, `RegionSay`, `RegionSayTo`, `OwnerSay`, `InstantMessage` |
| `test.requests()` | the HTTP requests: `{ script, id, url, parameters, body }`. `parameters` is what the script wrote, a list or a dictionary: `request.parameters.method` |
| `test.data()` | the linkset data, by name; a test may write to it before loading a script |

### The world

| Function | What it does |
| --- | --- |
| `test.stub(name, answer)` | the answer of an `ll` function, for every script: a value, or a function of the script and of the arguments. `test.stub("GetObjectDesc", "debug")`. A function the machine computes itself cannot be replaced, and the test is told so |
| `script:stub(name, answer)` | the same for one script |
| `test.notecard(name, content)` | puts a notecard in the object: text, or a table of lines |

`test.OWNER`, `test.AVATAR` (somebody else) and `test.OBJECT` are the keys
the world answers with.

## What the world plays by itself

| Area | What happens |
| --- | --- |
| Chat | everything said is recorded; `ll.Listen`, `ll.ListenRemove` and `ll.ListenControl` are real filters for `script:hear`. What a script says is not carried to the other scripts of the test: say it to them with `script:hear` |
| Timers | `LLTimers` on the virtual clock, each timer at the time it was set for, and a script gets its timer event once a frame at most (45 frames a second); `llcompat.SetTimerEvent` for ported scripts; `ll.Sleep` moves the clock; `ll.GetTime` counts from the start of the script |
| Scripts of one object | `ll.MessageLinked` delivers `link_message` to the scripts loaded in the test, by link number |
| Notecards | `ll.GetNotecardLine`, `ll.GetNumberOfNotecardLines` and `ll.GetNotecardLineSync` read what `test.notecard` put there, through `dataserver` |
| HTTP | `ll.HTTPRequest` is recorded and answered with `test.respond`; `ll.RequestURL` grants a URL through `http_request` |
| Permissions and attachments | `ll.RequestPermissions`, `ll.GetPermissions`, `ll.GetAttached`, with `script:grant` and `script:attach` |
| Storage | the linkset data, shared by the scripts and kept across a reset, with a `linkset_data` event for every change |
| Indexes | `ll` counts from 1, refuses 0 with the error of the machine and answers `nil` when nothing is found; `llcompat` counts from 0 and answers -1 |
| Clock | `os.time`, `os.date`, `os.clock`, `ll.GetTime` and `ll.GetUnixTime` read the virtual clock |
| Random numbers | drawn, and the same at every run |
| The script itself | `ll.ResetScript` runs the script again, `ll.Die` ends it |

A function that only computes a result gives the right one. Part of them is
the real code of the machine; the others (`ll.SubStringIndex`, `ll.ListSort`,
`ll.ParseString2List`, the JSON, base64 and hash functions...) are computed by
the library, and a few that nobody describes well enough
(`ll.XorBase64Strings`) fail with their name until the test gives the answer.
The order of `ll.ListSort` on a list that mixes types is a best guess.

Everything else answers its default until a test says otherwise: there is no
physics, no inventory but notecards, no other object, no money.

## When a script goes wrong

The machine stops it, and the test fails with its message:

| What happened | What the test sees |
| --- | --- |
| a runtime error | `door.luau failed: ... passed 0 when a 1-based index was expected`, with the traceback |
| too much memory | a fault of kind `out_of_memory` |
| a loop that never ends | `door.luau is still running after 5 seconds: a loop that never ends?` |
| a script that does not compile | the message of the compiler, with the line |

With `script:expect_fault()`, the fault is read instead of failing the test.
