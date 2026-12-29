# sluaint

`sluaint` is a linter for Second Life **SLua** scripts (Server Lua, the
Luau-based language of Second Life). It reads a script without running it and
lists every mistake with its line, its column and a code, offline and in a
few milliseconds. `sluaint --test` then runs the script, in Linden Lab's own
SLua virtual machine, under tests that send it events and check what it does.

It is built from the sources of the SLua compiler and virtual machine that
Linden Lab publishes, with Linden Lab's own definitions of the Second Life
library inside: it parses, compiles and type-checks a script the way Second
Life does, then checks what only Second Life makes wrong. It is made for the
people who write SLua with an AI coding assistant, and for the assistants
themselves.

```
$ sluaint door.luau
door.luau:2:16: error: [E1101] 'FALSE' is not defined: SLua has no TRUE and FALSE, write true or false
door.luau:5:5: error: [E1101] 'llSay' is not defined: SLua functions live in the ll table, write ll.Say
door.luau:5:47: error: [E1104] index 0 does not exist: ll.DetectedName counts from 1 in SLua (1 is the first element, -1 the last)
door.luau:9:13: error: [E1106] 'touch_strat' is not an SLua event; did you mean 'touch_start'?
1 file(s), 4 error(s), 0 warning(s) -> FAIL
```

## Start here

1. [Installation](Installation): one command, nothing to compile.
2. [Using sluaint](Using-sluaint): the command line, the report, the offline reference.
3. [Diagnostic codes](Diagnostic-codes): what each code means and what to do about it.
4. [Testing scripts](Testing-scripts): run a script in Linden Lab's SLua machine and check what it does.
5. [From LSL to SLua](From-LSL-to-SLua): the LSL habits that compile and then fail.
6. [AI assistants](AI-assistants): the skill that makes an assistant write SLua that works.
7. [Staying current](Staying-current): how `sluaint` follows SLua while it is in beta.
8. [Contributing](Contributing): reporting a wrong diagnostic, adding a rule.

## Who it owes

`sluaint` is built from the open sources of SLua, by Harold Cindy and the SLua
team at Linden Lab, and from the definitions that Linden Lab and residents write
together. It is tested on the scripts of Suzanna Linn's guide, of Martin "Nexii"
Pitt, Liam Hoffen, A-Salyx, beachsoft02 and Five, and two of its features come
from the articles of Janet Rossini. The
[special thanks](https://github.com/MrWENS69/DARK_SLUA_AI_LLM#special-thanks)
say what each of them brought, and
[`NOTICE.md`](https://github.com/MrWENS69/DARK_SLUA_AI_LLM/blob/main/NOTICE.md)
says what is used and under which license.

The source, the issues and the releases are in the
[repository](https://github.com/MrWENS69/DARK_SLUA_AI_LLM). Classic LSL has
its own checker in the sibling project
[DARK_LSL_AI_LLM](https://github.com/MrWENS69/DARK_LSL_AI_LLM).
