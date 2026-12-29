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

## Credits

`sluaint` is by Wens Darkheart, written with AI coding assistants. It depends on
two projects, both from Linden Lab:
[SLua](https://github.com/secondlife/slua) and
[lsl-definitions](https://github.com/secondlife/lsl-definitions).

## Special thanks

**SLua and its documentation**

- **Harold Cindy** and the SLua team at Linden Lab, for
  [SLua](https://github.com/secondlife/slua). The compiler, the type checker and
  the virtual machine in `sluaint` are theirs.
- **Suzanna Linn**, for [the SLua guide](https://suzanna-linn.github.io/slua/).
  Its page on [line numbers](https://suzanna-linn.github.io/slua/linenumbers)
  describes the memory trap that `W4001` finds.
- The people who write
  [lsl-definitions](https://github.com/secondlife/lsl-definitions):
  [**Tapple Gao**](https://github.com/tapple),
  [**Suzanna Linn**](https://github.com/Suzanna-Linn), **Rider Linden**,
  **Harold Cindy**, [**WolfGang**](https://github.com/WolfGangS),
  [**Martin "Nexii" Pitt**](https://github.com/Martin-Pitt),
  [**gwigz**](https://github.com/gwigz) and
  [the others](https://github.com/secondlife/lsl-definitions/graphs/contributors).
  What `sluaint` knows about each function comes from them.
- Linden Lab, for [its SLua guide](https://create.secondlife.com/script/learn-lua/)
  ([source](https://github.com/secondlife/create)) and for the
  [Visual Studio Code extension](https://github.com/secondlife/sl-vscode-plugin).
  `sluaint` puts a script and its `require` modules together the way it does.
- The authors of the
  [Second Life Wiki](https://wiki.secondlife.com/wiki/LSL_Portal), for the notes
  that `sluaint --doc --notes` shows.

**Ideas**

- **Janet Rossini**, for [the articles](https://janetrossini.github.io/) on
  programming in SLua. They gave the idea of `E1108`, and of testing scripts split
  in several files.
- The authors of `lslint`, the linter for LSL: [**pclewis**](https://github.com/pclewis/lslint),
  then [**Makopo**](https://github.com/Makopo/lslint) and its contributors.
  `sluaint` follows its model.

**The scripts it is tested on**

The linter is run on published scripts, to check that it reports real mistakes and
nothing else. It does not need them to work. `sluaint --doc --examples` quotes some
of them, with the name of the author.

- **Suzanna Linn**, for
  [the examples of the SLua guide](https://github.com/Suzanna-Linn/slua)
- **Martin "Nexii" Pitt**, for
  [NexiiText5](https://github.com/Martin-Pitt/NexiiText5), which writes text on
  prims
- **Liam Hoffen**, for
  [slua-text-on-prim](https://github.com/LiamHoffen/slua-text-on-prim), text on mesh
  prims
- **A-Salyx**, for
  [a notecard reader](https://github.com/A-Salyx/SLua-Read-Notecard-Sync-Prototype)
- **beachsoft02**, for
  [another notecard reader](https://github.com/beachsoft02/read_from_notebook_slua)
- **Five**, for [rezless](https://github.com/i-doll/rezless), a test framework for
  Second Life scripts

**What SLua itself is made of**

- [Luau](https://github.com/luau-lang/luau), by Roblox and its contributors, and
  [Lua](https://www.lua.org), by the team at PUC-Rio
- [Lua CJSON](https://github.com/mpx/lua-cjson), by **Mark Pulford**;
  [Eris](https://github.com/fnuecke/eris), by **Florian Nuecke**; the
  [Apache Portable Runtime](https://apr.apache.org); and
  [Mono](https://github.com/mono/mono)

[Sources](https://github.com/MrWENS69/DARK_SLUA_AI_LLM/wiki/Sources) says what is
used from each. Is somebody missing?
[Open an issue](https://github.com/MrWENS69/DARK_SLUA_AI_LLM/issues).

## License

Apache License 2.0. Some folders hold the work of others, under its own license:
`src/harness/`, `definitions/`, `examples/` and `tests/corpus/`. See
[`NOTICE.md`](NOTICE.md).

Second Life and Linden Lab are trademarks of Linden Research, Inc. This project
is not affiliated with Linden Research.
