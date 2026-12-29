# How it checks

`sluaint` compiles the script with the SLua compiler, checks its types against
Linden Lab's definitions, then applies rules that only make sense in Second
Life. Each of these rules comes from something read in the SLua sources, in the
definitions or in Linden Lab's guide. When that cannot be verified, there is no
rule.

[Diagnostic codes](Diagnostic-codes) lists them all.

## What it does not report

Some code looks wrong and is not. `sluaint` leaves it alone:

- **A string given where a `uuid` is expected.** The type checker objects, but
  SLua converts it.
- **A global used in a function that is defined above it.** The function may run
  later, when the global exists. Only top-level code that reads it too early is
  reported (`E1105`).
- **A test on a variable or a table field**, like `if cache[key] then`. It can be
  `nil` even when its type says otherwise. `W4004` only looks at a test made
  directly on the result of a call or of an operator.
- **A missing handler, when another script may have it.** The answer to
  `ll.HTTPRequest` or `ll.GetNotecardLine` reaches every script of the prim. The
  same goes for a script that computes the names of its events.

## The line-number memory trap

`W4001` reports a script that loses memory because of long comments or long
strings.

SLua remembers the source line of every instruction, to name it in an error.
This takes one byte per instruction, plus four bytes for each group of
instructions. All the groups of a function have the same size, and a group
cannot cover more than 255 lines. When two instructions of a function are
further apart than that, each instruction gets a group of its own, and costs
five bytes instead of one.

Three hundred lines of comments at the top of a script are enough. The fix is to
move the long block out of the function, or to keep the top level of the script
short.

`sluaint` does not estimate this. It compiles the script and reads the table that
SLua builds. On the
[example script of Suzanna Linn's guide](https://suzanna-linn.github.io/slua/linenumbers),
which loses 5,364 bytes in Second Life, it finds the same 5,364 bytes.
