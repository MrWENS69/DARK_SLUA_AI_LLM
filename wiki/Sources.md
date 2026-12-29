# Sources

What `sluaint` uses from others, and what for. The licenses and the copyright
notices are in
[`NOTICE.md`](https://github.com/MrWENS69/DARK_SLUA_AI_LLM/blob/main/NOTICE.md).

## In the program

| Source | What is used |
| --- | --- |
| [secondlife/slua](https://github.com/secondlife/slua), Linden Lab | the parser, the compiler, the type checker and the virtual machine. The build downloads them; this project is not a fork. Two files are copied, in `src/harness/`: the test bench that `--test` runs on |
| [secondlife/lsl-definitions](https://github.com/secondlife/lsl-definitions), Linden Lab and residents | the functions, the events, the constants and the types |
| [luau-lang/luau](https://github.com/luau-lang/luau), Roblox and contributors | the language SLua is made from. It comes with the SLua sources. The `W30NN` warnings are Luau's |
| [secondlife/create](https://github.com/secondlife/create), Linden Lab | the notes that `--doc --notes` shows. They come from the Second Life Wiki |
| [secondlife/sl-vscode-plugin](https://github.com/secondlife/sl-vscode-plugin), Linden Lab | the way a script and its `require` modules are put in one file |

The SLua virtual machine itself holds Lua CJSON by Mark Pulford, Ares by Harold
Cindy (after Eris by Florian Nuecke), parts of the Apache Portable Runtime and
of Mono, and writes numbers with the Schubfach algorithm of Raffaello Giulietti.

## In the tests

The linter is run on more than 200 published scripts at every change, to check
that it reports real mistakes and nothing else. They are test data: `sluaint`
does not depend on them. `--doc --examples` quotes some lines of them, with the
author and the license.

| Source | What it is |
| --- | --- |
| [secondlife/create](https://github.com/secondlife/create) | the examples of Linden Lab's SLua guide |
| [Suzanna-Linn/slua](https://github.com/Suzanna-Linn/slua) | the examples of Suzanna Linn's SLua guide |
| [secondlife/slua](https://github.com/secondlife/slua) | the test scripts of the SLua machine |
| [Martin-Pitt/NexiiText5](https://github.com/Martin-Pitt/NexiiText5) | a library that writes text on prims, by Martin "Nexii" Pitt |
| [LiamHoffen/slua-text-on-prim](https://github.com/LiamHoffen/slua-text-on-prim) | text on mesh prims, by Liam Hoffen |
| [A-Salyx/SLua-Read-Notecard-Sync-Prototype](https://github.com/A-Salyx/SLua-Read-Notecard-Sync-Prototype) | a notecard reader, by A-Salyx |
| [beachsoft02/read_from_notebook_slua](https://github.com/beachsoft02/read_from_notebook_slua) | a notecard reader, by beachsoft02 |
| [i-doll/rezless](https://github.com/i-doll/rezless) | the examples of a test framework, by Five |

## Where the rules come from

- Linden Lab's [SLua guide](https://create.secondlife.com/script/learn-lua/)
  and the source code of SLua.
- [Suzanna Linn's SLua guide](https://suzanna-linn.github.io/slua/). Its page on
  [line numbers](https://suzanna-linn.github.io/slua/linenumbers) describes the
  memory trap that `W4001` finds.
- [Janet Rossini's articles](https://janetrossini.github.io/). They gave the
  idea of `E1108`, and of running scripts split in several files. No code comes
  from there.
- The [LSL Portal](https://wiki.secondlife.com/wiki/LSL_Portal) of the Second
  Life Wiki. `sluaint --doc` links to the page of each function.

The project follows the model of `lslint`, the linter for LSL, by
[pclewis](https://github.com/pclewis/lslint), then
[Makopo](https://github.com/Makopo/lslint) and its contributors.
