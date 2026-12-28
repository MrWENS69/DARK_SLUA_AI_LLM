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

## What keeps it right

- **The facts behind the rules are checked.** Every rule that says something
  about the runtime (0 as an index is an error, an unknown event name is
  refused...) records the file and the lines of Linden Lab's sources that say
  so. An update that changes one of them fails, with the name of the rule to
  review, and is never merged by itself.
- **What is not the language does not get in the way.** The test bench of the
  SLua sources, which `sluaint --test` runs scripts on, is rewritten often:
  `sluaint` keeps the copy it was tested with, and the rest moves without it.
- **A gutted update is refused.** If the new definitions hold much less than
  the current ones, the format changed: nothing is written until a person
  reads it.
- **Real code is the witness.** The reports on the third-party scripts are
  part of the tests.

## When SLua and sluaint disagree

If a script that works in-world is reported, or a script that fails is not,
[open an issue](https://github.com/MrWENS69/DARK_SLUA_AI_LLM/issues) with the
smallest script that shows it and the output of `sluaint -V`.
