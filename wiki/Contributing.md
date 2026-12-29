# Contributing

## Reporting a wrong diagnostic

The most useful report is a small one:

1. the smallest script that shows the problem;
2. what `sluaint` says about it, and what you expected;
3. the output of `sluaint -V`;
4. when you can, what Second Life does with the script (does it save, what
   error does it raise).

[Open an issue](https://github.com/MrWENS69/DARK_SLUA_AI_LLM/issues). A
question or an idea goes to the
[discussions](https://github.com/MrWENS69/DARK_SLUA_AI_LLM/discussions), a
security problem in
[private](https://github.com/MrWENS69/DARK_SLUA_AI_LLM/security/advisories/new).
Never put personal data, a private script or anything from a private project
in an issue: the repository is public.

## How a rule is accepted

A rule about Second Life states a **fact**, and names where the fact was
read: the file and the function of Linden Lab's SLua sources, or the field of
its definitions. "It is said that" is not a source: when a fact cannot be
verified, there is no rule.

A rule that can be wrong on correct code is narrowed until it is not.
Silence is preferred to a doubtful report.

## Working on the code

[`AGENTS.md`](https://github.com/MrWENS69/DARK_SLUA_AI_LLM/blob/main/AGENTS.md)
is the guide: the layout, how to build and test, how to add a diagnostic,
the style. In short:

```sh
cmake -B build -DCMAKE_BUILD_TYPE=Release
cmake --build build --config Release --target sluaint --parallel
python -m unittest discover -s tests -p 'test_*.py'
```

The tests look for the binary in `build/`, or in the environment variable
`SLUAINT`. Without a binary, only the Python tools are tested.

- `tests/scripts/` holds scripts that name the codes they expect, in comments
  such as `$[E1104]`. `sluaint -A` checks them.
- `tests/corpus/` holds published scripts, each with a `.expected` file: the exact
  report of `sluaint` on it. A change to a rule shows there what it does to real
  code.
- `tests/runner/` holds the tests of `--test` itself.

Every change lands through a pull request with a passing CI, on Linux and
Windows. macOS is tested once a night and at every release. Everything in the
repository is written in English.

## These pages

The wiki is published from the `wiki/` folder of the repository: change a
page there, in a pull request. [Diagnostic codes](Diagnostic-codes) is
generated from the checker by `tools/gen_error_codes.py`.
