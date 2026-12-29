# sluaint

A linter for Second Life **SLua** scripts. It reads a script, lists the
mistakes, and says what to write instead. It can also run the script outside
Second Life, so that you can test it.

It uses the compiler and the type checker of SLua, and Linden Lab's own list of
functions, events and constants. It works offline, on Linux, macOS and Windows.

## Example

`door.luau`, ported from LSL too fast:

```luau
function touch_start(total)
    llSay(0, "Touched by " .. ll.DetectedName(0))
    ll.SetTimerEvent(10)
end
```

```
$ sluaint door.luau
door.luau:1:10: warning: [W4006] function 'touch_start' is never called: SLua does not call a function because of its name. Register it: LLEvents:on("touch_start", touch_start)
door.luau:2:5: error: [E1101] 'llSay' is not defined: SLua functions live in the ll table, write ll.Say
door.luau:2:31: warning: [W3022] Member 'll.DetectedName' is deprecated, use 'getName' instead
door.luau:2:47: error: [E1104] index 0 does not exist: ll.DetectedName counts from 1 in SLua (1 is the first element, -1 the last)
door.luau:3:5: error: [E1103] ll.SetTimerEvent was removed from SLua: use LLTimers:every(seconds, handler) or LLTimers:once(seconds, handler) (llcompat.SetTimerEvent keeps the LSL behaviour)
1 file(s), 3 error(s), 2 warning(s) -> FAIL
```

## Install

With [uv](https://docs.astral.sh/uv/), on any system:

```sh
uv tool install git+https://github.com/MrWENS69/DARK_SLUA_AI_LLM
```

With Homebrew, on macOS or Linux:

```sh
brew install MrWENS69/tap/sluaint-llm
```

With Scoop, on Windows:

```sh
scoop bucket add mrwens69 https://github.com/MrWENS69/scoop-bucket
scoop install mrwens69/sluaint-llm
```

To try it without installing anything:

```sh
uvx --from git+https://github.com/MrWENS69/DARK_SLUA_AI_LLM sluaint script.luau
```

You can also download the program from the
[releases](https://github.com/MrWENS69/DARK_SLUA_AI_LLM/releases).

## Use

```sh
sluaint script.luau            # check a script, or a folder
sluaint --strict script.luau   # warnings fail too
sluaint --doc ll.HTTPRequest   # look up a function, an event or a constant
sluaint --run script.luau      # run a script and see what it does
sluaint --test tests/          # run the tests of your scripts
```

## Documentation

Everything else is in the
[wiki](https://github.com/MrWENS69/DARK_SLUA_AI_LLM/wiki):

- [Using sluaint](https://github.com/MrWENS69/DARK_SLUA_AI_LLM/wiki/Using-sluaint): the options and the reports
- [Diagnostic codes](https://github.com/MrWENS69/DARK_SLUA_AI_LLM/wiki/Diagnostic-codes): what each code means and how to fix it
- [Testing scripts](https://github.com/MrWENS69/DARK_SLUA_AI_LLM/wiki/Testing-scripts): how to write a test
- [From LSL to SLua](https://github.com/MrWENS69/DARK_SLUA_AI_LLM/wiki/From-LSL-to-SLua): what changes when you port a script
- [AI assistants](https://github.com/MrWENS69/DARK_SLUA_AI_LLM/wiki/AI-assistants): how to make an assistant use it
- [Staying current](https://github.com/MrWENS69/DARK_SLUA_AI_LLM/wiki/Staying-current): SLua is in beta, and `sluaint` follows its changes every day

For classic LSL, see
[DARK_LSL_AI_LLM](https://github.com/MrWENS69/DARK_LSL_AI_LLM).

## Special thanks

`sluaint` is by Wens Darkheart, written with AI coding assistants. It depends on
two projects, both from Linden Lab: SLua and lsl-definitions. Thanks to:

- **Harold Cindy** and the SLua team at Linden Lab, for
  [SLua](https://github.com/secondlife/slua) and
  [its guide](https://github.com/secondlife/create)
- **Tapple Gao**, **Suzanna Linn**, **Rider Linden**, **WolfGang**,
  **Martin "Nexii" Pitt**, **gwigz** and
  [the others](https://github.com/secondlife/lsl-definitions/graphs/contributors)
  who write [lsl-definitions](https://github.com/secondlife/lsl-definitions),
  the description of every function
- **Suzanna Linn**, for [the SLua guide](https://suzanna-linn.github.io/slua/),
  which describes the memory trap that `W4001` finds
- **Janet Rossini**, for [the articles](https://janetrossini.github.io/) that
  gave the idea of `E1108` and of testing scripts split in several files
- the authors of the **Second Life Wiki**, for the notes that `--doc --notes`
  shows
- the authors of **Luau**, of **Lua** and of **lslint**

The linter is also run on published scripts, to check that it reports real
mistakes and nothing else. It does not need them to work. Some are quoted by
`--doc --examples`. Thanks to their authors: **Suzanna Linn**
([the examples of the guide](https://github.com/Suzanna-Linn/slua)),
**Martin "Nexii" Pitt**
([NexiiText5](https://github.com/Martin-Pitt/NexiiText5)), **Liam Hoffen**
([slua-text-on-prim](https://github.com/LiamHoffen/slua-text-on-prim)),
**A-Salyx**
([notecard reader](https://github.com/A-Salyx/SLua-Read-Notecard-Sync-Prototype)),
**beachsoft02**
([notecard reader](https://github.com/beachsoft02/read_from_notebook_slua)) and
**Five** ([rezless](https://github.com/i-doll/rezless)).

The full list, with what is used from each, is in
[Sources](https://github.com/MrWENS69/DARK_SLUA_AI_LLM/wiki/Sources).

## License

Apache License 2.0. Some folders hold the work of others, under its own license:
`src/harness/`, `definitions/`, `examples/` and `tests/corpus/`. See
[`NOTICE.md`](NOTICE.md).

Second Life and Linden Lab are trademarks of Linden Research, Inc. This project
is not affiliated with Linden Research.
