# AI assistants

Language models have seen a lot of LSL and almost no SLua: left alone, they
write LSL habits in Lua syntax, which compile and then fail in-world.
`sluaint` is the check that closes the loop, and the repository ships the
instructions that make an assistant use it.

## The skill

[`skills/slua-dev/`](https://github.com/MrWENS69/DARK_SLUA_AI_LLM/tree/main/skills/slua-dev)
holds everything an assistant needs:

| File | What it is |
| --- | --- |
| `SKILL.md` | the loop to follow and the rules that are not negotiable |
| `references/slua-for-ai.md` | the facts that differ from LSL and from plain Lua, each with where it was verified |
| `references/patterns.md` | the shapes that work in-world: a dialog menu, timers, a notecard reader, HTTP both ways, link messages, permissions, stored state. Every block passes `sluaint --strict` |
| `references/testing.md` | what a clean report means and does not mean, the test plan to hand to the human, the runtime errors and what they say |
| `references/error-codes.md` | every diagnostic code, what it means, what to do |
| `templates/` | nine complete scripts that pass `sluaint --strict`: a door, a dialog menu, a notecard reader, an HTTP client, an HTTP server, linkset storage, a HUD attachment, and two scripts that talk through link messages |

**Claude Code**: copy `skills/slua-dev/` into `.claude/skills/` of your
project, or into `~/.claude/skills/` for every project. The skill is used by
itself whenever a task is about an SLua script.

**Any other assistant**: paste `SKILL.md` and `references/slua-for-ai.md`
into the context, or into the instructions of the project, and
`references/patterns.md` when it writes a whole script.

## The loop

1. Look up, never guess: `sluaint --doc NAME` prints the signature, the
   parameters and the replacement of anything deprecated, offline.
2. Write the script with `--!strict` on its first line.
3. Lint it: `sluaint --strict script.luau`. Without installing anything:

   ```sh
   uvx --from git+https://github.com/MrWENS69/DARK_SLUA_AI_LLM sluaint --strict script.luau
   ```

4. Fix every error, read every warning, and repeat until the summary says
   `0 error(s), 0 warning(s)`.
5. Only then show the script, with what to test in-world.

## For a program

`sluaint --json` gives the report as data: each message has its `code`,
`name`, `line`, `col`, `end_line`, `end_col` and `message`, and `ok` is true
exactly when the exit status is 0. The codes never change meaning, so a tool
can rely on them. `sluaint --codes --json` lists them all.

## What a linter cannot tell

A clean report says the script is valid SLua, not that it does what was
asked. For that, `sluaint --test` runs it in Linden Lab's SLua virtual
machine, the `ll` functions simulated, under tests the assistant writes: see
[Testing scripts](Testing-scripts). The skill tells the assistant to write
them, and every template comes with its own.

What is left has to be tried in-world: the permission dialogs, physics, what
another object answers, lag. The skill asks the assistant to say what to
test there.
