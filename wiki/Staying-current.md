# Staying current

SLua is still in beta: Linden Lab adds functions, renames things and changes
the runtime every few weeks. A checker that was right last month can be wrong
today. `sluaint` is built from Linden Lab's own files and follows them by
itself.

## What is followed

| What moves | Checked | What happens |
| --- | --- | --- |
| The definitions of the Second Life library, [secondlife/lsl-definitions](https://github.com/secondlife/lsl-definitions) | every day | the definitions are regenerated, `sluaint` rebuilt and tested with them |
| The compiler, the type checker and the virtual machine, [secondlife/slua](https://github.com/secondlife/slua) | every day | `sluaint` is rebuilt from the new sources and tested |
| The examples of Linden Lab's guide and of Suzanna Linn's guide, and community scripts | every week | the reports of `sluaint` on these scripts, more than 200, are compared with the previous ones |

Each update is a pull request that says what it does: nothing `sluaint`
reports changed, the reports changed (with the difference), or it needs work.

## How it reaches you

Once an update that follows a change at Linden Lab is merged, a new release is
published by itself as the next patch version (`0.4.2`, then `0.4.3`...). What
`sluaint` itself brings, a new rule for instance, comes in the same series of
versions.

With `uv` or `pipx` there is nothing to do: at most once a day the launcher
looks for a new release and replaces its cached binary. Homebrew and Scoop
have it a few hours later: `brew upgrade`, `scoop update sluaint-llm`. With a
binary you downloaded yourself, take the new one from the
[releases](https://github.com/MrWENS69/DARK_SLUA_AI_LLM/releases).

`sluaint -V` says what a binary was built from, for instance:

```
$ sluaint -V
sluaint 0.4.2
engine: secondlife/slua 09189724ce3de9cd6aa88581d0ca6af45e89383e (Luau 0.751)
definitions: secondlife/lsl-definitions 680dd394246e35e014c55ead55dc192022c837d9
```

## What is checked before an update

- **The rules.** Each rule about the behaviour of SLua records the lines of
  Linden Lab's source code it relies on. When an update changes one of them, it
  waits for somebody to review the rule.
- **The size of the definitions.** When the new ones hold much less than the
  current ones, their format has probably changed. Nothing is written.
- **The reports on real scripts.** The tests compare what `sluaint` says of more
  than 200 published scripts. When an update of SLua changes a report, it waits
  for somebody to read it.

Updates that change nothing of this are merged and published without anybody.

`--test` runs scripts on Linden Lab's test bench, which is not part of the
language and changes often. `sluaint` keeps its own copy of it, so that a change
there does not hold back the rest.

## Trying a version that is not out yet

To check scripts against another version of the definitions, a branch of
lsl-definitions for instance, get them with the tools of the
[repository](https://github.com/MrWENS69/DARK_SLUA_AI_LLM) and name the folder:

```sh
python tools/update_definitions.py --ref some-branch --out /tmp/next
sluaint --definitions=/tmp/next script.luau
sluaint --definitions=/tmp/next --doc ll.SomethingNew
```

`sluaint` refuses definitions whose format it does not know.

## When SLua and sluaint disagree

If a script that works in-world is reported, or a script that fails is not,
[open an issue](https://github.com/MrWENS69/DARK_SLUA_AI_LLM/issues) with the
smallest script that shows it and the output of `sluaint -V`.
