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
| The examples of Linden Lab's guide and of Suzanna Linn's guide, and community scripts | every week | the reports of `sluaint` on these 230 scripts are compared with the previous ones |

Each update is a pull request that says what it does: nothing `sluaint`
reports changed, the reports changed (with the difference), or it needs work.

## How it reaches you

Once an update of the definitions or of the engine is merged, a new release
is published by itself as the next patch version (`0.1.0`, then `0.1.1`...).
With the launcher (`uvx`, `pipx`) there is nothing to do: at most once a day
it looks for a new release and replaces its cached binary.

With a binary you downloaded yourself, take the new one from the
[releases](https://github.com/MrWENS69/DARK_SLUA_AI_LLM/releases).

`sluaint -V` says what a binary was built from:

```
$ sluaint -V
sluaint 0.1.0
engine: secondlife/slua 4dcf1edddc97901f5abc67683461d96fca81eced (Luau 0.751)
definitions: secondlife/lsl-definitions 680dd394246e35e014c55ead55dc192022c837d9
```

## What keeps it right

- **The facts behind the rules are checked.** Every rule that says something
  about the runtime (0 as an index is an error, an unknown event name is
  refused...) records the file and the lines of Linden Lab's sources that say
  so. An update that changes one of them fails, with the name of the rule to
  review, and is never merged by itself.
- **A gutted update is refused.** If the new definitions hold much less than
  the current ones, the format changed: nothing is written until a person
  reads it.
- **Real code is the witness.** The reports on the 230 third-party scripts
  are part of the tests.

## When SLua and sluaint disagree

If a script that works in-world is reported, or a script that fails is not,
[open an issue](https://github.com/MrWENS69/DARK_SLUA_AI_LLM/issues) with the
smallest script that shows it and the output of `sluaint -V`.
